/// The loopback WebSocket server that the Kee browser extension connects to (plan §3.1, §7.4, K4).
///
/// This file is platform-neutral and must stay importable on the web. The server itself is in `websocket_server_io.dart`
/// (VM: Windows, macOS, Linux). `websocket_server_stub.dart` reports [KprpcServerStartStatus.unsupported].
///
/// What the server does, in short (details in the implementation):
/// - binds `127.0.0.1` only, never another address and never `::1` (the extension connects to `127.0.0.1`,
///   `WebsocketSession.ts:86`);
/// - answers every plain HTTP request with `404` and an empty body, which includes `/pingAvailabilityTest`;
/// - upgrades to a WebSocket only at `/` and only when the `Origin` header starts with a permitted prefix. Any other
///   upgrade is dropped before a reply is sent (no `101`, no error body);
/// - accepts text frames only. A binary frame closes the connection;
/// - closes a connection whose message is larger than [KprpcWebSocketServer]'s `maxMessageBytes`, without passing the
///   message on (dart:io has already buffered it by then; see [kprpcWebSocketMaxMessageBytes]);
/// - refuses new upgrades beyond `maxConnections` open connections.
library;

import 'websocket_server_stub.dart' if (dart.library.io) 'websocket_server_io.dart' as impl;

/// The origin prefixes KeePassRPC permits when `KeePassRPC.webSocket.permittedOrigins` is not set. Copied from
/// `KeePassRPCExt.DeterminePermittedOrigins`. Matching is a case-sensitive prefix test, as C# `StartsWith` is used
/// there (`KeePassRPCServer.ValidateOrigin`).
const List<String> kprpcDefaultPermittedOrigins = [
  'resource://gre-resources',
  'ms-browser-extension://',
  'safari-web-extension://',
  'moz-extension://',
  'chrome-extension://',
];

/// The default port (`KeePassRPCExt.FindKeePassRPCPort`, `KeePassRPC.webSocket.port`, and `WebsocketSession.ts`).
const int kprpcDefaultWebSocketPort = 12546;

/// The largest incoming message (its UTF-8 size) that the server accepts. A larger message closes the connection with
/// 1009 and never reaches the session. dart:io's WebSocket delivers whole messages, so the check runs after the message
/// has been buffered: it stops oversized input being processed, not the memory it took. That is acceptable because
/// only a local process can connect, and one running as the same user can do more harm in other ways (plan §10).
/// Outgoing messages are not limited.
const int kprpcWebSocketMaxMessageBytes = 16 * 1024 * 1024;

/// How many WebSocket connections may be open at once (including upgrades in progress). A local process cannot use the
/// server to hold more than this many connections. Further upgrades are dropped without a reply until one closes.
const int kprpcWebSocketMaxConnections = 16;

/// One accepted WebSocket connection. The server creates it after the upgrade and gives it to the connection handler.
abstract interface class KprpcWebSocketConnection {
  /// The `Origin` header the connection was accepted with, for example `chrome-extension://<id>`. Do not log it: the
  /// extension id is not a secret, but nothing needs it in a log. Log [scheme] instead.
  String get origin;

  /// The scheme of the permitted prefix that matched [origin], for example `chrome-extension`.
  String get scheme;

  /// Sends one text frame. Does nothing once the connection is closed.
  void send(String text);

  /// Closes the connection with a normal closure (1000). Completes when the socket has closed. Calling it again is
  /// harmless.
  Future<void> close();

  /// The text messages from the client, one per frame (or per fragmented message), in arrival order. The stream closes
  /// when the connection closes.
  Stream<String> get messages;

  /// Completes when the connection has closed, for any reason.
  Future<void> get done;
}

/// Called once per accepted connection, right after the upgrade.
typedef KprpcConnectionHandler = void Function(KprpcWebSocketConnection connection);

enum KprpcServerStartStatus {
  /// The server is listening.
  started,

  /// Another process (or another server in this process) has the port. The P1-D3 port-conflict case.
  addressInUse,

  /// This platform cannot run the server (the web, or a build without `dart:io`).
  unsupported,

  /// Any other failure. [KprpcServerStartResult.message] says what, without any user data.
  failed,
}

/// The outcome of [KprpcWebSocketServer.start].
final class KprpcServerStartResult {
  const KprpcServerStartResult._(this.status, this.message);

  /// The server is listening.
  static const KprpcServerStartResult started = KprpcServerStartResult._(KprpcServerStartStatus.started, '');

  /// The port is in use. [message] names the port.
  factory KprpcServerStartResult.addressInUse(int port) =>
      KprpcServerStartResult._(KprpcServerStartStatus.addressInUse, 'Port $port is in use by another program');

  /// This platform has no server.
  static const KprpcServerStartResult unsupported = KprpcServerStartResult._(
    KprpcServerStartStatus.unsupported,
    'The Kee connection server is not available on this platform',
  );

  /// Any other failure. [osErrorCode] is the operating system's error number when there is one.
  factory KprpcServerStartResult.failed({int? osErrorCode}) => KprpcServerStartResult._(
    KprpcServerStartStatus.failed,
    osErrorCode == null
        ? 'The Kee connection server could not start'
        : 'The Kee connection server could not start (system error $osErrorCode)',
  );

  final KprpcServerStartStatus status;

  /// A short message that is safe to show to a user or to log. It never contains request, origin or message data.
  final String message;

  bool get isStarted => status == KprpcServerStartStatus.started;
}

/// What the platform implementation must provide. [KprpcWebSocketServer] wraps it.
abstract interface class KprpcWebSocketServerBackend {
  Future<KprpcServerStartResult> start();

  /// Closes every open connection, then the listener. Completes when both are closed.
  Future<void> stop();

  bool get running;

  /// The bound port. Before the first start, the port that was asked for (0 means a free port is chosen at start).
  /// After a stop, the port the server last bound.
  int get port;
}

/// A KeePassRPC-compatible WebSocket server on the loopback interface.
///
/// The server does not interpret messages: the connection handler gets each accepted connection, and the secure
/// session (`KprpcSecureSession`) does the rest. Use `start()` once, and `stop()` when the app quits or the server is
/// no longer wanted.
final class KprpcWebSocketServer {
  KprpcWebSocketServer({
    required int port,
    required KprpcConnectionHandler onConnection,
    List<String> permittedOriginPrefixes = kprpcDefaultPermittedOrigins,
    int maxMessageBytes = kprpcWebSocketMaxMessageBytes,
    int maxConnections = kprpcWebSocketMaxConnections,
  }) : assert(port >= 0 && port <= 65535, 'port must be 0 to 65535'),
       assert(maxMessageBytes > 0),
       assert(maxConnections > 0),
       _backend = impl.createKprpcWebSocketServerBackend(
         port: port,
         onConnection: onConnection,
         permittedOriginPrefixes: List.unmodifiable(permittedOriginPrefixes),
         maxMessageBytes: maxMessageBytes,
         maxConnections: maxConnections,
       );

  final KprpcWebSocketServerBackend _backend;

  /// Starts listening. Returns a result instead of throwing, so the caller can show the port-conflict message.
  Future<KprpcServerStartResult> start() => _backend.start();

  /// Closes every connection and stops listening.
  Future<void> stop() => _backend.stop();

  bool get running => _backend.running;

  int get port => _backend.port;
}
