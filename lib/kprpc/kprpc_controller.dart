/// The lifecycle of the KeePassRPC server for the Kee browser extension (plan sections 6.1, 7 and 9 K1 step 6, K2, K4).
///
/// On the web the controller runs one event session (the DOM-event bridge, wire-compatible with Kee Vault 1). The
/// session is active only in the tab that holds the active-tab lock. On desktop it runs the loopback WebSocket server
/// with one secure session per connection. The app's vault changes are turned into signals (DATABASE_OPEN, ...) that go
/// to the event session and to every authorised WebSocket session.
///
/// Nothing logged here includes payloads, tokens, codes or keys. Extension reads and lookups do not count as user
/// activity for the idle lock (plan P1-D7), so this file does not touch `IdleLockController`. Writes do, but through
/// `VaultCubit.onVaultSaved`, which every local save calls.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:public_suffix/public_suffix.dart';
import 'package:keevault/app_package_info.dart';
import 'package:keevault/config/platform.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/generator_profiles_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/kprpc/app/kprpc_settings.dart';
import 'package:keevault/kprpc/app/kprpc_signal_tracker.dart';
import 'package:keevault/kprpc/app/vault_port_adapter.dart';
import 'package:keevault/kprpc/jsonrpc/dispatcher.dart';
import 'package:keevault/kprpc/kprpc_features.dart';
import 'package:keevault/kprpc/kprpc_ui_delegate.dart';
import 'package:keevault/kprpc/passkeys/passkey_feature.dart';
import 'package:keevault/kprpc/service/kprpc_service.dart';
import 'package:keevault/kprpc/service/standard_icons.dart';
import 'package:keevault/kprpc/session/deferred_paired_key_store.dart';
import 'package:keevault/kprpc/session/paired_key_store.dart';
import 'package:keevault/kprpc/session/paired_key_store_secure.dart';
import 'package:keevault/kprpc/session/pairing_throttle.dart';
import 'package:keevault/kprpc/session/secure_session.dart';
import 'package:keevault/kprpc/transport/event_session.dart';
import 'package:keevault/kprpc/transport/heartbeat.dart';
import 'package:keevault/kprpc/transport/kee_addon_bridge.dart';
import 'package:keevault/kprpc/transport/websocket_server.dart';
import 'package:keevault/logging/logger.dart';
import 'package:keevault/web/tab_coordinator.dart';

/// Loads the standard icons. The app reads them from its asset bundle; tests pass their own.
typedef KprpcIconsLoader = Future<List<String>> Function();

/// Reads the app's package information (the version for `GetApplicationMetadata`).
typedef KprpcPackageInfoLoader = Future<PackageInfo> Function();

/// How often the account's client token is re-checked while the web event session is connected. Token refreshes that
/// do not emit an account state (they only change `User.tokens`) are picked up within this interval.
const Duration kprpcTokenRecheckInterval = Duration(seconds: 60);

/// Calls [onTick] every [interval] until the returned function is called. Tests pass a fake clock.
typedef KprpcTicker = void Function() Function(Duration interval, void Function() onTick);

/// Makes the WebSocket server. Tests pass a fake; the default wraps [KprpcWebSocketServer].
typedef KprpcServerFactory = KprpcServerHandle Function({
  required int port,
  required KprpcConnectionHandler onConnection,
});

/// Opens the paired-key store (the OS secret store, or memory only when there is none).
typedef KprpcKeyStoreFactory = Future<SecurePairedKeyStore> Function();

/// The part of the WebSocket server that the controller uses. [KprpcWebSocketServer] is a final class, so it is
/// wrapped.
abstract interface class KprpcServerHandle {
  Future<KprpcServerStartResult> start();
  Future<void> stop();
}

/// Whether paired keys survive a restart. [unknown] until the key store has opened (or timed out), so the UI shows no
/// notice yet. [memoryOnly] is the notice's case: the user must pair again after each start.
enum KprpcKeyStorePersistence {
  /// The key store is still opening.
  unknown,

  /// Keys are kept in the OS secret store.
  persistent,

  /// Keys are kept in memory only: no secret store, or it did not answer in time, or a write failed.
  memoryOnly,
}

/// How long the paired-key store may take to open (including the secret store's own answer) before the app carries on
/// with memory-only keys. The connection itself does not wait for it.
const Duration kprpcKeyStoreOpenTimeout = Duration(seconds: 10);

/// The state of the desktop server, for the UI.
enum KprpcServerStatus {
  /// Not running: disabled in the settings, or not supported on this platform.
  stopped,

  /// Listening on the loopback port.
  running,

  /// The port is used by another program (P1-D3). The delegate has been told.
  portConflict,

  /// Any other failure to start. The delegate has been told.
  failed,
}

/// What the UI shows about the desktop server.
final class KprpcServerState {
  const KprpcServerState({
    required this.status,
    required this.port,
    required this.authorisedSessions,
    required this.keyStore,
  });

  final KprpcServerStatus status;

  /// The port the server listens on, or was asked to listen on.
  final int port;

  /// How many WebSocket clients are connected and authorised.
  final int authorisedSessions;

  /// Whether paired keys survive a restart (see [KprpcKeyStorePersistence]).
  final KprpcKeyStorePersistence keyStore;

  @override
  bool operator ==(Object other) =>
      other is KprpcServerState &&
      other.status == status &&
      other.port == port &&
      other.authorisedSessions == authorisedSessions &&
      other.keyStore == keyStore;

  @override
  int get hashCode => Object.hash(status, port, authorisedSessions, keyStore);
}

/// A paired client, for the settings screen. The key is not included.
final class KprpcPairedClient {
  const KprpcPairedClient({
    required this.username,
    required this.clientName,
    required this.clientDescription,
    required this.expiry,
    required this.securityLevel,
  });

  /// The pairing username (what [KprpcController.revokePairedClient] takes).
  final String username;
  final String clientName;
  final String clientDescription;
  final DateTime expiry;
  final int securityLevel;
}

/// One accepted WebSocket connection and its secure session.
class _LiveConnection {
  _LiveConnection(this.connection, this.session);

  final KprpcWebSocketConnection connection;
  final KprpcSecureSession session;
  StreamSubscription<String>? subscription;
}

/// Owns the KeePassRPC server: the dispatcher with the service registered, the web event session, and the desktop
/// WebSocket server with its sessions. Build it once the cubits exist, call [start], and [dispose] it with the app.
class KprpcController {
  KprpcController({
    required this.vaultCubit,
    required this.accountCubit,
    required this.entryCubit,
    required this.generatorProfilesCubit,
    required this.delegate,
    required this.settings,
    this.tabCoordinator,
    this.tabCoordinatorStarted,
    this.suffixRules,
    KprpcIconsLoader? loadStandardIcons,
    KprpcPackageInfoLoader? loadPackageInfo,
    KeeAddonBridge Function()? bridgeFactory,
    Stream<void> Function()? heartbeatFactory,
    KprpcTicker? ticker,
    KprpcServerFactory? serverFactory,
    KprpcKeyStoreFactory? keyStoreFactory,
    this.keyStoreTimeout = kprpcKeyStoreOpenTimeout,
    KprpcPairingThrottle? pairingThrottle,
    bool Function()? passkeySelfTest,
  }) : capabilities = PlatformCapabilities.current,
       _loadStandardIcons = loadStandardIcons ?? _defaultLoadStandardIcons,
       _loadPackageInfo = loadPackageInfo ?? loadAppPackageInfo,
       _bridgeFactory = bridgeFactory ?? createKeeAddonBridge,
       _heartbeatFactory = heartbeatFactory ?? createHeartbeat,
       _ticker = ticker ?? _defaultTicker,
       _serverFactory = serverFactory ?? _defaultServerFactory,
       _keyStoreFactory = keyStoreFactory ?? _openPlatformKeyStore,
       _pairingThrottle = pairingThrottle ?? KprpcPairingThrottle(),
       _passkeySelfTest = passkeySelfTest ?? passkeySelfTestPassed;

  final VaultCubit vaultCubit;
  final AccountCubit accountCubit;
  final EntryCubit entryCubit;
  final GeneratorProfilesCubit generatorProfilesCubit;
  final KprpcUiDelegate delegate;
  final KprpcSettingsSource settings;

  /// The web tab coordinator. Its role decides whether the event session is active.
  final TabCoordinator? tabCoordinator;

  /// Completes when [tabCoordinator] has finished its `start()`. The role is only trusted after that.
  final Future<void>? tabCoordinatorStarted;

  /// What the platform can do. Read once, when the controller is built.
  final PlatformCapabilities capabilities;

  /// The public suffix rules for URL matching. Defaults to the app's list (`DefaultSuffixRules`, set at start-up).
  final SuffixRules? suffixRules;
  final KprpcIconsLoader _loadStandardIcons;
  final KprpcPackageInfoLoader _loadPackageInfo;
  final KeeAddonBridge Function() _bridgeFactory;
  final Stream<void> Function() _heartbeatFactory;
  final KprpcTicker _ticker;
  final KprpcServerFactory _serverFactory;
  final KprpcKeyStoreFactory _keyStoreFactory;

  // One throttle for the controller's whole lifetime, shared by every connection and kept across [restartServer], so
  // reconnecting (or restarting the server) does not give a guesser a fresh allowance of pairing attempts.
  final KprpcPairingThrottle _pairingThrottle;

  // Passkeys (plan P4.3, P4.4): the self-test, cached for the process, and the setting, which is read again for each
  // session, so a change applies to the next session.
  final bool Function() _passkeySelfTest;

  KprpcPasskeyGate get _passkeyGate =>
      KprpcPasskeyGate(enabled: () => settings.passkeysEnabled, selfTestPassed: _passkeySelfTest);

  /// [base] with the passkey feature added at the end when the server offers passkeys (see `withPasskeyFeature`).
  List<String> _offeredFeatures(List<String> base) => withPasskeyFeature(base, offered: _passkeyGate.offered);

  /// The longest the key store may take to open before the memory-only store is used.
  final Duration keyStoreTimeout;

  bool _started = false;
  bool _disposed = false;
  KprpcDispatcher? _dispatcher;
  VaultCubitKprpcPort? _port;
  KprpcSignalTracker? _signals;
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  // Web.
  KprpcEventSession? _eventSession;
  final ValueNotifier<KeeConnectionState> _inactiveConnection = ValueNotifier(KeeConnectionState.inactive);

  // Desktop.
  KprpcServerHandle? _server;
  int _serverPort = kprpcDefaultWebSocketPort;
  KprpcServerStatus _status = KprpcServerStatus.stopped;
  Future<SecurePairedKeyStore>? _keyStoreFuture;
  KprpcKeyStorePersistence _persistence = KprpcKeyStorePersistence.unknown;

  /// What the sessions use for keys. It waits for the real store, so the server does not have to.
  late final PairedKeyStore _sessionStore = DeferredPairedKeyStore(_ensureKeyStore);
  final List<_LiveConnection> _sessions = [];
  Future<void> _serverOps = Future<void>.value();
  final ValueNotifier<KprpcServerState> _serverState = ValueNotifier(
    const KprpcServerState(
      status: KprpcServerStatus.stopped,
      port: kprpcDefaultWebSocketPort,
      authorisedSessions: 0,
      keyStore: KprpcKeyStorePersistence.unknown,
    ),
  );

  // The token last sent to the event session. Null means signed out (`{tokens: {}}`).
  bool _tokensSent = false;
  String? _lastClientToken;

  // Re-checks the token while the event session is connected. Cancelled when the session is not connected.
  void Function()? _cancelTokenRecheck;

  /// The web connection state for the UI. Inactive on the desktop and before [start].
  ValueListenable<KeeConnectionState> get connectionState => _eventSession?.state ?? _inactiveConnection;

  /// The desktop server state for the UI.
  ValueListenable<KprpcServerState> get serverState => _serverState;

  /// Builds the dispatcher and starts the transports the platform supports. Completes once they are started (on the
  /// web, once the tab role is known).
  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;

    final icons = await _loadStandardIcons();
    if (_disposed) return;

    final dispatcher = _dispatcher = KprpcDispatcher();
    final port = _port = VaultCubitKprpcPort(
      vaultCubit: vaultCubit,
      accountCubit: accountCubit,
      entryCubit: entryCubit,
      generatorProfilesCubit: generatorProfilesCubit,
      delegate: delegate,
      loadAppVersion: _loadAppVersion,
      platform: KeeVaultPlatform.operatingSystem,
      extensionConnected: _extensionConnected,
      onFocusRequired: _requestWebFocus,
    );
    KprpcService(
      port,
      standardIconsBase64: icons,
      suffixRules: suffixRules ?? DefaultSuffixRules.rules,
      passkeys: _passkeyGate,
    ).registerOn(dispatcher);

    _signals = KprpcSignalTracker(vaultCubit.state);
    _subscriptions
      ..add(vaultCubit.stream.listen(_onVaultState))
      ..add(accountCubit.stream.listen((_) => _syncTokens()));

    if (capabilities.supportsKeeEventBridge) await _startWebSession();
    if (capabilities.supportsKeeWebSocketServer) {
      await _enqueueServerOp(() => _startServer());
    }
  }

  // ---- Web ---------------------------------------------------------------------------------------------------------

  static const String _eventClientName = 'Kee';

  Future<void> _startWebSession() async {
    final dispatcher = _dispatcher!;
    final session = _eventSession = KprpcEventSession(
      bridge: _bridgeFactory(),
      // Only the Kee browser extension connects through the page's event bridge, and it sends no display name on this
      // transport, so the audit lines name it here.
      handleRequest: (request, features) => dispatcher.handle(
        request,
        KprpcCallContext(features: features, sessionKind: KprpcSessionKind.event, clientName: _eventClientName),
      ),
      showGenerator: delegate.showGenerator,
      buildSignal: (signal) => dispatcher.buildSignal(signal, kind: KprpcSessionKind.event),
      heartbeat: _heartbeatFactory(),
      featuresOffered: () => _offeredFeatures(eventFeaturesOffered),
    );
    _syncTokens();
    session.state.addListener(_onConnectionStateChanged);

    final tabs = tabCoordinator;
    if (tabs == null) {
      session.activate();
      return;
    }
    if (tabCoordinatorStarted != null) await tabCoordinatorStarted;
    if (_disposed) return;
    tabs.role.addListener(_onTabRoleChanged);
    _onTabRoleChanged();
  }

  /// Re-checks the token every [kprpcTokenRecheckInterval] while the extension is connected, and stops when it is not.
  void _onConnectionStateChanged() {
    final state = _eventSession?.state.value;
    final connected = state == KeeConnectionState.enabled || state == KeeConnectionState.connected;
    if (connected && _cancelTokenRecheck == null) {
      _cancelTokenRecheck = _ticker(kprpcTokenRecheckInterval, _syncTokens);
    } else if (!connected) {
      _cancelTokenRecheck?.call();
      _cancelTokenRecheck = null;
    }
  }

  void _onTabRoleChanged() {
    final session = _eventSession;
    final tabs = tabCoordinator;
    if (session == null || tabs == null || _disposed) return;
    if (tabs.role.value == TabRole.active) {
      session.activate();
    } else {
      session.deactivate();
    }
  }

  /// The focus request on the web (`{focusRequired: true}`), which Kee Vault 1 uses to bring the tab forward.
  void _requestWebFocus() => _eventSession?.requestFocus();

  /// Sends the account's client token (or `{}` when signed out or on a free vault) to the event session, when it
  /// changed.
  void _syncTokens() {
    final session = _eventSession;
    if (session == null || _disposed) return;
    final user = accountCubit.currentUserIfKnown;
    final client = user?.tokens?.client;
    final token = client == null || client.isEmpty ? null : client;
    if (_tokensSent && token == _lastClientToken) return;
    _tokensSent = true;
    _lastClientToken = token;
    session.setTokens(token == null ? null : {'client': token});
  }

  // ---- Signals -----------------------------------------------------------------------------------------------------

  void _onVaultState(VaultState state) {
    final signal = _signals?.onState(state);
    if (signal != null) _emitSignal(signal);
    _syncTokens();
  }

  /// The app is quitting. Sends EXITING (12) to every connected client. The app calls it on the quit path, before the
  /// vault is locked.
  void notifyExiting() => _emitSignal(kprpcSignalExiting);

  void _emitSignal(int signal) {
    if (_disposed) return;
    _eventSession?.sendSignal(signal);
    final dispatcher = _dispatcher;
    if (dispatcher != null) {
      for (final live in _sessions.toList()) {
        if (!live.session.authorised) continue;
        live.session.sendNotification(dispatcher.buildSignal(signal, kind: KprpcSessionKind.websocket));
      }
    }
    _refreshServerState();
  }

  /// Whether a client is connected: the event session is live, or a WebSocket client is authorised.
  bool _extensionConnected() {
    final state = _eventSession?.state.value;
    if (state == KeeConnectionState.enabled || state == KeeConnectionState.connected) return true;
    return _sessions.any((live) => live.session.authorised);
  }

  // ---- Desktop server ----------------------------------------------------------------------------------------------

  /// Starts the server again with the current settings (the port or the enabled flag changed). Stops the running server
  /// and closes its connections first.
  Future<void> restartServer() {
    if (!capabilities.supportsKeeWebSocketServer) return Future<void>.value();
    return _enqueueServerOp(() async {
      await _stopServer();
      await _startServer();
    });
  }

  Future<void> _enqueueServerOp(Future<void> Function() op) {
    final next = _serverOps.then((_) => op()).catchError((Object error) {
      l.e('kprpc: server operation failed (${error.runtimeType})');
    });
    _serverOps = next;
    return next;
  }

  Future<void> _startServer() async {
    if (_disposed) return;
    if (!settings.serverEnabled) {
      _setStatus(KprpcServerStatus.stopped);
      return;
    }
    final port = _serverPort = settings.serverPort;
    // The store opens in the background. The server binds now, and a key lookup waits for the store if it needs to.
    unawaited(_ensureKeyStore());
    if (_disposed) return;

    final server = _server = _serverFactory(port: port, onConnection: _onConnection);
    final result = await server.start();
    if (_disposed) {
      // Disposed while starting: do not leave a listener behind.
      await server.stop();
      return;
    }
    switch (result.status) {
      case KprpcServerStartStatus.started:
        _setStatus(KprpcServerStatus.running);
      case KprpcServerStartStatus.addressInUse:
        _server = null;
        _setStatus(KprpcServerStatus.portConflict);
        delegate.reportPortConflict(port);
      case KprpcServerStartStatus.unsupported:
        _server = null;
        _setStatus(KprpcServerStatus.stopped);
      case KprpcServerStartStatus.failed:
        _server = null;
        _setStatus(KprpcServerStatus.failed);
        delegate.reportServerFailure();
    }
  }

  Future<void> _stopServer() async {
    for (final live in _sessions.toList()) {
      live.session.transportClosed();
    }
    _sessions.clear();
    final server = _server;
    _server = null;
    if (server != null) await server.stop();
    _setStatus(KprpcServerStatus.stopped);
  }

  void _onConnection(KprpcWebSocketConnection connection) {
    final dispatcher = _dispatcher;
    if (dispatcher == null || _disposed) {
      unawaited(connection.close());
      return;
    }
    // Late so that the handler can read the client's name from the session it belongs to (the passkey audit lines).
    late final KprpcSecureSession session;
    session = KprpcSecureSession(
      send: connection.send,
      close: (_) => unawaited(connection.close()),
      keyStore: _sessionStore,
      pairingThrottle: _pairingThrottle,
      onPairingRequested: delegate.showPairing,
      // A null reply (a notification) is sent as nothing; the session stays authorised.
      handleJsonRpc: (request, features) => dispatcher.handle(
        request,
        KprpcCallContext(features: features, sessionKind: KprpcSessionKind.websocket, clientName: session.clientName),
      ),
      featuresOffered: () => _offeredFeatures(websocketFeaturesOffered),
    );
    final live = _LiveConnection(connection, session);
    _sessions.add(live);
    live.subscription = connection.messages.listen((text) {
      unawaited(session.receiveText(text).then((_) => _refreshServerState()));
    });
    unawaited(
      connection.done.then((_) {
        session.transportClosed();
        unawaited(live.subscription?.cancel());
        _sessions.remove(live);
        _refreshServerState();
      }),
    );
  }

  /// Opens the key store once. Never fails: when the platform store does not answer within [keyStoreTimeout], or fails,
  /// the keys are kept in memory. A late answer from the platform store is dropped, so it cannot replace the store that
  /// a session is already using.
  Future<SecurePairedKeyStore> _ensureKeyStore() => _keyStoreFuture ??= _openKeyStore();

  Future<SecurePairedKeyStore> _openKeyStore() async {
    SecurePairedKeyStore store;
    try {
      final pending = _keyStoreFactory();
      // Subscribed here, so that an error after the timeout is not reported as unhandled.
      unawaited(pending.then<void>((_) {}, onError: (Object _) {}));
      store = await pending.timeout(keyStoreTimeout);
    } on TimeoutException {
      l.w('kprpc: the secret store did not answer in time; paired keys are kept in memory for this run');
      store = await SecurePairedKeyStore.open(file: null);
    } on Object catch (error) {
      l.w('kprpc: the paired-key store could not be opened (${error.runtimeType}); keys are kept in memory');
      store = await SecurePairedKeyStore.open(file: null);
    }
    _persistence = store.isPersistent ? KprpcKeyStorePersistence.persistent : KprpcKeyStorePersistence.memoryOnly;
    _refreshServerState();
    return store;
  }

  /// The clients that have paired with this app, for the settings screen. Empty where there is no desktop server.
  Future<List<KprpcPairedClient>> pairedClients() async {
    if (!capabilities.supportsKeeWebSocketServer) return const [];
    final keys = await (await _ensureKeyStore()).list();
    return [
      for (final key in keys)
        KprpcPairedClient(
          username: key.username,
          clientName: key.clientName,
          clientDescription: key.clientDescription,
          expiry: key.expiry,
          securityLevel: key.securityLevel,
        ),
    ];
  }

  /// Forgets the key of a paired client. A connection that is open with that key is closed too.
  Future<void> revokePairedClient(String username) async {
    if (!capabilities.supportsKeeWebSocketServer) return;
    await (await _ensureKeyStore()).delete(username);
    for (final live in _sessions.toList()) {
      if (live.session.authorisedUsername != username) continue;
      live.session.transportClosed();
      unawaited(live.connection.close());
    }
    _refreshServerState();
  }

  void _setStatus(KprpcServerStatus status) {
    _status = status;
    _refreshServerState();
  }

  void _refreshServerState() {
    if (_disposed) return;
    _serverState.value = KprpcServerState(
      status: _status,
      port: _serverPort,
      authorisedSessions: _sessions.where((live) => live.session.authorised).length,
      keyStore: _persistence,
    );
  }

  // ---- Lifecycle ---------------------------------------------------------------------------------------------------

  /// Stops everything and releases the notifiers. Safe to call more than once.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
    tabCoordinator?.role.removeListener(_onTabRoleChanged);
    _cancelTokenRecheck?.call();
    _cancelTokenRecheck = null;
    _eventSession?.state.removeListener(_onConnectionStateChanged);
    _eventSession?.dispose();
    _eventSession = null;
    _port?.dispose();
    for (final live in _sessions.toList()) {
      live.session.transportClosed();
    }
    _sessions.clear();
    final server = _server;
    _server = null;
    if (server != null) unawaited(server.stop());
    _inactiveConnection.dispose();
    _serverState.dispose();
  }

  // ---- Defaults ----------------------------------------------------------------------------------------------------

  static Future<List<String>> _defaultLoadStandardIcons() => loadKprpcStandardIcons();

  /// The app's version for `GetApplicationMetadata`. Read on first use only (never at start-up). The web build has it
  /// as a build-time constant (see [loadAppPackageInfo]).
  Future<String> _loadAppVersion() async => (await _loadPackageInfo()).version;

  static void Function() _defaultTicker(Duration interval, void Function() onTick) {
    final timer = Timer.periodic(interval, (_) => onTick());
    return timer.cancel;
  }

  static KprpcServerHandle _defaultServerFactory({required int port, required KprpcConnectionHandler onConnection}) =>
      _WebSocketServerHandle(KprpcWebSocketServer(port: port, onConnection: onConnection));

  static Future<SecurePairedKeyStore> _openPlatformKeyStore() async =>
      SecurePairedKeyStore.open(file: await openPlatformKprpcSecretFile());
}

/// Wraps the platform's [KprpcWebSocketServer] for the controller.
final class _WebSocketServerHandle implements KprpcServerHandle {
  _WebSocketServerHandle(this._server);

  final KprpcWebSocketServer _server;

  @override
  Future<KprpcServerStartResult> start() => _server.start();

  @override
  Future<void> stop() => _server.stop();
}
