// Named constructor parameters cannot initialise private fields, so the prefer_initializing_formals hints would
// only suggest private named parameters, which callers cannot pass. The initialiser list is the intended form.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:convert';
import 'dart:math' show max;

import 'package:convert/convert.dart' show hex;
import 'package:crypto/crypto.dart' as digest;
import 'package:keevault/kprpc/kprpc_features.dart';
import 'package:keevault/kprpc/session/channel_crypto.dart';
import 'package:keevault/kprpc/session/client_display_text.dart';
import 'package:keevault/kprpc/session/constant_time.dart';
import 'package:keevault/kprpc/session/kprpc_error_code.dart';
import 'package:keevault/kprpc/session/paired_key_store.dart';
import 'package:keevault/kprpc/session/pairing_throttle.dart';
import 'package:keevault/kprpc/session/srp_server.dart';
import 'package:keevault/logging/logger.dart';

/// Handles one JSON-RPC request. [clientFeatures] are the features the client sent in its first message.
/// Handles one JSON-RPC request and returns the reply text. Null, or an empty string, means there is no reply to send
/// (a notification, or a message with no method): the dispatcher writes nothing in that case, and so does the session.
typedef KprpcJsonRpcHandler = Future<String?> Function(String jsonRpcRequest, List<String> clientFeatures);

/// The default feature list of a WebSocket session: the KeePassRPC list plus `BROWSER_SETTINGS_SYNC`.
List<String> _keePassRpcWebSocketFeatures() => websocketFeaturesOffered;

/// Called when a pairing starts, so the UI can show the code. The returned future is only watched for errors (an error
/// cancels the pairing). Pairing ends when [KprpcPairingRequest.done] completes, not when this future does.
typedef KprpcPairingUi = Future<void> Function(KprpcPairingRequest request);

/// Why the session asked the transport to close the connection.
enum KprpcCloseReason {
  /// The user cancelled the pairing dialog ([KprpcPairingRequest.cancel]).
  pairingCancelled,

  /// The pairing code was not confirmed within the pairing timeout: the pairing timer fired, or a proof arrived after
  /// the time was up (checked on the clock, whether or not the timer has fired).
  pairingTimedOut,

  /// The session hit an internal error. Nothing about the message is logged.
  sessionError,

  /// The pairing failed: a proof was checked and was wrong, or a proof arrived with no handshake to check it against.
  /// Each handshake (and so each pairing code) gets exactly one proof, so there is no second try on the same
  /// connection. The user can pair again, because each new identify starts a new pairing with a new code.
  pairingFailed,

  /// The setup was refused in a way that leaves nothing more to do on the connection: the client's security level is
  /// below the minimum, or there is no stored key for the username it gave. The client was sent the error first.
  /// KeePassRPC closes its socket for the same two refusals (`KeePassRPCClientConnection.KPRPCReceiveSetup`). A
  /// username mismatch and an expired key leave the connection open, as they do there.
  setupRefused,

  /// The shared pairing throttle refused an identify (too many recent pairing attempts across all connections). The
  /// client was told how long to wait before the connection closed.
  pairingThrottled,
}

/// One pairing in progress: the code the user types into the extension, and the client's name.
///
/// The UI shows [pairingCode], [clientDisplayName], [clientDisplayDescription] and [requestedSecurityLevel], calls
/// [cancel] if the user dismisses the dialog, and listens to [done] to close the dialog when the pairing ends for any
/// reason (success, cancel, timeout, or the connection closing).
final class KprpcPairingRequest {
  KprpcPairingRequest._({
    required this.clientDisplayName,
    required this.clientDisplayDescription,
    required this.requestedSecurityLevel,
    required this.pairingCode,
  });

  /// The name the client gave, already sanitised (`kprpcSanitiseClientName`, the counterpart of
  /// `AuthForm.SanitiseClientName`): only letters, digits, spaces and hyphens, at most 64 characters. It may be empty,
  /// and the UI must then show a caution in its place, as `AuthForm` does for an invalid name.
  final String clientDisplayName;

  /// The description the client gave, already sanitised (`kprpcSanitiseClientDescription`): one line of printable text,
  /// at most 200 characters. It may be empty, and the UI must then show a caution in its place, as `AuthForm` does for
  /// a missing description. The C# counterpart of the name's sanitising is `AuthForm.SanitiseClientName`; KeePassRPC
  /// does not sanitise the description.
  final String clientDisplayDescription;

  /// The security level the client asked for (`securityLevel` in `identifyToServer`).
  final int requestedSecurityLevel;

  /// The code to show the user. It is a secret until the user types it into the extension.
  final String pairingCode;

  final Completer<void> _finished = Completer<void>();
  final Completer<void> _cancelRequested = Completer<void>();

  /// Completes when this pairing ends, for any reason. It never completes with an error.
  Future<void> get done => _finished.future;

  bool get isFinished => _finished.isCompleted;

  /// Whether [cancel] has been called. The session closes the connection on its next turn, so the proof path checks
  /// this before it authorises anyone.
  bool get cancelRequested => _cancelRequested.isCompleted;

  /// The user cancelled. The session closes the connection, and [done] then completes. Calling it again, or after the
  /// pairing has ended, does nothing.
  void cancel() {
    if (_finished.isCompleted || _cancelRequested.isCompleted) return;
    _cancelRequested.complete();
  }

  void _finish() {
    if (!_finished.isCompleted) _finished.complete();
  }

  @override
  String toString() =>
      'KprpcPairingRequest(client: $clientDisplayName, requestedSecurityLevel: $requestedSecurityLevel, '
      'pairingCode: <redacted>)';
}

/// The server side of one KeePassRPC WebSocket connection. It is the equivalent of
/// `KeePassRPCClientConnection.ReceiveMessage` and the handlers it calls.
///
/// The transport gives it text frames with [receiveText], and the session answers through [send]. [close] asks the
/// transport to close the socket (the session does that when a pairing is cancelled, times out, fails or is throttled,
/// and after an internal error; see [KprpcCloseReason]).
/// Notifications go out through [sendNotification]. Messages are processed one at a time, in arrival order.
///
/// Behaviour that differs from KeePassRPC is listed in the section comments.
final class KprpcSecureSession {
  KprpcSecureSession({
    required void Function(String frame) send,
    required void Function(KprpcCloseReason reason) close,
    required PairedKeyStore keyStore,
    required KprpcPairingUi onPairingRequested,
    required KprpcJsonRpcHandler handleJsonRpc,
    List<String> Function()? featuresOffered,
    int securityLevel = 2,
    int minimumClientSecurityLevel = 2,
    Duration pairingTimeout = const Duration(minutes: 10),
    Duration authorisationExpiry = const Duration(seconds: 31536000),
    DateTime Function()? now,
    RandomBytes? random,
    KprpcPairingThrottle? pairingThrottle,
  }) : _send = send,
       _close = close,
       _keyStore = keyStore,
       _onPairingRequested = onPairingRequested,
       _handleJsonRpc = handleJsonRpc,
       _featuresOffered = featuresOffered ?? _keePassRpcWebSocketFeatures,
       _serverSecurityLevel = securityLevel,
       _minimumClientSecurityLevel = minimumClientSecurityLevel,
       _pairingTimeout = pairingTimeout,
       _authorisationExpiry = authorisationExpiry,
       _now = now ?? _utcNow,
       _random = random ?? secureRandomBytes,
       _pairingThrottle = pairingThrottle {
    if (securityLevel != 2 && securityLevel != 3) {
      // KeePassRPC also has level 1 (plain text). Kee Vault 2 does not offer it.
      throw ArgumentError.value(securityLevel, 'securityLevel', 'must be 2 (OS store) or 3 (memory only)');
    }
  }

  static DateTime _utcNow() => DateTime.now().toUtc();

  final void Function(String frame) _send;
  final void Function(KprpcCloseReason reason) _close;
  final PairedKeyStore _keyStore;
  final KprpcPairingUi _onPairingRequested;
  final KprpcJsonRpcHandler _handleJsonRpc;

  // The features offered in each message. Read when the message is built, so a session started after the setting changed
  // offers the new list (passkeys, plan P4.4).
  final List<String> Function() _featuresOffered;
  final int _serverSecurityLevel;
  final int _minimumClientSecurityLevel;
  final Duration _pairingTimeout;
  final Duration _authorisationExpiry;
  final DateTime Function() _now;
  final RandomBytes _random;

  // Shared by every connection of the app. Null means no throttling (unit tests, as in KeePassRPC).
  final KprpcPairingThrottle? _pairingThrottle;

  // Level 3 keys are never written to a shared store. They live in this session only, so a new connection cannot
  // reuse them (the `KeePassRPCClientConnection.KeyContainer` setter does not persist the key at level 3 either).
  final InMemoryPairedKeyStore _memoryKeyStore = InMemoryPairedKeyStore();

  Future<void> _queue = Future<void>.value();
  bool _closed = false;
  bool _authorised = false;
  List<String>? _clientFeatures;
  KprpcChannelCrypto? _crypto;
  PairedKey? _authorisedKey;

  /// The display name the client gave in its pairing request, sanitised, or empty. Used in the passkey audit lines only.
  String get clientName => _clientName ?? '';

  // Pairing (identifyToServer, proofToServer).
  KprpcSrpServer? _srp;
  String? _srpUsername;
  String? _clientName;
  String? _clientDescription;
  KprpcPairingRequest? _pairing;
  Timer? _pairingTimer;

  // When the current pairing started, by the injected clock. A proof is overdue by this, not by the timer.
  DateTime? _pairingStarted;

  // Key challenge-response (key step 1 and step 2).
  PairedKey? _challengeKey;
  String? _challengeSc;

  /// Whether the client has completed pairing or a key challenge on this connection.
  bool get authorised => _authorised;

  /// The pairing username of the key this connection is authorised with (the UUID the client sent as `I`), or null when
  /// the connection is not authorised. The settings screen uses it to find the live session of a revoked client.
  String? get authorisedUsername => _authorised ? _authorisedKey?.username : null;

  /// The features the client sent in its first message. Empty until it sends some.
  List<String> get clientFeatures => List.unmodifiable(_clientFeatures ?? const <String>[]);

  /// Processes one text frame from the client. Frames are handled one at a time, so the returned future completes when
  /// this frame has been handled and any reply has been sent. It never completes with an error.
  Future<void> receiveText(String text) {
    final next = _queue.then((_) => _processText(text));
    _queue = next;
    return next;
  }

  /// Sends a JSON-RPC notification (for example a signal) encrypted with the session key. It does nothing until the
  /// connection is authorised, as KeePassRPC's `KeePassRPCClientConnection.Signal` does for a connection without a key.
  void sendNotification(String jsonRpc) {
    final channel = _crypto;
    if (_closed || !_authorised || channel == null || jsonRpc.isEmpty) return;
    _send(_jsonRpcFrame(channel.encrypt(jsonRpc)));
  }

  /// The transport calls this when the socket closes for any reason. It cancels a pending pairing and any timer, and
  /// the session accepts no more frames. It does not call the [close] callback.
  void transportClosed() {
    _shutdown();
  }

  // ---------------------------------------------------------------------------------------------------------------
  // Dispatch (`KeePassRPCClientConnection.ReceiveMessage`)

  Future<void> _processText(String text) async {
    if (_closed) return;
    try {
      await _dispatch(text);
    } catch (error) {
      // Only the type is logged: the message may hold secrets.
      l.e('kprpc: session stopped after an internal error (${error.runtimeType})');
      _closeConnection(KprpcCloseReason.sessionError);
    }
  }

  Future<void> _dispatch(String text) async {
    Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      decoded = null;
    }
    if (decoded is! Map<String, dynamic>) {
      _abortWithError(
        _errorEnvelope(
          protocol: 'error',
          code: KprpcErrorCode.invalidMessage,
          messageParams: const ["Contents can't be interpreted as an SRPEncapsulatedMessage"],
          srp: const {'securityLevel': 0},
        ),
      );
      return;
    }
    final message = decoded;

    // Features are kept from the first message that has them (`KeePassRPCClientConnection.ReceiveMessage`).
    final features = _stringList(message['features']);
    if (features != null && _clientFeatures == null) {
      _clientFeatures = features;
    }

    // Matching versions are trusted. A different version needs the required features (`ReceiveMessage`,
    // `ClientSupportsRequiredFeatures` and `RejectClientVersion`).
    final version = _int(message['version']) ?? 0;
    if (version != kprpcProtocolVersion && !_clientSupportsRequiredFeatures()) {
      _abortWithError(
        _errorEnvelope(
          protocol: 'error',
          code: KprpcErrorCode.versionClientTooLow,
          messageParams: const ['$kprpcProtocolVersion'],
          srp: const {'securityLevel': 0},
        ),
      );
      return;
    }

    switch (message['protocol']) {
      case 'setup':
        await _receiveSetup(message);
      case 'jsonrpc':
        await _receiveJsonRpc(message['jsonrpc']);
      default:
        _abortWithError(
          _errorEnvelope(
            protocol: 'error',
            code: KprpcErrorCode.unrecognisedProtocol,
            messageParams: const ['Use setup or jsonrpc'],
            srp: const {'securityLevel': 0},
          ),
        );
    }
  }

  // ---------------------------------------------------------------------------------------------------------------
  // setup (`KeePassRPCClientConnection.KPRPCReceiveSetup`)

  Future<void> _receiveSetup(Map<String, dynamic> message) async {
    if (_authorised) {
      _abortWithError(
        _errorEnvelope(
          protocol: 'setup',
          code: KprpcErrorCode.authRestart,
          messageParams: const ['Already authorised'],
          srp: const {'securityLevel': 0},
        ),
      );
      return;
    }

    final srp = _map(message['srp']);
    if (srp != null) {
      final clientLevel = _int(srp['securityLevel']) ?? 0;
      if (clientLevel < _minimumClientSecurityLevel) {
        _refuseSecurityLevel();
        return;
      }
      switch (srp['stage']) {
        case 'identifyToServer':
          _identify(message, srp, clientLevel);
        case 'proofToServer':
          await _proof(srp);
        default:
          // KeePassRPC returns without a reply for an unknown stage (`KPRPCReceiveSetup`).
          return;
      }
      return;
    }

    final key = _map(message['key']);
    if (key == null) {
      // KeePassRPC would throw a NullReferenceException here (`KPRPCReceiveSetup` reads `kprpcm.key.securityLevel`),
      // so this is a choice.
      _abortWithError(
        _errorEnvelope(
          protocol: 'setup',
          code: KprpcErrorCode.invalidMessage,
          messageParams: const ["Contents can't be interpreted as an SRPEncapsulatedMessage"],
          srp: const {'securityLevel': 0},
        ),
      );
      return;
    }
    final clientLevel = _int(key['securityLevel']) ?? 0;
    if (clientLevel < _minimumClientSecurityLevel) {
      _refuseSecurityLevel();
      return;
    }
    final username = _nonEmptyString(key['username']);
    final cc = _nonEmptyString(key['cc']);
    final cr = _nonEmptyString(key['cr']);
    if (username != null) {
      await _keyChallengeStep1(username);
    } else if (cc != null && cr != null) {
      await _keyChallengeStep2(cc, cr);
    }
    // Otherwise KeePassRPC sends nothing (`KPRPCReceiveSetup`), and so does this.
  }

  /// The client's security level is below the minimum. The reply goes out and then the connection closes, as in
  /// `KPRPCReceiveSetup`: nothing more can be done on it.
  void _refuseSecurityLevel() {
    _refuseSetup(
      _errorEnvelope(
        protocol: 'setup',
        code: KprpcErrorCode.authClientSecurityLevelTooLow,
        messageParams: ['$_minimumClientSecurityLevel'],
      ),
    );
  }

  /// Sends [reply] and then closes the connection ([KprpcCloseReason.setupRefused]). The reply always goes out first.
  void _refuseSetup(Map<String, Object?> reply) {
    _sendError(reply);
    _closeConnection(KprpcCloseReason.setupRefused);
  }

  // ---------------------------------------------------------------------------------------------------------------
  // SRP pairing (SRPIdentifyToServer and SRPProofToServer of KeePassRPCClientConnection, and SrpPairing)

  void _identify(Map<String, dynamic> message, Map<String, dynamic> srp, int clientLevel) {
    final identifier = _nonEmptyString(srp['I']);
    final clientA = _nonEmptyString(srp['A']);
    // KeePassRPC sets `features` before the checks of I and A, so every identifyToClient reply has them, errors
    // included. The vector `auth-missing-param-I` records the same.
    final identifyStage = {'stage': 'identifyToClient', 'securityLevel': 0};

    // Only an identify that would otherwise show a dialog counts towards the throttle. One with no I or no A is refused
    // below without any user interaction. The throttle comes before any random draw, so a refused identify consumes
    // none, and it leaves no pairing code, SRP state, dialog or timer behind.
    if (identifier != null && clientA != null) {
      final retryAfter = _pairingThrottle?.tryBeginAttempt();
      if (retryAfter != null) {
        l.w('kprpc: pairing attempt refused by the throttle');
        _abandonPairing(
          KprpcCloseReason.pairingThrottled,
          _errorEnvelope(
            protocol: 'setup',
            code: KprpcErrorCode.authFailed,
            messageParams: [_throttledMessage(retryAfter)],
            srp: identifyStage,
            features: _featuresOffered(),
          ),
        );
        return;
      }
    }

    // Any identify, valid or not, starts from fresh state (as `SrpPairing.Identify` does), so it never leaves an
    // earlier handshake live. A pairing in progress ends and its dialog closes.
    _endPairing();
    _srp = null;
    _srpUsername = null;

    // The code is drawn and the salt calculated before I and A are checked, as
    // `KeePassRPCClientConnection.SRPIdentifyToServer` does after the throttle.
    final code = kprpcPairingCode(_random(4));
    final server = KprpcSrpServer(random: _random);
    final salt = server.calculatePasswordHash(code);

    if (identifier == null) {
      _sendError(
        _errorEnvelope(
          protocol: 'setup',
          code: KprpcErrorCode.authMissingParam,
          messageParams: const ['I'],
          srp: identifyStage,
          features: _featuresOffered(),
        ),
      );
      return;
    }
    if (clientA == null) {
      _sendError(
        _errorEnvelope(
          protocol: 'setup',
          code: KprpcErrorCode.authMissingParam,
          messageParams: const ['A'],
          srp: identifyStage,
          features: _featuresOffered(),
        ),
      );
      return;
    }

    server.setup();
    final result = server.handshake(clientA);
    if (result != KprpcErrorCode.success) {
      _sendError(_errorEnvelope(protocol: 'setup', code: result, srp: identifyStage, features: _featuresOffered()));
      return;
    }

    _srp = server;
    _srpUsername = identifier;
    // What the client claims to be is untrusted text that is shown beside the secret code, so only the sanitised form
    // is kept: it is what reaches the dialog and what is stored with the key.
    _clientName = _nonEmptyString(kprpcSanitiseClientName(message['clientDisplayName']));
    _clientDescription = _nonEmptyString(kprpcSanitiseClientDescription(message['clientDisplayDescription']));

    final request = KprpcPairingRequest._(
      clientDisplayName: _clientName ?? '',
      clientDisplayDescription: _clientDescription ?? '',
      requestedSecurityLevel: clientLevel,
      pairingCode: code,
    );
    _startPairing(request);

    _send(
      _jsonEncode({
        'protocol': 'setup',
        'srp': {'B': server.bHex, 's': salt, 'stage': 'identifyToClient', 'securityLevel': _serverSecurityLevel},
        'version': kprpcProtocolVersion,
        'features': _featuresOffered(),
      }),
    );
    l.i('kprpc: pairing started (requested security level $clientLevel)');
  }

  /// `KeePassRPCClientConnection.ThrottledMessage`: the seconds are rounded up, and are at least 1.
  static String _throttledMessage(Duration retryAfter) {
    final seconds = max(1, (retryAfter.inMicroseconds / Duration.microsecondsPerSecond).ceil());
    return 'Too many unsuccessful pairing attempts. Try again in $seconds seconds.';
  }

  /// Each handshake gets exactly one proof (`SrpPairing.VerifyProof`). The checks are in the same order as there.
  Future<void> _proof(Map<String, dynamic> srp) async {
    final proofStage = {'stage': 'proofToClient', 'securityLevel': 0};
    final server = _srp;
    final username = _srpUsername;
    final started = _pairingStarted;

    // A proof with no live handshake to check it against (no identify yet, an identify that failed, a handshake already
    // used up by an earlier proof) is a failure, whatever it contains.
    if (server == null || username == null || started == null || !server.handshakeComplete) {
      _abandonPairing(
        KprpcCloseReason.pairingFailed,
        _errorEnvelope(
          protocol: 'setup',
          code: KprpcErrorCode.authFailed,
          messageParams: const ['Keys do not match'],
          srp: proofStage,
        ),
      );
      return;
    }

    // The code is only valid for a limited time. This is checked on the clock before anything else, so that it holds
    // whether or not the timer has fired (timers do not advance while the machine is suspended).
    if (_now().difference(started) >= _pairingTimeout) {
      _abandonPairing(
        KprpcCloseReason.pairingTimedOut,
        _errorEnvelope(protocol: 'setup', code: KprpcErrorCode.authExpired, srp: proofStage),
      );
      return;
    }

    final clientM = _nonEmptyString(srp['M']);
    if (clientM == null) {
      // The handshake stays live and the connection stays open.
      _sendError(
        _errorEnvelope(
          protocol: 'setup',
          code: KprpcErrorCode.authMissingParam,
          messageParams: const ['M'],
          srp: proofStage,
        ),
      );
      return;
    }

    // The SRP state is dropped before the proof is compared, so the same handshake can never be checked a second time
    // whatever happens next.
    _srp = null;
    if (!server.authenticate(clientM)) {
      l.w('kprpc: pairing ended after a wrong proof');
      _abandonPairing(
        KprpcCloseReason.pairingFailed,
        _errorEnvelope(
          protocol: 'setup',
          code: KprpcErrorCode.authFailed,
          messageParams: const ['Keys do not match'],
          srp: proofStage,
        ),
      );
      return;
    }

    // The proof was right, so the pairing can no longer time out (`SRPProofToServer` stops its timer here too). Without
    // this the timer could fire while the key is being stored.
    _pairingTimer?.cancel();
    _pairingTimer = null;

    final pairing = _pairing;
    if (pairing != null && pairing.cancelRequested) return;
    final key = PairedKey(
      username: username,
      keyHex: server.key,
      expiry: _now().toUtc().add(_authorisationExpiry),
      clientName: _clientName ?? '',
      clientDescription: _clientDescription ?? '',
      securityLevel: _serverSecurityLevel,
    );
    try {
      await _storeFor(_serverSecurityLevel).write(key);
    } catch (error) {
      // The client is still authorised for this connection, but it will have to pair again after a restart.
      l.w('kprpc: could not store the paired key (${error.runtimeType})');
    }
    if (_closed || (pairing != null && pairing.cancelRequested)) return;

    _endPairing();
    // A genuine pairing: forget earlier attempts, so the user is never locked out after a success.
    _pairingThrottle?.recordSuccess();
    _authorise(key);
    _send(
      _jsonEncode({
        'protocol': 'setup',
        'srp': {'M2': server.m2, 'stage': 'proofToClient', 'securityLevel': _serverSecurityLevel},
        'version': kprpcProtocolVersion,
      }),
    );
    if (pairing != null) l.i('kprpc: paired and authorised');
  }

  // ---------------------------------------------------------------------------------------------------------------
  // Key challenge-response (`KeyChallengeResponse` and the key branch of
  // `KeePassRPCClientConnection.KPRPCReceiveSetup`)

  Future<void> _keyChallengeStep1(String username) async {
    final PairedKey? stored;
    try {
      stored = await _storeFor(_serverSecurityLevel).read(username);
    } catch (error) {
      l.w('kprpc: could not read the paired key (${error.runtimeType})');
      // No stored key for this username: the reply goes out and the connection closes, as in `KPRPCReceiveSetup`.
      _refuseSetup(
        _errorEnvelope(
          protocol: 'setup',
          code: KprpcErrorCode.authFailed,
          messageParams: const [_storedKeyMissingMessage],
        ),
      );
      return;
    }
    if (_closed) return;
    if (stored == null) {
      // No stored key for this username: the reply goes out and the connection closes, as in `KPRPCReceiveSetup`.
      _refuseSetup(
        _errorEnvelope(
          protocol: 'setup',
          code: KprpcErrorCode.authFailed,
          messageParams: const [_storedKeyMissingMessage],
        ),
      );
      return;
    }
    if (stored.username != username) {
      _sendError(
        _errorEnvelope(
          protocol: 'setup',
          code: KprpcErrorCode.authFailed,
          messageParams: const ['Username mismatch - KeePass config file is probably corrupt'],
        ),
      );
      return;
    }
    if (stored.isExpiredAt(_now())) {
      l.i('kprpc: stored key has expired, pairing required');
      _sendError(_errorEnvelope(protocol: 'setup', code: KprpcErrorCode.authExpired));
      return;
    }

    // sc is the decimal text of 32 random bytes (`KeyChallengeResponse.KeyChallengeResponse1`).
    final sc = bigIntFromBigEndian(_random(32)).toString();
    _challengeKey = stored;
    _challengeSc = sc;
    _send(
      _jsonEncode({
        'protocol': 'setup',
        'key': {'sc': sc, 'securityLevel': _serverSecurityLevel},
        'version': kprpcProtocolVersion,
        'features': _featuresOffered(),
      }),
    );
  }

  Future<void> _keyChallengeStep2(String cc, String cr) async {
    final stored = _challengeKey;
    final sc = _challengeSc;
    _challengeKey = null;
    _challengeSc = null;
    if (stored == null || sc == null) {
      // No step 1 on this connection, so there is no server challenge to check a response against. The challenge is
      // single use: it was cleared above whatever happens next. `KeyChallengeResponse.KeyChallengeResponse2` does the
      // same and sends the same text.
      _sendError(
        _errorEnvelope(
          protocol: 'setup',
          code: KprpcErrorCode.authFailed,
          messageParams: const ['Key challenge not started'],
        ),
      );
      return;
    }
    // The key may have expired since step 1, so the expiry is checked again here, as
    // `KeyChallengeResponse.KeyChallengeResponse2` does.
    if (stored.isExpiredAt(_now())) {
      _sendError(_errorEnvelope(protocol: 'setup', code: KprpcErrorCode.authExpired));
      return;
    }

    // cr = lowercase hex SHA-256 of UTF-8("1" + K + sc + cc), K as its 64-character hex string
    // (`KeyChallengeResponse.KeyChallengeResponse2`).
    final expectedCr = _sha256Hex('1${stored.keyHex}$sc$cc');
    final matched = constantTimeEquals(utf8.encode(cr.toLowerCase()), utf8.encode(expectedCr));
    if (!matched) {
      l.w('kprpc: key challenge response did not match');
      _sendError(
        _errorEnvelope(protocol: 'setup', code: KprpcErrorCode.authFailed, messageParams: const ['Keys do not match']),
      );
      return;
    }

    final sr = _sha256Hex('0${stored.keyHex}$sc$cc');
    _authorise(stored);
    _send(
      _jsonEncode({
        'protocol': 'setup',
        'key': {'sr': sr, 'securityLevel': _serverSecurityLevel},
        'version': kprpcProtocolVersion,
      }),
    );
    l.i('kprpc: authorised with stored key');
  }

  // ---------------------------------------------------------------------------------------------------------------
  // jsonrpc (`KeePassRPCClientConnection.KPRPCReceiveJSONRPC`)

  Future<void> _receiveJsonRpc(Object? container) async {
    final channel = _crypto;
    if (!_authorised || channel == null) {
      // Nothing is decrypted or dispatched before the connection is authorised, as in `KPRPCReceiveJSONRPC`.
      // AUTH_FAILED is used because the extension clears its stored key on AUTH_RESTART (`kprpcClient.ts:299-306`).
      _sendError(
        _errorEnvelope(protocol: 'error', code: KprpcErrorCode.authFailed, messageParams: const ['Not authorised']),
      );
      return;
    }

    final parsed = KprpcEncryptedContainer.fromJson(container);
    final request = parsed == null ? null : channel.decrypt(parsed);
    if (request == null) {
      // A message with no container, or one that does not decrypt, is dropped without a reply, as in
      // `KPRPCReceiveJSONRPC`.
      l.w('kprpc: dropped a message that did not decrypt');
      return;
    }

    final String? response;
    try {
      response = await _handleJsonRpc(request, clientFeatures);
    } catch (error) {
      l.e('kprpc: JSON-RPC handler failed (${error.runtimeType}); no reply sent');
      return;
    }
    if (_closed) return;
    final current = _crypto;
    if (current == null) return;

    // No output from the dispatcher (a request with no id, or with no method name) means "write nothing", and the
    // session stays authorised. `KPRPCReceiveJSONRPC` drops the same two requests: it catches the exceptions Jayrock
    // throws for them.
    if (response == null || response.isEmpty) return;

    final KprpcEncryptedContainer encrypted;
    try {
      encrypted = current.encrypt(response);
    } catch (error) {
      // Only a failure to encrypt the reply gets AUTH_RESTART "Encryption error", and de-authorises
      // (`KPRPCReceiveJSONRPC`).
      l.e('kprpc: could not encrypt the JSON-RPC reply (${error.runtimeType})');
      _abortWithError(
        _errorEnvelope(protocol: 'error', code: KprpcErrorCode.authRestart, messageParams: const ['Encryption error']),
      );
      return;
    }
    _send(_jsonRpcFrame(encrypted));
  }

  // ---------------------------------------------------------------------------------------------------------------
  // Helpers

  static const String _storedKeyMissingMessage =
      'Stored key not found - Caused by changed Firefox profile or KeePass instance; changed OS user credentials; '
      'or KeePass config file may be corrupt';

  PairedKeyStore _storeFor(int level) => level == 3 ? _memoryKeyStore : _keyStore;

  void _authorise(PairedKey key) {
    _crypto = KprpcChannelCrypto(keyHex: key.keyHex, random: _random);
    _authorisedKey = key;
    // A reconnect with the stored key sends no clientDisplayName (only identify does), so the name comes from the
    // paired key the client was authorised with. The stored text is sanitised again, as it is at pairing.
    _clientName = _nonEmptyString(kprpcSanitiseClientName(key.clientName));
    _authorised = true;
  }

  void _startPairing(KprpcPairingRequest request) {
    _pairing = request;
    _pairingStarted = _now();
    _pairingTimer = Timer(_pairingTimeout, () => _onPairingTimeout(request));
    unawaited(request._cancelRequested.future.then((_) => _onPairingCancelled(request)));
    unawaited(
      Future<void>.sync(() => _onPairingRequested(request)).catchError((Object error, StackTrace stack) {
        l.w('kprpc: pairing dialog failed (${error.runtimeType}); cancelling pairing');
        request.cancel();
      }),
    );
  }

  void _onPairingCancelled(KprpcPairingRequest request) {
    if (_closed || !identical(_pairing, request) || request.isFinished) return;
    l.i('kprpc: pairing cancelled by the user');
    _closeConnection(KprpcCloseReason.pairingCancelled);
  }

  void _onPairingTimeout(KprpcPairingRequest request) {
    if (_closed || !identical(_pairing, request) || request.isFinished) return;
    l.i('kprpc: pairing timed out');
    // As `KeePassRPCClientConnection.OnPairingTimeout` does, the client is told before the connection closes.
    _abandonPairing(
      KprpcCloseReason.pairingTimedOut,
      _errorEnvelope(
        protocol: 'setup',
        code: KprpcErrorCode.authExpired,
        srp: const {'stage': 'proofToClient', 'securityLevel': 0},
      ),
    );
  }

  /// Gives up on a pairing (`KeePassRPCClientConnection.AbandonPairing`): sends [reply] to the client, then marks the
  /// pairing request as cancel-requested before it finishes, so the dialog sees a cancel and the listener does nothing,
  /// and closes the connection. The reply always goes out before the close callback is invoked.
  void _abandonPairing(KprpcCloseReason reason, Map<String, Object?> reply) {
    _sendError(reply);
    final pairing = _pairing;
    if (pairing != null && !pairing.cancelRequested) pairing._cancelRequested.complete();
    _closeConnection(reason);
  }

  /// Ends the current pairing (if any) without closing the connection, and completes its [KprpcPairingRequest.done].
  void _endPairing() {
    _pairingTimer?.cancel();
    _pairingTimer = null;
    _pairingStarted = null;
    final pairing = _pairing;
    _pairing = null;
    pairing?._finish();
  }

  bool _clientSupportsRequiredFeatures() {
    final features = _clientFeatures;
    return features != null && clientFeaturesRequired.every(features.contains);
  }

  /// Clears the connection's authorisation and sends an error (KeePassRPC's `AbortWithMessageToClient`).
  void _abortWithError(Map<String, Object?> error) {
    _authorised = false;
    _clientFeatures = null;
    _crypto = null;
    _sendError(error);
  }

  void _sendError(Map<String, Object?> envelope) {
    final error = _map(envelope['error']);
    l.w('kprpc: sent error ${error?['code'] ?? 'unknown'}');
    _send(_jsonEncode(envelope));
  }

  void _closeConnection(KprpcCloseReason reason) {
    if (_closed) return;
    _shutdown();
    _close(reason);
  }

  void _shutdown() {
    if (_closed) return;
    _closed = true;
    _endPairing();
    _srp = null;
    _srpUsername = null;
    _authorised = false;
    _authorisedKey = null;
    _crypto = null;
    _clientFeatures = null;
    _challengeKey = null;
    _challengeSc = null;
  }

  Map<String, Object?> _errorEnvelope({
    required String protocol,
    required KprpcErrorCode code,
    List<String>? messageParams,
    Map<String, Object?>? srp,
    List<String>? features,
  }) {
    return {
      'protocol': protocol,
      'srp': ?srp,
      'version': kprpcProtocolVersion,
      'features': ?features,
      'error': {'code': code.wireName, 'messageParams': ?messageParams},
    };
  }

  String _jsonRpcFrame(KprpcEncryptedContainer container) =>
      _jsonEncode({'protocol': 'jsonrpc', 'jsonrpc': container.toJson(), 'version': kprpcProtocolVersion});

  static String _jsonEncode(Object? value) => jsonEncode(value);

  static String _sha256Hex(String text) => hex.encode(digest.sha256.convert(utf8.encode(text)).bytes);

  static Map<String, dynamic>? _map(Object? value) => value is Map<String, dynamic> ? value : null;

  static int? _int(Object? value) => value is int ? value : null;

  static String? _nonEmptyString(Object? value) => value is String && value.isNotEmpty ? value : null;

  static List<String>? _stringList(Object? value) => value is List ? value.whereType<String>().toList() : null;
}
