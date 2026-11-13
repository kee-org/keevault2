// Used where dart:io is not available (the web). There is no loopback server in a browser.
import 'websocket_server.dart';

KprpcWebSocketServerBackend createKprpcWebSocketServerBackend({
  required int port,
  required KprpcConnectionHandler onConnection,
  required List<String> permittedOriginPrefixes,
  required int maxMessageBytes,
  required int maxConnections,
}) => const _UnsupportedWebSocketServer();

final class _UnsupportedWebSocketServer implements KprpcWebSocketServerBackend {
  const _UnsupportedWebSocketServer();

  @override
  Future<KprpcServerStartResult> start() async => KprpcServerStartResult.unsupported;

  @override
  Future<void> stop() async {}

  @override
  bool get running => false;

  @override
  int get port => 0;
}
