import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kprpc/kprpc_features.dart';
import 'package:keevault/kprpc/session/channel_crypto.dart';
import 'package:keevault/kprpc/session/paired_key_store.dart';
import 'package:logger/logger.dart';

import 'session_support.dart';

const _requestMarker = 'SECRET-PAYLOAD-MARKER-7431';
const _replyMarker = 'SECRET-REPLY-MARKER-9912';

void main() {
  test('nothing the logger prints during pairing, reconnection and JSON-RPC contains a secret', () async {
    final logs = <String>[];
    void capture(OutputEvent event) => logs.addAll(event.lines);
    Logger.addOutputListener(capture);
    addTearDown(() => Logger.removeOutputListener(capture));

    final c = srpCase('srp-1');
    final k1 = keyCase('kcr-1');
    final e1 = encCase('enc-1-short');
    final sv = e1['serverToClientDeterministic'] as Map<String, dynamic>;

    // Pairing. The code, K, S, M and M2 are secrets during the handshake.
    final store = InMemoryPairedKeyStore();
    final pairingHarness = SessionHarness(
      random: ScriptedRandom([
        c['password']['pw4'] as String,
        c['s']['randomBytes'] as String,
        c['b']['randomBytes'] as String,
      ]),
      store: store,
    );
    await pairingHarness.receive(c['wire']['identifyToServer'] as String);
    await pairingHarness.receive(c['wire']['proofToServer'] as String);
    expect(pairingHarness.session.authorised, isTrue);

    // A wrong proof and a wrong key response are logged as errors.
    final wrongKey = SessionHarness(random: ScriptedRandom([k1['sc']['randomBytes'] as String]), store: store);
    await wrongKey.receive(jsonEncode(tsStep1Message(c['I'] as String)));
    await wrongKey.receive(keyCase('kcr-3-wrong-key')['wire']['step2'] as String);

    // Reconnection with the stored key, then a JSON-RPC request carrying a marker, then a dropped message.
    final reconnect = SessionHarness(
      random: ScriptedRandom([k1['sc']['randomBytes'] as String, sv['serverIvHex'] as String]),
      store: store,
      handler: (_) => '{"id":7,"result":"$_replyMarker"}',
    );
    await reconnect.receive(jsonEncode(tsStep1Message(c['I'] as String)));
    await reconnect.receive(k1['wire']['step2'] as String);
    final requestContainer = KprpcChannelCrypto(
      keyHex: c['K']['hex'] as String,
      random: ScriptedRandom([e1['clientToServer']['ivHex'] as String]).draw,
    ).encrypt('{"id":7,"method":"$_requestMarker","params":[]}');
    await reconnect.receive(
      jsonEncode({'protocol': 'jsonrpc', 'jsonrpc': requestContainer.toJson(), 'version': kprpcProtocolVersion}),
    );
    await reconnect.receive(
      jsonEncode({
        'protocol': 'jsonrpc',
        'jsonrpc': {'message': requestContainer.message, 'iv': requestContainer.iv, 'hmac': 'AAAA'},
        'version': kprpcProtocolVersion,
      }),
    );
    expect(reconnect.jsonRpcRequests, ['{"id":7,"method":"$_requestMarker","params":[]}']);

    // Pairing cancelled, to check the close path logs as well.
    final cancelled = SessionHarness(
      random: ScriptedRandom([
        c['password']['pw4'] as String,
        c['s']['randomBytes'] as String,
        c['b']['randomBytes'] as String,
      ]),
    );
    await cancelled.receive(c['wire']['identifyToServer'] as String);
    cancelled.pairings.single.cancel();
    await cancelled.pairings.single.done;

    final output = logs.join('\n');
    expect(logs, isNotEmpty, reason: 'the capture must see the session log lines');
    expect(output, contains('kprpc: paired and authorised'));
    expect(output, contains('kprpc: authorised with stored key'));
    expect(output, contains('kprpc: sent error AUTH_FAILED'));
    expect(output, contains('kprpc: dropped a message that did not decrypt'));
    expect(output, contains('kprpc: pairing cancelled by the user'));

    final secrets = <String, String>{
      'pairing code': 'dehobhp',
      'password bytes': c['password']['pw4'] as String,
      'session key K': c['K']['hex'] as String,
      'S': c['S']['server'] as String,
      'S upper': (c['S']['server'] as String).toUpperCase(),
      'M': c['M']['server'] as String,
      'M upper': (c['M']['server'] as String).toUpperCase(),
      'M2': c['M2']['server'] as String,
      'M2 upper': (c['M2']['server'] as String).toUpperCase(),
      'sc': k1['sc']['decimal'] as String,
      'cc': k1['cc']['hex'] as String,
      'cr': k1['cr']['hex'] as String,
      'sr': k1['sr']['hex'] as String,
      'request payload': _requestMarker,
      'reply payload': _replyMarker,
      'encrypted message': requestContainer.message,
      'wrong-key cc': keyCase('kcr-3-wrong-key')['cc']['hex'] as String,
    };
    for (final entry in secrets.entries) {
      expect(output, isNot(contains(entry.value)), reason: 'log output must not contain the ${entry.key}');
    }
  });
}
