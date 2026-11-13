@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kprpc/session/paired_key_store.dart';
import 'package:keevault/kprpc/session/secure_session.dart';
import 'package:keevault/kprpc/transport/websocket_server.dart';

import '../session/session_support.dart';

const _extensionOrigin = 'chrome-extension://kee-test-extension';

/// The pairing and the reconnection of srp-1 and kcr-1, and the encrypted call enc-1, replayed over a real WebSocket.
/// The server side is a `KprpcSecureSession` per accepted connection, with the same scripted randomness that the session
/// tests use, so every reply can be compared with the vectors byte for byte.
void main() {
  test('pairing, reconnection with the stored key, and an encrypted JSON-RPC call over a real WebSocket', () async {
    final srp = srpCase('srp-1');
    final identifyToClient = wireJson(srp['wire']['identifyToClient'] as String);
    final proofToClient = wireJson(srp['wire']['proofToClient'] as String);
    final k1 = keyCase('kcr-1');
    final enc = encCase('enc-1-short');
    final encReply = enc['serverToClientDeterministic'] as Map<String, dynamic>;

    final store = InMemoryPairedKeyStore();
    final pairingRequests = <KprpcPairingRequest>[];
    final rpcRequests = <String>[];
    final sessionsEnded = <Future<void>>[];
    // The randomness of each connection, in the order the session draws it.
    final randoms = [
      ScriptedRandom([
        srp['password']['pw4'] as String,
        srp['s']['randomBytes'] as String,
        srp['b']['randomBytes'] as String,
      ]),
      ScriptedRandom([k1['sc']['randomBytes'] as String, encReply['serverIvHex'] as String]),
    ];
    var connectionCount = 0;

    final server = KprpcWebSocketServer(
      port: 0,
      onConnection: (connection) {
        final random = randoms[connectionCount++];
        final session = KprpcSecureSession(
          send: connection.send,
          close: (_) => unawaited(connection.close()),
          keyStore: store,
          onPairingRequested: (request) async {
            pairingRequests.add(request);
          },
          handleJsonRpc: (request, features) async {
            rpcRequests.add(request);
            return encReply['plaintext'] as String;
          },
          random: random.draw,
        );
        connection.messages.listen((text) => unawaited(session.receiveText(text)));
        sessionsEnded.add(connection.done.then((_) => session.transportClosed()));
      },
    );
    addTearDown(server.stop);
    expect((await server.start()).isStarted, isTrue);

    // Connection 1: pairing.
    final first = await WebSocket.connect(
      'ws://127.0.0.1:${server.port}',
      headers: {'Origin': _extensionOrigin},
    ).timeout(const Duration(seconds: 5));
    final firstInbox = StreamIterator<dynamic>(first);
    Future<Map<String, dynamic>> exchange(WebSocket socket, StreamIterator<dynamic> inbox, String text) async {
      socket.add(text);
      expect(await inbox.moveNext().timeout(const Duration(seconds: 5)), isTrue, reason: 'a reply');
      return jsonDecode(inbox.current as String) as Map<String, dynamic>;
    }

    expect(
      await exchange(first, firstInbox, srp['wire']['identifyToServer'] as String),
      identifyToClient,
      reason: 'identifyToClient',
    );
    expect(pairingRequests.single.pairingCode, 'dehobhp');
    expect(
      await exchange(first, firstInbox, srp['wire']['proofToServer'] as String),
      proofToClient,
      reason: 'proofToClient',
    );
    final stored = await store.read(srp['I'] as String);
    expect(stored, isNotNull, reason: 'the key is stored on the server');
    expect(stored!.keyHex, srp['K']['hex']);

    unawaited(first.close());
    await sessionsEnded.first.timeout(const Duration(seconds: 5));
    await firstInbox.cancel();

    // Connection 2: reconnection with the stored key (kcr-1), then an encrypted call (enc-1).
    final second = await WebSocket.connect(
      'ws://127.0.0.1:${server.port}',
      headers: {'Origin': _extensionOrigin},
    ).timeout(const Duration(seconds: 5));
    final secondInbox = StreamIterator<dynamic>(second);

    expect(
      await exchange(second, secondInbox, jsonEncode(tsStep1Message(srp['I'] as String))),
      wireJson(k1['wire']['step1'] as String),
      reason: 'key step 1',
    );
    expect(
      await exchange(second, secondInbox, k1['wire']['step2'] as String),
      wireJson(k1['wire']['step3'] as String),
      reason: 'key step 3',
    );
    expect(
      await exchange(second, secondInbox, (enc['clientToServer'] as Map<String, dynamic>)['wire'] as String),
      wireJson(encReply['wire'] as String),
      reason: 'the encrypted reply',
    );
    expect(rpcRequests, [enc['plaintext']]);

    // A third connection from a website is refused without a reply, and nothing reaches the session.
    await expectLater(
      WebSocket.connect('ws://127.0.0.1:${server.port}', headers: {'Origin': 'https://example.com'}),
      throwsA(anything),
    );
    expect(connectionCount, 2);

    unawaited(second.close());
    await secondInbox.cancel();
  });
}
