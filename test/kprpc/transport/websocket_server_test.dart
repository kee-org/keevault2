@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kprpc/transport/websocket_server.dart';

const _origin = 'chrome-extension://kee-test-extension';

/// Starts a server on a free port that records every accepted connection.
Future<KprpcWebSocketServer> _start(
  List<KprpcWebSocketConnection> accepted, {
  int? maxMessageBytes,
  int? maxConnections,
  void Function(KprpcWebSocketConnection connection)? onConnection,
}) async {
  final server = KprpcWebSocketServer(
    port: 0,
    maxMessageBytes: maxMessageBytes ?? kprpcWebSocketMaxMessageBytes,
    maxConnections: maxConnections ?? kprpcWebSocketMaxConnections,
    onConnection: (connection) {
      accepted.add(connection);
      onConnection?.call(connection);
    },
  );
  final result = await server.start();
  expect(result.status, KprpcServerStartStatus.started, reason: result.message);
  addTearDown(server.stop);
  return server;
}

/// Echoes every text message back with a prefix, so a round trip can be checked.
void _echo(KprpcWebSocketConnection connection) {
  connection.messages.listen((message) => connection.send('echo:$message'));
}

Future<void> _until(bool Function() condition, {required String what}) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) fail('timed out waiting for $what');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

/// A dart:io WebSocket client. It is listened to from the start, because dart:io only processes incoming frames (and so
/// a close from the server) while there is a subscription.
final class _Client {
  _Client(this._ws) {
    _ws.listen(messages.add, onError: (Object _) => _markClosed(), onDone: _markClosed);
  }

  final WebSocket _ws;
  final List<dynamic> messages = [];
  final Completer<void> _closedCompleter = Completer<void>();

  void _markClosed() {
    if (!_closedCompleter.isCompleted) _closedCompleter.complete();
  }

  void add(Object data) => _ws.add(data);

  Future<void> close() => _ws.close();

  /// Completes when the stream ends, which is when the connection closes. dart:io's `done` does not complete after a
  /// close started by the other side (the same is true of dart:io's own server), so it is not used.
  Future<void> get closed => _closedCompleter.future;

  int? get closeCode => _ws.closeCode;
}

Future<_Client> _connect(int port, {String? origin}) async => _Client(
  await WebSocket.connect(
    'ws://127.0.0.1:$port',
    headers: origin == null ? null : {'Origin': origin},
  ).timeout(const Duration(seconds: 5)),
);

/// A client that speaks raw HTTP, for checking that a refused upgrade gets no bytes at all back.
final class _RawClient {
  _RawClient._(this.socket) {
    socket.listen(_bytes.addAll, onDone: () => _closed = true, onError: (Object _) => _closed = true);
  }

  final Socket socket;
  final List<int> _bytes = [];
  bool _closed = false;

  static Future<_RawClient> connect(int port, {String? origin, bool duplicateOrigin = false}) async {
    final socket = await Socket.connect(InternetAddress.loopbackIPv4, port);
    final originLines = origin == null ? '' : 'Origin: $origin\r\n${duplicateOrigin ? 'Origin: $origin\r\n' : ''}';
    socket.add(
      utf8.encode(
        'GET / HTTP/1.1\r\n'
        'Host: 127.0.0.1:$port\r\n'
        'Upgrade: websocket\r\n'
        'Connection: Upgrade\r\n'
        'Sec-WebSocket-Version: 13\r\n'
        'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n'
        '$originLines'
        '\r\n',
      ),
    );
    return _RawClient._(socket);
  }

  /// Every byte the server sent before it closed.
  List<int> get allBytes => List.unmodifiable(_bytes);

  Future<void> waitForClose() => _until(() => _closed, what: 'the server to close the socket');
}

void main() {
  group('HTTP', () {
    test('GET /pingAvailabilityTest gets 404 with an empty body', () async {
      final server = await _start([]);
      final client = HttpClient()..findProxy = (_) => 'DIRECT';
      addTearDown(() => client.close(force: true));
      final request = await client.getUrl(Uri.parse('http://127.0.0.1:${server.port}/pingAvailabilityTest'));
      final response = await request.close();
      final body = await response.fold<List<int>>([], (all, chunk) => all..addAll(chunk));
      expect(response.statusCode, HttpStatus.notFound);
      expect(body, isEmpty);
    });

    test('any other plain request, GET or POST and any path, is 404', () async {
      final server = await _start([]);
      final client = HttpClient()..findProxy = (_) => 'DIRECT';
      addTearDown(() => client.close(force: true));
      for (final (method, path) in [
        ('GET', '/'),
        ('GET', '/other'),
        ('POST', '/'),
        ('GET', '/pingAvailabilityTest/x'),
      ]) {
        final request = await client.openUrl(method, Uri.parse('http://127.0.0.1:${server.port}$path'));
        final response = await request.close();
        await response.drain<void>();
        expect(response.statusCode, HttpStatus.notFound, reason: '$method $path');
      }
    });
  });

  group('origin check', () {
    test('a permitted origin upgrades, and text round-trips', () async {
      final accepted = <KprpcWebSocketConnection>[];
      final server = await _start(accepted, onConnection: _echo);
      final ws = await _connect(server.port, origin: _origin);
      addTearDown(() => ws.close());

      ws.add('hello');
      await _until(() => ws.messages.isNotEmpty, what: 'the echo');
      expect(ws.messages.single, 'echo:hello');
      expect(accepted.single.origin, _origin);
      expect(accepted.single.scheme, 'chrome-extension');
    });

    test('every default prefix is accepted', () async {
      final accepted = <KprpcWebSocketConnection>[];
      final server = await _start(accepted);
      for (final prefix in kprpcDefaultPermittedOrigins) {
        final ws = await _connect(server.port, origin: '${prefix}abc');
        addTearDown(() => ws.close());
      }
      expect(accepted, hasLength(kprpcDefaultPermittedOrigins.length));
      expect(kprpcDefaultPermittedOrigins, [
        'resource://gre-resources',
        'ms-browser-extension://',
        'safari-web-extension://',
        'moz-extension://',
        'chrome-extension://',
      ]);
    });

    test('a disallowed origin gets no reply at all and the handler is not called', () async {
      final accepted = <KprpcWebSocketConnection>[];
      final server = await _start(accepted);
      final client = await _RawClient.connect(server.port, origin: 'https://evil.example');
      await client.waitForClose();
      expect(client.allBytes, isEmpty, reason: 'no 101 and no error body');
      expect(accepted, isEmpty);
    });

    test('a disallowed origin fails the WebSocket client too', () async {
      final accepted = <KprpcWebSocketConnection>[];
      final server = await _start(accepted);
      await expectLater(_connect(server.port, origin: 'https://evil.example'), throwsA(anything));
      expect(accepted, isEmpty);
    });

    test('a missing origin is refused without a reply', () async {
      final accepted = <KprpcWebSocketConnection>[];
      final server = await _start(accepted);
      final client = await _RawClient.connect(server.port);
      await client.waitForClose();
      expect(client.allBytes, isEmpty);
      expect(accepted, isEmpty);
    });

    test('a repeated Origin header is refused', () async {
      final accepted = <KprpcWebSocketConnection>[];
      final server = await _start(accepted);
      final client = await _RawClient.connect(server.port, origin: _origin, duplicateOrigin: true);
      await client.waitForClose();
      expect(client.allBytes, isEmpty);
      expect(accepted, isEmpty);
    });

    test('the match is a case-sensitive prefix, as KeePassRPC uses', () async {
      final accepted = <KprpcWebSocketConnection>[];
      final server = await _start(accepted);
      final client = await _RawClient.connect(server.port, origin: 'Chrome-Extension://abc');
      await client.waitForClose();
      expect(client.allBytes, isEmpty);
      expect(accepted, isEmpty);
    });

    test('a path other than / is not upgraded', () async {
      final accepted = <KprpcWebSocketConnection>[];
      final server = await _start(accepted);
      await expectLater(
        WebSocket.connect('ws://127.0.0.1:${server.port}/other', headers: {'Origin': _origin}),
        throwsA(anything),
      );
      expect(accepted, isEmpty);
    });
  });

  group('messages', () {
    test('a binary message closes the connection with 1003 and is not delivered', () async {
      final accepted = <KprpcWebSocketConnection>[];
      final delivered = <String>[];
      final server = await _start(accepted, onConnection: (c) => c.messages.listen(delivered.add));
      final ws = await _connect(server.port, origin: _origin);
      ws.add(Uint8List.fromList([1, 2, 3]));
      await ws.closed.timeout(const Duration(seconds: 5));
      expect(ws.closeCode, 1003);
      await accepted.single.done.timeout(const Duration(seconds: 5));
      expect(delivered, isEmpty);
    });

    test('a text message over the limit closes the connection with 1009 and is not delivered', () async {
      final accepted = <KprpcWebSocketConnection>[];
      final delivered = <String>[];
      final server = await _start(
        accepted,
        maxMessageBytes: 1024,
        onConnection: (c) => c.messages.listen(delivered.add),
      );
      final ws = await _connect(server.port, origin: _origin);
      ws.add('x' * 2000);
      await ws.closed.timeout(const Duration(seconds: 5));
      expect(ws.closeCode, 1009);
      await accepted.single.done.timeout(const Duration(seconds: 5));
      expect(delivered, isEmpty);
    });

    test('a message at the limit is delivered', () async {
      final accepted = <KprpcWebSocketConnection>[];
      final server = await _start(accepted, maxMessageBytes: 1024, onConnection: _echo);
      final ws = await _connect(server.port, origin: _origin);
      addTearDown(() => ws.close());
      final text = 'y' * (1024 - 'echo:'.length);
      ws.add(text);
      await _until(() => ws.messages.isNotEmpty, what: 'the echo');
      expect(ws.messages.single, 'echo:$text');
    });
  });

  group('limits and lifecycle', () {
    test('a connection beyond the limit is refused, and a slot frees when a connection closes', () async {
      final accepted = <KprpcWebSocketConnection>[];
      final server = await _start(accepted, maxConnections: 2);
      final first = await _connect(server.port, origin: _origin);
      final second = await _connect(server.port, origin: _origin);
      await expectLater(_connect(server.port, origin: _origin), throwsA(anything));
      expect(accepted, hasLength(2));

      await first.close();
      await accepted[0].done.timeout(const Duration(seconds: 5));
      final third = await _connect(server.port, origin: _origin);
      addTearDown(() => third.close());
      addTearDown(() => second.close());
      expect(accepted, hasLength(3));
    });

    test('a port that is already in use gives addressInUse, and the server is not running', () async {
      final blocker = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => blocker.close());
      final server = KprpcWebSocketServer(port: blocker.port, onConnection: (_) {});
      final result = await server.start();
      expect(result.status, KprpcServerStartStatus.addressInUse);
      expect(result.message, contains('${blocker.port}'));
      expect(server.running, isFalse);
    });

    test('the server listens on 127.0.0.1 only: no wildcard bind and no IPv6 loopback on its port', () async {
      final accepted = <KprpcWebSocketConnection>[];
      final server = await _start(accepted);
      final port = server.port;
      expect(port, greaterThan(0));

      // A wildcard listener on the same port must fail, which it would not if the server were bound to every address.
      // Only on Linux: BSD sockets (macOS) and Windows allow a wildcard bind beside a specific one (the more specific
      // address still gets its connections), so there the connection checks below are the proof.
      if (Platform.isLinux) {
        await expectLater(ServerSocket.bind(InternetAddress.anyIPv4, port), throwsA(isA<SocketException>()));
      }
      await expectLater(Socket.connect(InternetAddress.loopbackIPv6, port), throwsA(isA<SocketException>()));
      for (final interface in await NetworkInterface.list()) {
        for (final address in interface.addresses) {
          if (address.type != InternetAddressType.IPv4 || address.isLoopback) continue;
          await expectLater(
            Socket.connect(address, port, timeout: const Duration(seconds: 2)),
            throwsA(isA<SocketException>()),
            reason: 'connecting to ${address.address}:$port',
          );
        }
      }
    });

    test('stop closes the open connections and the listener', () async {
      final accepted = <KprpcWebSocketConnection>[];
      final server = await _start(accepted);
      final ws = await _connect(server.port, origin: _origin);
      expect(server.running, isTrue);

      await server.stop();
      await ws.closed.timeout(const Duration(seconds: 5));
      await accepted.single.done.timeout(const Duration(seconds: 5));
      expect(server.running, isFalse);
      await expectLater(_connect(server.port, origin: _origin), throwsA(anything));
    });

    test('a server can be started again after stop, on the same port', () async {
      final accepted = <KprpcWebSocketConnection>[];
      final server = await _start(accepted);
      final port = server.port;
      await server.stop();
      expect(server.port, port, reason: 'the last bound port is kept after a stop');
      final restarted = await server.start();
      expect(restarted.isStarted, isTrue);
      expect(server.port, port, reason: 'a restart keeps the port it had');
      await server.stop();
    });
  });
}
