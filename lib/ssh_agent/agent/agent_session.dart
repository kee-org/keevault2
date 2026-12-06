// One client connection: frames in, one reply per request out, in arrival order.
//
// Clients such as ssh, ssh-add and PuTTY wait forever for a silent agent, so every well-formed request that is read
// gets exactly one reply while the session is open. The only exceptions are the cases the protocol says close the
// connection: a broken frame, a session-bind that does not verify (the reply would be a success on a connection that
// must not be trusted), and a transport error. Closing the transport is the client's signal that the agent gave up.
//
// Pure Dart and UI-free. Logging goes through the [log] callback so this layer does not import the app logger (which
// pulls in Flutter). Log lines carry the connection id, message type numbers, counts and rule names only.
import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:keevault/ssh_agent/agent/connection_context.dart';
import 'package:keevault/ssh_agent/agent/request_handler.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signer.dart';
import 'package:keevault/ssh_agent/policy/request_classifier.dart';
import 'package:keevault/ssh_agent/policy/session_bind.dart';
import 'package:keevault/ssh_agent/protocol/extensions.dart';
import 'package:keevault/ssh_agent/protocol/framing.dart';
import 'package:keevault/ssh_agent/protocol/messages.dart';
import 'package:keevault/ssh_agent/protocol/ssh_wire.dart';

/// The extensions this agent answers, as the `query` extension reports them.
const List<String> sshAgentSupportedExtensions = [sshAgentExtensionQuery, sshAgentExtensionSessionBind];

/// Frames read but not yet answered. Past this the input is paused, so a client that floods the socket cannot grow the
/// queue without limit.
const int _maxQueuedFrames = 32;

/// Serves one agent connection.
///
/// [input] delivers the bytes the client sends. [send] receives each complete frame (length prefix included) to write
/// to the transport. [closeTransport] is called once, when the session ends for any reason. [log] receives one-line
/// messages (optional).
final class SshAgentSession {
  SshAgentSession({
    required this.context,
    required this.handler,
    required this.input,
    required this.send,
    required this.closeTransport,
    this.log,
    this.peerStillValid,
  });

  final SshAgentConnectionContext context;
  final SshAgentRequestHandler handler;
  final Stream<Uint8List> input;
  final void Function(Uint8List frame) send;
  final Future<void> Function() closeTransport;
  final void Function(String message)? log;

  /// Re-checks, before every request is dispatched, that the peer is still the process that connected (Unix: the pid
  /// and start time captured at accept, see peer_info_io.dart). Returning false, or throwing, closes the connection with
  /// no reply and the handler is not called. Null when the transport cannot re-check (Windows: the runner holds the
  /// process handle for the life of the connection, so a pid cannot be reused while connected).
  final bool Function()? peerStillValid;

  final SshAgentFrameDecoder _decoder = SshAgentFrameDecoder();
  final Queue<Uint8List> _queue = Queue<Uint8List>();
  final Completer<void> _done = Completer<void>();
  StreamSubscription<Uint8List>? _subscription;
  bool _started = false;
  bool _ended = false;
  bool _inputDone = false;
  bool _busy = false;
  bool _paused = false;
  bool _inFlight = false;

  /// Runs the session. The returned future completes when the session has ended and the transport has been closed.
  /// It never completes with an error.
  Future<void> start() {
    if (_started) return _done.future;
    _started = true;
    _log('session started on ${context.transportName}');
    _subscription = input.listen(_onChunk, onError: _onInputError, onDone: _onInputDone, cancelOnError: true);
    return _done.future;
  }

  /// Ends the session from outside (the vault locked, or the agent is shutting down). A request being handled gets
  /// FAILURE, and so does every request still queued, while the transport is still open. Then the input is dropped and
  /// the transport is closed. Handler results that arrive after this are ignored. Calling it again is harmless.
  Future<void> close() {
    _end(answerPending: true);
    return _done.future;
  }

  void _onChunk(Uint8List chunk) {
    if (_ended) return;
    try {
      for (final frame in _decoder.add(chunk)) {
        _queue.add(frame);
      }
    } catch (e) {
      _log('frame error (${e.runtimeType}), closing');
      _end(answerPending: false);
      return;
    }
    if (!_paused && _queue.length >= _maxQueuedFrames) {
      _paused = true;
      _subscription?.pause();
    }
    unawaited(_pump());
  }

  void _onInputError(Object error, StackTrace stackTrace) {
    _log('transport read failed (${error.runtimeType}), closing');
    _end(answerPending: false);
  }

  void _onInputDone() {
    _inputDone = true;
    unawaited(_pump());
  }

  /// Answers queued requests one at a time. Only one pump runs at once; it returns when the queue is empty.
  Future<void> _pump() async {
    if (_busy || _ended) return;
    _busy = true;
    try {
      while (!_ended && _queue.isNotEmpty) {
        final frame = _queue.removeFirst();
        if (_paused && _queue.length < _maxQueuedFrames ~/ 2) {
          _paused = false;
          _subscription?.resume();
        }
        final reply = await _answer(frame);
        if (_ended) return; // close() answered this request, or the session ended while it was pending
        if (reply == null) {
          _end(answerPending: false);
          return;
        }
        _inFlight = false;
        _sendBody(reply);
      }
      if (_inputDone && !_ended) _end(answerPending: false);
    } catch (e) {
      _log('session failed (${e.runtimeType}), closing');
      _end(answerPending: false);
    } finally {
      _busy = false;
    }
  }

  /// The reply body for one frame, or null when the connection must close without a reply.
  Future<Uint8List?> _answer(Uint8List frame) async {
    _inFlight = true;
    if (!_peerStillValid()) {
      _log('peer is no longer the process that connected, closing without a reply');
      return null;
    }
    final SshAgentRequest request;
    try {
      request = parseSshAgentRequest(frame);
    } on SshWireException {
      _log('malformed request of type ${frame[0]} refused');
      return SshAgentResponse.failure();
    }
    switch (request) {
      case SshAgentRequestIdentities():
        return _identities();
      case SshAgentSignRequest sign:
        return _sign(sign);
      case SshAgentExtensionRequest extension:
        return _extension(extension);
      case SshAgentUnsupportedRequest unsupported:
        return _refuse(unsupported.type);
    }
  }

  bool _peerStillValid() {
    final check = peerStillValid;
    if (check == null) return true;
    try {
      return check();
    } on Object {
      return false;
    }
  }

  Uint8List _refuse(int type) {
    _log('request of type $type refused');
    return SshAgentResponse.failure();
  }

  Future<Uint8List> _identities() async {
    try {
      final all = await handler.identities(context);
      final kept = _fitIdentities(all);
      if (kept.length < all.length) {
        _log('identities truncated to ${kept.length} of ${all.length} to fit one frame');
      } else {
        _log('identities answered: ${kept.length}');
      }
      return SshAgentResponse.identitiesAnswer(kept);
    } catch (e) {
      _log('identities handler failed (${e.runtimeType})');
      return SshAgentResponse.failure();
    }
  }

  Future<Uint8List> _sign(SshAgentSignRequest request) async {
    try {
      checkSshSignFlags(request.flags);
    } on SshSignFlagsException {
      _log('sign refused: unsupported flag bits');
      return SshAgentResponse.failure();
    }
    final payload = classifySignPayload(request.data, keyBlob: request.keyBlob);
    if (payload is UserAuthPayload) {
      context.bindings.noteUserAuthRequest();
      if (!context.bindings.userAuthMatchesLastBinding(payload)) {
        _log('userauth sign refused: does not match the session binding');
        return SshAgentResponse.failure();
      }
    }
    try {
      final signature = await handler.sign(context, request, payload);
      if (signature == null) {
        _log('sign refused by handler (${_payloadKind(payload)})');
        return SshAgentResponse.failure();
      }
      _log('signed (${_payloadKind(payload)})');
      return SshAgentResponse.signResponse(signature);
    } catch (e) {
      _log('sign handler failed (${e.runtimeType})');
      return SshAgentResponse.failure();
    }
  }

  Future<Uint8List?> _extension(SshAgentExtensionRequest request) async {
    switch (request.name) {
      case sshAgentExtensionQuery:
        // encodeQueryReply writes the query name itself, so only the other names are passed.
        return encodeQueryReply([
          for (final name in sshAgentSupportedExtensions)
            if (name != sshAgentExtensionQuery) name,
        ]);
      case sshAgentExtensionSessionBind:
        return _sessionBind(request.payload);
      default:
        _log('unknown extension refused');
        return SshAgentResponse.failure();
    }
  }

  /// Verifies and records a session-bind. A malformed or rejected bind returns null: the connection closes with no
  /// reply, as OpenSSH does for a bind it refuses.
  Future<Uint8List?> _sessionBind(Uint8List payload) async {
    final SessionBindMessage message;
    try {
      message = SessionBindMessage.parse(payload);
    } on SshWireException {
      _log('session-bind malformed, closing');
      return null;
    }
    final SessionBindResult result;
    try {
      result = await context.bindings.addSessionBind(message);
    } catch (e) {
      _log('session-bind failed (${e.runtimeType}), closing');
      return null;
    }
    switch (result) {
      case SessionBindAccepted(:final binding):
        _log('session-bind accepted (${binding.isForwarding ? 'forwarded' : 'direct'})');
        return SshAgentResponse.success();
      case SessionBindRejected(:final reason):
        _log('session-bind rejected ($reason), closing');
        return null;
    }
  }

  /// The longest prefix of [all] whose answer fits in one frame. Keys past the limit are dropped, not the answer.
  List<SshAgentIdentity> _fitIdentities(List<SshAgentIdentity> all) {
    final kept = <SshAgentIdentity>[];
    var size = 1 + 4; // type byte and count
    for (final identity in all) {
      final cost = 4 + identity.keyBlob.length + 4 + utf8.encode(identity.comment).length;
      if (size + cost > sshAgentMaxFrameBytes) break;
      size += cost;
      kept.add(identity);
    }
    return kept;
  }

  /// Writes one reply. A body too large for a frame becomes FAILURE, so the client still gets an answer.
  void _sendBody(Uint8List body) {
    final Uint8List frame;
    try {
      frame = encodeSshAgentFrame(body);
    } on SshAgentFrameException {
      _log('reply too large for one frame, sending FAILURE');
      _sendBody(SshAgentResponse.failure());
      return;
    }
    try {
      send(frame);
    } catch (e) {
      _log('write failed (${e.runtimeType}), closing');
      _end(answerPending: false);
    }
  }

  /// Ends the session once. With [answerPending], every request not yet answered gets FAILURE first, while the transport
  /// is open. Then the input is cancelled and the transport closed; [start] completes after that.
  void _end({required bool answerPending}) {
    if (_ended) return;
    _ended = true;
    if (answerPending) {
      if (_inFlight) {
        _inFlight = false;
        _sendBody(SshAgentResponse.failure());
      }
      while (_queue.isNotEmpty) {
        _queue.removeFirst();
        _sendBody(SshAgentResponse.failure());
      }
    }
    _queue.clear();
    unawaited(_subscription?.cancel());
    _log('session ended');
    unawaited(_closeTransportThenComplete());
  }

  Future<void> _closeTransportThenComplete() async {
    try {
      await closeTransport();
    } catch (e) {
      _log('transport close failed (${e.runtimeType})');
    }
    if (!_done.isCompleted) _done.complete();
  }

  void _log(String message) => log?.call('agent connection ${context.id}: $message');
}

String _payloadKind(SshSignPayload payload) => switch (payload) {
  UserAuthPayload() => 'userauth',
  SshSigPayload() => 'sshsig',
  OtherPayload() => 'other',
};
