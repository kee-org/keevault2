import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/agent/agent_session.dart';
import 'package:keevault/ssh_agent/agent/connection_context.dart';
import 'package:keevault/ssh_agent/agent/request_handler.dart';
import 'package:keevault/ssh_agent/policy/request_classifier.dart';
import 'package:keevault/ssh_agent/policy/session_bind.dart';
import 'package:keevault/ssh_agent/protocol/extensions.dart';
import 'package:keevault/ssh_agent/protocol/framing.dart';
import 'package:keevault/ssh_agent/protocol/messages.dart';
import 'package:keevault/ssh_agent/protocol/ssh_wire.dart';

import '../policy/policy_fixtures.dart';

const int _failure = sshAgentFailure;
const int _success = sshAgentSuccess;
const int _identitiesAnswer = sshAgentIdentitiesAnswer;
const int _signResponse = sshAgentSignResponse;
const int _extensionResponse = sshAgentExtensionResponse;

/// A handler whose behaviour each test sets. Records every call.
final class FakeHandler implements SshAgentRequestHandler {
  List<SshAgentIdentity> identitiesResult = const [];
  Object? identitiesError;
  Future<Uint8List?> Function(SshSignPayload payload, SshAgentSignRequest request)? onSign;
  int identitiesCalls = 0;
  final List<SshSignPayload> signPayloads = [];
  final List<SshAgentSignRequest> signRequests = [];

  int get signCalls => signPayloads.length;

  @override
  Future<List<SshAgentIdentity>> identities(SshAgentConnectionContext ctx) async {
    identitiesCalls++;
    final error = identitiesError;
    if (error != null) throw error;
    return identitiesResult;
  }

  @override
  Future<Uint8List?> sign(SshAgentConnectionContext ctx, SshAgentSignRequest request, SshSignPayload payload) async {
    signPayloads.add(payload);
    signRequests.add(request);
    final handler = onSign;
    if (handler != null) return handler(payload, request);
    return Uint8List.fromList(const [1, 2, 3]);
  }
}

/// One session wired to in-memory streams. [replies] are the bodies the session sent, decoded.
final class Harness {
  Harness({
    required this.handler,
    SshPeerInfo peer = const SshPeerInfo(),
    ConnectionBindings? bindings,
    bool Function()? peerStillValid,
  }) : context = SshAgentConnectionContext(peer: peer, transportName: 'test', bindings: bindings) {
    session = SshAgentSession(
      context: context,
      handler: handler,
      input: input.stream,
      send: sentFrames.add,
      closeTransport: () async {
        closeCount++;
      },
      log: logs.add,
      peerStillValid: peerStillValid,
    );
    done = session.start();
  }

  final FakeHandler handler;
  final SshAgentConnectionContext context;
  final StreamController<Uint8List> input = StreamController<Uint8List>();
  final List<Uint8List> sentFrames = [];
  final List<String> logs = [];
  int closeCount = 0;
  late final SshAgentSession session;
  late final Future<void> done;

  /// Sends one message body as a single frame.
  void writeBody(Uint8List body) => input.add(encodeSshAgentFrame(body));

  /// The reply bodies received so far, in order.
  List<Uint8List> get replies {
    final decoder = SshAgentFrameDecoder();
    final bodies = <Uint8List>[];
    for (final frame in sentFrames) {
      bodies.addAll(decoder.add(frame));
    }
    return bodies;
  }

  List<int> get replyTypes => [for (final body in replies) body[0]];
}

/// Lets queued stream events and microtasks run.
Future<void> settle() async {
  for (var i = 0; i < 5; i++) {
    await pumpEventQueue();
  }
}

Uint8List _identitiesBody() => Uint8List.fromList(const [sshAgentRequestIdentities]);

Uint8List _rawBody(int type, [List<int> rest = const [0, 0, 0, 1, 9]]) => Uint8List.fromList([type, ...rest]);

Uint8List _signBody(Uint8List keyBlob, {Uint8List? data, int flags = 0}) =>
    encodeSignRequest(keyBlob: keyBlob, data: data ?? sshSigData(), flags: flags);

Uint8List _bytes(List<int> values) => Uint8List.fromList(values);

void main() {
  late PolicyKeys keys;

  setUp(() {
    keys = PolicyKeys();
  });

  tearDown(() {
    keys.wipe();
  });

  group('identities', () {
    test('lists the handler identities as an IDENTITIES_ANSWER', () async {
      final h = Harness(handler: FakeHandler());
      h.handler.identitiesResult = [
        SshAgentIdentity(keyBlob: _bytes([1, 2, 3]), comment: 'first'),
        SshAgentIdentity(keyBlob: _bytes([4, 5]), comment: 'second'),
      ];
      h.writeBody(_identitiesBody());
      await settle();

      expect(h.replyTypes, [_identitiesAnswer]);
      final reader = SshReader(h.replies.single, start: 1);
      expect(reader.readUint32(), 2);
      expect(reader.readString(), [1, 2, 3]);
      expect(reader.readStringUtf8(), 'first');
      expect(reader.readString(), [4, 5]);
      expect(reader.readStringUtf8(), 'second');
      reader.expectEnd();
      expect(h.handler.identitiesCalls, 1);
    });

    test('a handler error gives FAILURE', () async {
      final handler = FakeHandler()..identitiesError = StateError('boom');
      final h = Harness(handler: handler);
      h.writeBody(_identitiesBody());
      await settle();

      expect(h.replyTypes, [_failure]);
      expect(h.logs.any((l) => l.contains('StateError')), isTrue);
    });

    test('an answer larger than one frame is truncated to the keys that fit', () async {
      final handler = FakeHandler();
      handler.identitiesResult = [
        for (var i = 0; i < 100; i++) SshAgentIdentity(keyBlob: Uint8List(4096)..[0] = i, comment: 'key $i'),
      ];
      final h = Harness(handler: handler);
      h.writeBody(_identitiesBody());
      await settle();

      expect(h.replyTypes, [_identitiesAnswer]);
      final body = h.replies.single;
      expect(body.length, lessThanOrEqualTo(sshAgentMaxFrameBytes));
      final count = SshReader(body, start: 1).readUint32();
      expect(count, greaterThan(0));
      expect(count, lessThan(100));
      expect(h.logs.any((l) => l.contains('truncated')), isTrue);
    });
  });

  group('sign', () {
    test('a SshSig request reaches the handler classified and gets a SIGN_RESPONSE', () async {
      final key = await keys.load(ed25519Vector);
      final h = Harness(handler: FakeHandler());
      h.handler.onSign = (payload, request) async => _bytes([7, 7, 7]);
      h.writeBody(_signBody(key.blob, data: sshSigData(namespace: 'git')));
      await settle();

      expect(h.replyTypes, [_signResponse]);
      expect(SshReader(h.replies.single, start: 1).readString(), [7, 7, 7]);
      final payload = h.handler.signPayloads.single;
      expect(payload, isA<SshSigPayload>());
      expect((payload as SshSigPayload).namespace, 'git');
    });

    test('a userauth request is classified and passed on', () async {
      final key = await keys.load(ed25519Vector);
      final sessionId = sessionIdFor(3);
      final data = userAuthData(sessionId: sessionId, user: 'alice', keyBlob: key.blob, algorithm: 'ssh-ed25519');
      final h = Harness(handler: FakeHandler());
      h.writeBody(_signBody(key.blob, data: data));
      await settle();

      expect(h.replyTypes, [_signResponse]);
      final payload = h.handler.signPayloads.single as UserAuthPayload;
      expect(payload.user, 'alice');
      expect(payload.sessionId, sessionId);
      expect(h.context.bindings.userAuthSeen, isTrue);
    });

    test('unknown flag bits give FAILURE without calling the handler', () async {
      final key = await keys.load(ed25519Vector);
      final h = Harness(handler: FakeHandler());
      h.writeBody(_signBody(key.blob, flags: 0x08));
      h.writeBody(_signBody(key.blob, flags: 0x01));
      await settle();

      expect(h.replyTypes, [_failure, _failure]);
      expect(h.handler.signCalls, 0);
    });

    test('a null answer from the handler gives FAILURE', () async {
      final key = await keys.load(ed25519Vector);
      final h = Harness(handler: FakeHandler());
      h.handler.onSign = (payload, request) async => null;
      h.writeBody(_signBody(key.blob));
      await settle();

      expect(h.replyTypes, [_failure]);
    });

    test('a handler exception gives FAILURE and is logged by type only', () async {
      final key = await keys.load(ed25519Vector);
      final h = Harness(handler: FakeHandler());
      h.handler.onSign = (payload, request) async => throw StateError('secret-marker-value');
      h.writeBody(_signBody(key.blob));
      await settle();

      expect(h.replyTypes, [_failure]);
      expect(h.logs.any((l) => l.contains('StateError')), isTrue);
      expect(h.logs.any((l) => l.contains('secret-marker-value')), isFalse);
    });

    test('a userauth request that contradicts the session binding gives FAILURE', () async {
      final host = await keys.load(ed25519Vector);
      final user = await keys.load(ecdsaVector);
      final h = Harness(handler: FakeHandler());
      h.writeBody(
        encodeExtensionRequest(
          sshAgentExtensionSessionBind,
          (await signedBind(keys, host, sessionIdFor(1))).encodePayload(),
        ),
      );
      final data = userAuthData(
        sessionId: sessionIdFor(2),
        user: 'bob',
        keyBlob: user.blob,
        algorithm: 'ecdsa-sha2-nistp256',
      );
      h.writeBody(_signBody(user.blob, data: data));
      await settle();

      expect(h.replyTypes, [_success, _failure]);
      expect(h.handler.signCalls, 0);
    });
  });

  group('extensions', () {
    test('a valid session-bind gets SUCCESS and is recorded on the connection', () async {
      final host = await keys.load(ed25519Vector);
      final h = Harness(handler: FakeHandler());
      final message = await signedBind(keys, host, sessionIdFor(1));
      h.writeBody(encodeExtensionRequest(sshAgentExtensionSessionBind, message.encodePayload()));
      await settle();

      expect(h.replyTypes, [_success]);
      expect(h.closeCount, 0);
      expect(h.context.bindings.bindings, hasLength(1));
      expect(h.context.bindings.state, ConnectionBindingState.local);
      expect(h.context.bindings.lastBinding!.sessionId, sessionIdFor(1));
      expect(h.context.bindings.lastBinding!.isForwarding, isFalse);
    });

    test('a session-bind whose signature does not verify closes the connection with no reply', () async {
      final host = await keys.load(ed25519Vector);
      final h = Harness(handler: FakeHandler());
      final bad = SessionBindMessage(
        hostKey: host.blob,
        sessionId: sessionIdFor(1),
        signature: await keys.sign(host, sessionIdFor(2)),
        isForwarding: false,
      );
      h.writeBody(encodeExtensionRequest(sshAgentExtensionSessionBind, bad.encodePayload()));
      await settle();

      expect(h.replies, isEmpty);
      expect(h.closeCount, 1);
      expect(h.context.bindings.bindings, isEmpty);
      await expectLater(h.done, completes);
    });

    test('a malformed session-bind payload closes the connection with no reply', () async {
      final h = Harness(handler: FakeHandler());
      h.writeBody(encodeExtensionRequest(sshAgentExtensionSessionBind, _bytes([0, 0, 0, 9, 1])));
      await settle();

      expect(h.replies, isEmpty);
      expect(h.closeCount, 1);
    });

    test('a session-bind after a userauth request closes the connection', () async {
      final host = await keys.load(ed25519Vector);
      final key = await keys.load(ecdsaVector);
      final h = Harness(handler: FakeHandler());
      final data = userAuthData(
        sessionId: sessionIdFor(9),
        user: 'carol',
        keyBlob: key.blob,
        algorithm: 'ecdsa-sha2-nistp256',
      );
      h.writeBody(_signBody(key.blob, data: data));
      h.writeBody(
        encodeExtensionRequest(
          sshAgentExtensionSessionBind,
          (await signedBind(keys, host, sessionIdFor(1))).encodePayload(),
        ),
      );
      await settle();

      expect(h.replyTypes, [_signResponse]);
      expect(h.closeCount, 1);
    });

    test('query answers with the supported extension names', () async {
      final h = Harness(handler: FakeHandler());
      h.writeBody(encodeExtensionRequest(sshAgentExtensionQuery));
      await settle();

      expect(h.replyTypes, [_extensionResponse]);
      final reader = SshReader(h.replies.single, start: 1);
      expect(reader.readStringUtf8(), sshAgentExtensionQuery);
      expect(reader.readStringUtf8(), sshAgentExtensionSessionBind);
      reader.expectEnd();
    });

    test('an unknown extension gives FAILURE', () async {
      final h = Harness(handler: FakeHandler());
      h.writeBody(encodeExtensionRequest('no-such@example.com', _bytes([1, 2])));
      await settle();

      expect(h.replyTypes, [_failure]);
      expect(h.closeCount, 0);
    });
  });

  group('refused message types', () {
    test('add, remove, smartcard, lock and unlock messages all get FAILURE', () async {
      final h = Harness(handler: FakeHandler());
      const types = [17, 18, 19, 20, 21, 22, 23, 25, 26];
      for (final type in types) {
        h.writeBody(_rawBody(type));
      }
      await settle();

      expect(h.replyTypes, List.filled(types.length, _failure));
      expect(h.handler.identitiesCalls, 0);
      expect(h.handler.signCalls, 0);
      expect(h.closeCount, 0);
    });

    test('an unknown message type gets FAILURE', () async {
      final h = Harness(handler: FakeHandler());
      h.writeBody(_rawBody(99));
      await settle();

      expect(h.replyTypes, [_failure]);
    });
  });

  group('framing and streams', () {
    test('frames split across chunks at every byte are answered once each', () async {
      final h = Harness(handler: FakeHandler());
      final wire = Uint8List.fromList([
        ...encodeSshAgentFrame(_identitiesBody()),
        ...encodeSshAgentFrame(encodeExtensionRequest(sshAgentExtensionQuery)),
      ]);
      for (var i = 0; i < wire.length; i++) {
        h.input.add(Uint8List.sublistView(wire, i, i + 1));
        await settle();
      }
      await settle();

      expect(h.replyTypes, [_identitiesAnswer, _extensionResponse]);
    });

    test('an oversized frame header closes the connection with no reply', () async {
      final h = Harness(handler: FakeHandler());
      h.input.add(_bytes([0x00, 0x04, 0x00, 0x01]));
      await settle();

      expect(h.replies, isEmpty);
      expect(h.closeCount, 1);
      await expectLater(h.done, completes);
    });

    test('a zero-length frame closes the connection with no reply', () async {
      final h = Harness(handler: FakeHandler());
      h.input.add(_bytes([0, 0, 0, 0]));
      await settle();

      expect(h.closeCount, 1);
      await expectLater(h.done, completes);
    });

    test('requests are answered one at a time, in arrival order', () async {
      final key = await keys.load(ed25519Vector);
      final h = Harness(handler: FakeHandler());
      final gates = <Completer<Uint8List?>>[];
      h.handler.onSign = (payload, request) {
        final gate = Completer<Uint8List?>();
        gates.add(gate);
        return gate.future;
      };
      h.writeBody(_signBody(key.blob));
      h.writeBody(_identitiesBody());
      h.writeBody(_signBody(key.blob));
      await settle();

      // The first sign is in progress; nothing after it has been started.
      expect(h.handler.signCalls, 1);
      expect(h.handler.identitiesCalls, 0);
      expect(h.replies, isEmpty);

      gates[0].complete(_bytes([1]));
      await settle();
      // The second request (identities) ran as soon as the first reply was sent; the third sign is now in progress.
      expect(h.replyTypes, [_signResponse, _identitiesAnswer]);
      expect(h.handler.identitiesCalls, 1);
      expect(h.handler.signCalls, 2);

      gates[1].complete(_bytes([2]));
      await settle();
      expect(h.replyTypes, [_signResponse, _identitiesAnswer, _signResponse]);
      expect(h.handler.signCalls, 2);
    });

    test('closing from outside answers the pending sign and queued requests with FAILURE, then closes', () async {
      final key = await keys.load(ed25519Vector);
      final h = Harness(handler: FakeHandler());
      final gate = Completer<Uint8List?>();
      h.handler.onSign = (payload, request) => gate.future;
      h.writeBody(_signBody(key.blob));
      h.writeBody(_identitiesBody());
      await settle();

      await h.session.close();
      expect(h.replyTypes, [_failure, _failure]);
      expect(h.closeCount, 1);
      await expectLater(h.done, completes);

      // The handler finishing late must not produce a second reply.
      gate.complete(_bytes([5]));
      await settle();
      expect(h.replyTypes, [_failure, _failure]);
      expect(h.handler.identitiesCalls, 0);
    });

    test('closing an idle session closes the transport once', () async {
      final h = Harness(handler: FakeHandler());
      await h.session.close();
      await h.session.close();

      expect(h.replies, isEmpty);
      expect(h.closeCount, 1);
      await expectLater(h.done, completes);
    });

    test('when the client finishes writing, queued requests are still answered before the close', () async {
      final h = Harness(handler: FakeHandler());
      h.writeBody(_identitiesBody());
      h.writeBody(encodeExtensionRequest(sshAgentExtensionQuery));
      await h.input.close();
      await h.done;

      expect(h.replyTypes, [_identitiesAnswer, _extensionResponse]);
      expect(h.closeCount, 1);
    });

    test('a transport that fails on write closes the session without throwing', () async {
      var writes = 0;
      final input = StreamController<Uint8List>();
      var closes = 0;
      final session = SshAgentSession(
        context: SshAgentConnectionContext(peer: SshPeerInfo.unknown, transportName: 'test'),
        handler: FakeHandler(),
        input: input.stream,
        send: (frame) {
          writes++;
          throw StateError('socket gone');
        },
        closeTransport: () async {
          closes++;
        },
      );
      final done = session.start();
      input.add(encodeSshAgentFrame(_identitiesBody()));
      await settle();

      await expectLater(done, completes);
      expect(writes, 1);
      expect(closes, 1);
    });
  });

  group('fuzz', () {
    test('random well-formed and malformed requests in random chunks each get exactly one reply', () async {
      final random = Random(20260607);
      const replyTypes = {_failure, _success, _identitiesAnswer, _signResponse, _extensionResponse};

      for (var session = 0; session < 150; session++) {
        final handler = FakeHandler()
          ..identitiesResult = [
            for (var i = 0; i < random.nextInt(4); i++)
              SshAgentIdentity(keyBlob: _randomBytes(random, 1 + random.nextInt(80)), comment: 'k$i'),
          ];
        handler.onSign = (payload, request) async {
          if (random.nextInt(5) == 0) throw StateError('random failure');
          return random.nextBool() ? _randomBytes(random, 1 + random.nextInt(64)) : null;
        };
        final h = Harness(handler: handler);

        final frames = <Uint8List>[];
        final frameCount = 1 + random.nextInt(40);
        for (var i = 0; i < frameCount; i++) {
          frames.add(_randomFrameBody(random));
        }
        final wire = BytesBuilder(copy: false);
        for (final body in frames) {
          wire.add(encodeSshAgentFrame(body));
        }
        final bytes = wire.toBytes();
        var offset = 0;
        while (offset < bytes.length) {
          final size = 1 + random.nextInt(37);
          final end = min(bytes.length, offset + size);
          h.input.add(Uint8List.sublistView(bytes, offset, end));
          offset = end;
        }
        await h.input.close();
        await expectLater(h.done, completes);

        expect(h.replies, hasLength(frames.length), reason: 'session $session');
        for (final body in h.replies) {
          expect(replyTypes, contains(body[0]), reason: 'session $session');
        }
        expect(h.closeCount, 1);
      }
    });

    test('random byte streams never throw out of start() and always end', () async {
      final random = Random(42);
      for (var session = 0; session < 150; session++) {
        final h = Harness(handler: FakeHandler());
        final noise = _randomBytes(random, 1 + random.nextInt(600));
        var offset = 0;
        while (offset < noise.length) {
          final end = min(noise.length, offset + 1 + random.nextInt(16));
          h.input.add(Uint8List.sublistView(noise, offset, end));
          offset = end;
        }
        await h.input.close();
        await expectLater(h.done, completes, reason: 'session $session');
        expect(h.closeCount, 1, reason: 'session $session');
      }
    });
  });

  group('peer re-check before each request', () {
    test('a passing hook lets requests through', () async {
      var checks = 0;
      final h = Harness(
        handler: FakeHandler(),
        peerStillValid: () {
          checks++;
          return true;
        },
      );
      h.writeBody(_identitiesBody());
      h.writeBody(_identitiesBody());
      await settle();
      expect(h.replyTypes, [_identitiesAnswer, _identitiesAnswer]);
      expect(checks, 2, reason: 'checked before every request');
      expect(h.closeCount, 0);
    });

    test('a failing hook closes the connection before the handler is called, with no reply', () async {
      final h = Harness(handler: FakeHandler(), peerStillValid: () => false);
      h.writeBody(_identitiesBody());
      await settle();
      expect(h.handler.identitiesCalls, 0, reason: 'the handler must not see a request from a changed peer');
      expect(h.replyTypes, isEmpty);
      expect(h.closeCount, 1);
      expect(h.logs.where((line) => line.contains('no longer the process')), hasLength(1));
    });

    test('a sign request from a changed peer is not signed', () async {
      final keyBlob = _bytes([1, 2, 3]);
      final h = Harness(handler: FakeHandler(), peerStillValid: () => false);
      h.writeBody(_signBody(keyBlob));
      await settle();
      expect(h.handler.signCalls, 0);
      expect(h.replyTypes, isEmpty);
      expect(h.closeCount, 1);
    });

    test('a hook that throws counts as a changed peer', () async {
      final h = Harness(handler: FakeHandler(), peerStillValid: () => throw StateError('proc gone'));
      h.writeBody(_identitiesBody());
      await settle();
      expect(h.handler.identitiesCalls, 0);
      expect(h.closeCount, 1);
    });

    test('a peer that changes after some requests were answered closes at the next request', () async {
      var valid = true;
      final h = Harness(handler: FakeHandler(), peerStillValid: () => valid);
      h.writeBody(_identitiesBody());
      await settle();
      expect(h.replyTypes, [_identitiesAnswer]);

      valid = false;
      h.writeBody(_identitiesBody());
      await settle();
      expect(h.replyTypes, [_identitiesAnswer], reason: 'no reply to the request from the changed peer');
      expect(h.handler.identitiesCalls, 1);
      expect(h.closeCount, 1);
    });
  });
}

Uint8List _randomBytes(Random random, int length) {
  final out = Uint8List(length);
  for (var i = 0; i < out.length; i++) {
    out[i] = random.nextInt(256);
  }
  return out;
}

/// One frame body: a well-formed request of a type the session answers with exactly one reply, or a malformed body of a
/// type the session refuses. Never a session-bind, whose outcome is a close rather than a reply.
Uint8List _randomFrameBody(Random random) {
  final fakeKeyBlob = _randomBytes(random, 8 + random.nextInt(40));
  switch (random.nextInt(7)) {
    case 0:
      return _identitiesBody();
    case 1:
      return _signBody(fakeKeyBlob, data: _randomBytes(random, random.nextInt(64)), flags: random.nextInt(8));
    case 2:
      return encodeExtensionRequest(sshAgentExtensionQuery);
    case 3:
      return encodeExtensionRequest('x-${random.nextInt(1000)}@example.com', _randomBytes(random, 4));
    case 4:
      return _rawBody(const [17, 18, 19, 20, 21, 22, 23, 25, 26][random.nextInt(9)], [
        ..._randomBytes(random, random.nextInt(20)),
      ]);
    case 5:
      // Truncated or garbage bodies of the types that have fields: still one reply each (FAILURE).
      final type = const [sshAgentSignRequest, sshAgentExtension, sshAgentRequestIdentities][random.nextInt(3)];
      return _rawBody(type, [..._randomBytes(random, random.nextInt(12))]);
    default:
      return _rawBody(30 + random.nextInt(200), [..._randomBytes(random, random.nextInt(12))]);
  }
}
