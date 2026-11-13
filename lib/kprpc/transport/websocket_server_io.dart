// Named constructor parameters cannot initialise private fields, so the prefer_initializing_formals hints would
// only suggest private named parameters, which callers cannot pass. The initialiser list is the intended form.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:keevault/config/platform.dart';
import 'package:keevault/kprpc/transport/websocket_server.dart';
import 'package:keevault/logging/logger.dart';

// Close codes (RFC 6455 section 7.4.1).
const int _closeNormal = 1000;
const int _closeGoingAway = 1001;
const int _closeUnsupportedData = 1003;
const int _closeMessageTooBig = 1009;

// Plain HTTP connections that stay idle this long are closed by the HTTP server.
const Duration _httpIdleTimeout = Duration(seconds: 30);

/// The errno for "address already in use" (EADDRINUSE on Linux 98 and macOS 48, WSAEADDRINUSE 10048 on Windows). Not
/// yet verified on Windows or macOS.
int get _addressInUseErrno {
  if (KeeVaultPlatform.isWindows) return 10048;
  if (KeeVaultPlatform.isMacOS) return 48;
  return 98;
}

KprpcWebSocketServerBackend createKprpcWebSocketServerBackend({
  required int port,
  required KprpcConnectionHandler onConnection,
  required List<String> permittedOriginPrefixes,
  required int maxMessageBytes,
  required int maxConnections,
}) => _IoWebSocketServer(
  port: port,
  onConnection: onConnection,
  permittedOriginPrefixes: permittedOriginPrefixes,
  maxMessageBytes: maxMessageBytes,
  maxConnections: maxConnections,
);

/// The value of header [name] if it appears exactly once, otherwise null. HttpHeaders.value would throw for repeated
/// headers, which is a refusal, not a crash.
String? _singleHeader(HttpRequest request, String name) {
  final values = request.headers[name];
  if (values == null || values.length != 1) return null;
  return values.single;
}

final class _IoWebSocketServer implements KprpcWebSocketServerBackend {
  _IoWebSocketServer({
    required int port,
    required KprpcConnectionHandler onConnection,
    required List<String> permittedOriginPrefixes,
    required int maxMessageBytes,
    required int maxConnections,
  }) : _port = port,
       _onConnection = onConnection,
       _permittedPrefixes = permittedOriginPrefixes.where((p) => p.contains(':')).toList(growable: false),
       _maxMessageBytes = maxMessageBytes,
       _maxConnections = maxConnections;

  // The port to bind: the one asked for, then the one last bound, so a restart keeps its port.
  int _port;
  final KprpcConnectionHandler _onConnection;
  final List<String> _permittedPrefixes;
  final int _maxMessageBytes;
  final int _maxConnections;

  HttpServer? _server;
  StreamSubscription<HttpRequest>? _requests;

  // Open connections plus upgrades in progress. It is changed without an await in between the check and the increment,
  // so the limit holds while an upgrade awaits dart:io's handshake.
  int _slotsInUse = 0;
  final Set<_IoConnection> _open = {};

  @override
  bool get running => _server != null;

  @override
  int get port => _server?.port ?? _port;

  @override
  Future<KprpcServerStartResult> start() async {
    if (_server != null) return KprpcServerStartResult.started;
    final HttpServer server;
    try {
      // Loopback only. shared is false (the default, written here on purpose) so a second process cannot bind the same
      // port with SO_REUSEPORT.
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, _port, shared: false);
    } on SocketException catch (e) {
      final code = e.osError?.errorCode;
      if (_isAddressInUse(e)) {
        l.w('kprpc: WebSocket port $_port is in use by another program');
        return KprpcServerStartResult.addressInUse(_port);
      }
      l.w('kprpc: WebSocket server could not bind (system error $code)');
      return KprpcServerStartResult.failed(osErrorCode: code);
    } on Object catch (e) {
      l.w('kprpc: WebSocket server could not start (${e.runtimeType})');
      return KprpcServerStartResult.failed();
    }
    server.idleTimeout = _httpIdleTimeout;
    _port = server.port;
    _server = server;
    _requests = server.listen(
      _onRequest,
      onError: (Object e) => l.w('kprpc: WebSocket server HTTP error (${e.runtimeType})'),
    );
    l.i('kprpc: WebSocket server listening on 127.0.0.1:${server.port}');
    return KprpcServerStartResult.started;
  }

  @override
  Future<void> stop() async {
    final server = _server;
    if (server == null) return;
    // Clearing _server first makes an upgrade that is still in progress close its socket.
    _server = null;
    await _requests?.cancel();
    _requests = null;
    await Future.wait(List.of(_open).map((c) => c.close()));
    await server.close(force: true);
    l.i('kprpc: WebSocket server stopped');
  }

  void _onRequest(HttpRequest request) {
    if (request.uri.path != '/' || !WebSocketTransformer.isUpgradeRequest(request)) {
      // Every plain request gets 404 with an empty body. The availability probe, /pingAvailabilityTest, is one of
      // these: the extension opens the WebSocket only after it sees 404 (WebsocketSession.ts:276-290).
      _respondNotFound(request);
      return;
    }
    unawaited(_upgrade(request));
  }

  void _respondNotFound(HttpRequest request) {
    final response = request.response
      ..statusCode = HttpStatus.notFound
      ..contentLength = 0;
    unawaited(response.close().then<void>((_) {}, onError: (Object _) {}));
  }

  /// Closes the socket without any reply. Used for every refusal before the upgrade.
  void _dropSilently(HttpRequest request) {
    unawaited(
      request.response
          .detachSocket(writeHeaders: false)
          .then<void>((socket) => socket.destroy(), onError: (Object _) {}),
    );
  }

  /// The scheme of the first permitted prefix that [origin] starts with, or null when none does.
  String? _permittedScheme(String origin) {
    for (final prefix in _permittedPrefixes) {
      if (origin.startsWith(prefix)) return prefix.substring(0, prefix.indexOf(':'));
    }
    return null;
  }

  Future<void> _upgrade(HttpRequest request) async {
    final origin = _singleHeader(request, 'origin');
    final scheme = origin == null ? null : _permittedScheme(origin);
    if (origin == null || scheme == null) {
      // The origin is not logged: a local process chooses it.
      l.w('kprpc: WebSocket connection refused (origin ${origin == null ? 'missing' : 'not permitted'})');
      _dropSilently(request);
      return;
    }
    if (_slotsInUse >= _maxConnections) {
      l.w('kprpc: WebSocket connection refused (limit of $_maxConnections connections reached)');
      _dropSilently(request);
      return;
    }

    _slotsInUse++;
    final WebSocket socket;
    try {
      // Compression is off: there is no permessage-deflate, so no decompression bomb and no CRIME-style leak.
      socket = await WebSocketTransformer.upgrade(request, compression: CompressionOptions.compressionOff);
    } on Object catch (e) {
      _slotsInUse--;
      l.w('kprpc: WebSocket upgrade failed (${e.runtimeType})');
      return;
    }
    if (_server == null) {
      _slotsInUse--;
      unawaited(socket.close(_closeGoingAway));
      return;
    }

    late final _IoConnection connection;
    connection = _IoConnection(
      socket: socket,
      origin: origin,
      scheme: scheme,
      maxMessageBytes: _maxMessageBytes,
      onClosed: () {
        _slotsInUse--;
        _open.remove(connection);
      },
    );
    _open.add(connection);
    l.i('kprpc: WebSocket connection opened ($scheme)');
    try {
      _onConnection(connection);
    } on Object catch (e) {
      l.e('kprpc: connection handler failed (${e.runtimeType})');
      unawaited(connection.close());
    }
  }

  /// A port held by another process gives the errno. A port held by another socket in this same process gives errno -1
  /// and the runtime's "shared flag" message instead (seen on Linux). Both mean the port is taken.
  static bool _isAddressInUse(SocketException e) {
    final osError = e.osError;
    if (osError == null) return false;
    if (osError.errorCode == _addressInUseErrno) return true;
    return osError.errorCode == -1 && osError.message.contains('shared flag');
  }
}

/// One upgraded connection, over dart:io's [WebSocket].
///
/// The size limit is applied after dart:io has read and buffered a complete message. dart:io gives no way to stop it
/// earlier, so a single message can use memory up to its own size before it is refused. That is acceptable here
/// because the client is a local process running as the same user, which can already do far more harm (plan section
/// 10). The limit stops such a message from reaching the session and its JSON parser. Binary messages are refused as
/// well. Pings are not sent by the server: neither Fleck2 nor KeePassRPC sends them, so `pingInterval` stays off.
final class _IoConnection implements KprpcWebSocketConnection {
  _IoConnection({
    required WebSocket socket,
    required this.origin,
    required this.scheme,
    required int maxMessageBytes,
    required void Function() onClosed,
  }) : _socket = socket,
       _maxMessageBytes = maxMessageBytes,
       _onClosed = onClosed {
    _socket.listen(_onMessage, onError: _onError, onDone: _finish, cancelOnError: true);
  }

  final WebSocket _socket;
  @override
  final String origin;
  @override
  final String scheme;
  final int _maxMessageBytes;
  final void Function() _onClosed;
  final StreamController<String> _messages = StreamController<String>();
  final Completer<void> _done = Completer<void>();

  // Set once the connection has been asked to close. Nothing more is delivered or sent after that.
  bool _closing = false;

  @override
  Stream<String> get messages => _messages.stream;

  @override
  Future<void> get done => _done.future;

  @override
  void send(String text) {
    if (_closing) return;
    try {
      _socket.add(text);
    } on Object catch (e) {
      l.w('kprpc: WebSocket write failed (${e.runtimeType})');
    }
  }

  @override
  Future<void> close() {
    if (!_closing) {
      _closing = true;
      unawaited(_socket.close(_closeNormal));
    }
    return _done.future;
  }

  void _onMessage(dynamic message) {
    if (_closing) return;
    if (message is! String) {
      _refuse(_closeUnsupportedData, 'binary message');
      return;
    }
    // The message is already in memory (see the class comment), so the size is checked on what was delivered.
    if (utf8.encode(message).length > _maxMessageBytes) {
      _refuse(_closeMessageTooBig, 'message larger than $_maxMessageBytes bytes');
      return;
    }
    if (!_messages.isClosed) _messages.add(message);
  }

  void _refuse(int code, String reason) {
    l.w('kprpc: WebSocket connection closed for a refused message ($reason, code $code)');
    _closing = true;
    unawaited(_socket.close(code));
  }

  void _onError(Object error) {
    // dart:io reports protocol violations (bad frames, invalid UTF-8) here and closes the socket itself.
    l.w('kprpc: WebSocket connection error (${error.runtimeType})');
    _finish();
  }

  /// Runs once, when the socket has closed for any reason.
  void _finish() {
    if (_done.isCompleted) return;
    _closing = true;
    if (!_messages.isClosed) unawaited(_messages.close());
    _done.complete();
    _onClosed();
    l.i('kprpc: WebSocket connection closed ($scheme)');
  }
}
