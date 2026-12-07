import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kprpc/kprpc_features.dart';
import 'package:keevault/kprpc/passkeys/passkey_feature.dart';
import 'package:keevault/kprpc/session/channel_crypto.dart';
import 'package:keevault/kprpc/session/paired_key_store.dart';
import 'package:keevault/kprpc/session/pairing_throttle.dart';
import 'package:keevault/kprpc/session/secure_session.dart';

import 'session_support.dart';

const _srp1Id = '7f0c2a3e-1d4b-4c8e-9a61-2b5f0e7d9c01';
const _srp1Key = 'ad1020cf087afce0be9fc0e8d638deed54529f0b1dab1ec7581ef9f987ed30c2';

PairedKey _srp1StoredKey({DateTime? expiry, int securityLevel = 2}) => PairedKey(
  username: _srp1Id,
  keyHex: _srp1Key,
  expiry: expiry ?? DateTime.utc(2100),
  clientName: 'Kee',
  clientDescription:
      'A browser addon that securely enables automatic login to most websites. Previously known as KeeFox.',
  securityLevel: securityLevel,
);

/// A store whose reads return a key that belongs to another username, to test the mismatch path.
final class _MismatchedStore implements PairedKeyStore {
  @override
  Future<PairedKey?> read(String username) async => PairedKey(
    username: 'someone-else',
    keyHex: _srp1Key,
    expiry: DateTime.utc(2100),
    clientName: 'Kee',
    clientDescription: '',
    securityLevel: 2,
  );

  @override
  Future<void> write(PairedKey key) async {}

  @override
  Future<void> delete(String username) async {}

  @override
  Future<List<PairedKey>> list() async => const [];
}

/// A store holding [key], written and awaited.
Future<InMemoryPairedKeyStore> _storeWith(PairedKey key) async {
  final store = InMemoryPairedKeyStore();
  await store.write(key);
  return store;
}

/// The session asked the transport to close exactly when the real C# connection closed its socket after the reply of
/// the error vector [id] (`socketClosed`, recorded by the harness from the fake websocket's `Close`).
void _expectCloseLikeVector(SessionHarness h, String id) {
  final closed = errorCase(id)['socketClosed'];
  expect(closed, isA<bool>(), reason: 'the vector $id was executed against the C#, so it records the socket');
  expect(h.closes.isNotEmpty, closed, reason: 'the session closes the connection as the C# closes its socket ($id)');
}

/// A vector message with its `version` set to KeePassRPC's, so a test can send it on a connection that has not sent
/// the features that version 131072 needs. The version check is tested separately.
String _atServerVersion(String wire) {
  final message = wireJson(wire);
  message['version'] = kprpcProtocolVersion;
  return jsonEncode(message);
}

/// Runs the SRP pairing of srp-1 from the vectors and returns the harness, after the proof has been accepted.
Future<SessionHarness> _pairSrp1({PairedKeyStore? store, int securityLevel = 2, DateTime Function()? now}) async {
  final c = srpCase('srp-1');
  final h = SessionHarness(
    random: ScriptedRandom([
      c['password']['pw4'] as String,
      c['s']['randomBytes'] as String,
      c['b']['randomBytes'] as String,
    ]),
    store: store,
    securityLevel: securityLevel,
    now: now,
  );
  await h.receive(c['wire']['identifyToServer'] as String);
  await h.receive(c['wire']['proofToServer'] as String);
  return h;
}

/// A store whose `write` completes only after [delay], to test what happens while a key is being stored.
final class _SlowWriteStore implements PairedKeyStore {
  _SlowWriteStore(this.delay);

  final Duration delay;
  final InMemoryPairedKeyStore _inner = InMemoryPairedKeyStore();

  @override
  Future<PairedKey?> read(String username) => _inner.read(username);

  @override
  Future<void> write(PairedKey key) async {
    await Future<void>.delayed(delay);
    await _inner.write(key);
  }

  @override
  Future<void> delete(String username) => _inner.delete(username);

  @override
  Future<List<PairedKey>> list() => _inner.list();
}

/// The srp-1 identifyToServer vector with its name and description replaced. A key set to null is removed, so the
/// message has no such field. The SRP values are unchanged, so the vector's proof still verifies.
String _srp1IdentifyWith({
  Object? name = 'Kee',
  Object? description = 'x',
  bool omitName = false,
  bool omitDescription = false,
}) {
  final message = wireJson(srpCase('srp-1')['wire']['identifyToServer'] as String);
  if (omitName) {
    message.remove('clientDisplayName');
  } else {
    message['clientDisplayName'] = name;
  }
  if (omitDescription) {
    message.remove('clientDisplayDescription');
  } else {
    message['clientDisplayDescription'] = description;
  }
  return jsonEncode(message);
}

SessionHarness _srp1Harness({
  PairedKeyStore? store,
  Duration pairingTimeout = const Duration(minutes: 10),
  DateTime Function()? now,
}) {
  final c = srpCase('srp-1');
  return SessionHarness(
    random: ScriptedRandom([
      c['password']['pw4'] as String,
      c['s']['randomBytes'] as String,
      c['b']['randomBytes'] as String,
    ]),
    store: store,
    pairingTimeout: pairingTimeout,
    now: now,
  );
}

/// Connects again with the stored key of srp-1 (the TypeScript extension's step 1, then the vector's step 2). [draws]
/// are the draws after the challenge's `sc`, for example the IV of the reply.
Future<SessionHarness> _reconnectSrp1({
  required PairedKeyStore store,
  List<String> draws = const [],
  String? Function(String)? handler,
  DateTime Function()? now,
}) async {
  final k1 = keyCase('kcr-1');
  final h = SessionHarness(
    random: ScriptedRandom([k1['sc']['randomBytes'] as String, ...draws]),
    store: store,
    handler: handler,
    now: now,
  );
  await h.receive(jsonEncode(tsStep1Message(_srp1Id)));
  await h.receive((k1['wire']['step2'] as String));
  return h;
}

void main() {
  group('pairing: identifyToServer, identifyToClient, proofToServer, proofToClient', () {
    test('identifyToClient equals the vector, and the code and client name reach the UI', () async {
      final c = srpCase('srp-1');
      final random = ScriptedRandom([
        c['password']['pw4'] as String,
        c['s']['randomBytes'] as String,
        c['b']['randomBytes'] as String,
      ]);
      final h = SessionHarness(random: random);
      await h.receive(c['wire']['identifyToServer'] as String);

      expect(h.sentJson, [serverWireJson(c['wire']['identifyToClient'] as String)]);
      expect(random.unused, 0, reason: 'the code, the salt and b are drawn in that order');
      final pairing = h.pairings.single;
      expect(pairing.pairingCode, 'dehobhp');
      expect(pairing.clientDisplayName, 'Kee');
      expect(pairing.requestedSecurityLevel, 2);
      expect(pairing.isFinished, isFalse);
      expect(h.session.authorised, isFalse);
    });

    test(
      'proofToServer equals the vector, the key is stored, the dialog closes and the session is authorised',
      () async {
        final c = srpCase('srp-1');
        final store = InMemoryPairedKeyStore();
        final now = DateTime.utc(2030, 1, 1);
        final h = SessionHarness(
          random: ScriptedRandom([
            c['password']['pw4'] as String,
            c['s']['randomBytes'] as String,
            c['b']['randomBytes'] as String,
          ]),
          store: store,
          now: () => now,
        );
        await h.receive(c['wire']['identifyToServer'] as String);
        final pairing = h.pairings.single;
        await h.receive(c['wire']['proofToServer'] as String);

        expect(h.sentJson.last, serverWireJson(c['wire']['proofToClient'] as String));
        expect(h.session.authorised, isTrue);
        expect(h.closes, isEmpty);
        await pairing.done;
        expect(pairing.isFinished, isTrue);

        final stored = await store.read(c['I'] as String);
        expect(stored, isNotNull);
        expect(stored!.keyHex, c['K']['hex']);
        expect(stored.clientName, 'Kee');
        expect(stored.securityLevel, 2);
        expect(stored.expiry, DateTime.utc(2031, 1, 1), reason: 'KeePassRPC default: 31536000 seconds');
        expect(h.session.clientFeatures, contains(kprpcFeatureDtoV2));
      },
    );

    test('a wrong SRP proof (srp-5) gets the vector error, finishes the pairing as cancelled and closes', () async {
      final c = srpCase('srp-5-wrong-password');
      final h = SessionHarness(
        random: ScriptedRandom([
          c['password']['pw4'] as String,
          c['s']['randomBytes'] as String,
          c['b']['randomBytes'] as String,
        ]),
      );
      await h.receive(c['wire']['identifyToServer'] as String);
      final pairing = h.pairings.single;
      final proof = jsonEncode({
        'protocol': 'setup',
        'srp': {'stage': 'proofToServer', 'M': c['M']['client'], 'securityLevel': 2},
        'version': 131072,
      });
      await h.receive(proof);

      expect(h.sentJson.last, serverWireJson(errorCase('auth-failed-srp-proof')['wire'] as String));

      _expectCloseLikeVector(h, 'auth-failed-srp-proof');
      expect(h.sentJson.last, serverWireJson((vectors['srpRejected'] as List)[0]['rejectedByCsharp'] as String));
      expect((vectors['srpRejected'] as List)[0]['socketClosedByCsharp'], isTrue);
      await pairing.done;
      expect(pairing.isFinished, isTrue);
      expect(pairing.cancelRequested, isTrue, reason: 'the dialog sees a cancel');
      expect(h.session.authorised, isFalse);
      expect(h.closes, [KprpcCloseReason.pairingFailed]);
      expect(h.events, ['send', 'send', 'close'], reason: 'the reply goes out before the close');
    });

    test('a correct proof sent after a wrong one gets no reply and does not authorise', () async {
      final c = srpCase('srp-1');
      final h = SessionHarness(
        random: ScriptedRandom([
          c['password']['pw4'] as String,
          c['s']['randomBytes'] as String,
          c['b']['randomBytes'] as String,
        ]),
      );
      await h.receive(c['wire']['identifyToServer'] as String);
      await h.receive(
        jsonEncode({
          'protocol': 'setup',
          'srp': {'stage': 'proofToServer', 'M': '0' * 64, 'securityLevel': 2},
          'version': 131072,
        }),
      );
      expect(h.sentJson.last['error'], {
        'code': 'AUTH_FAILED',
        'messageParams': ['Keys do not match'],
      });
      final sentBefore = h.sent.length;

      await h.receive(c['wire']['proofToServer'] as String);
      expect(h.sent, hasLength(sentBefore));
      expect(h.session.authorised, isFalse);
      expect(h.closes, [KprpcCloseReason.pairingFailed]);
      expect(await h.keyStore.list(), isEmpty);
    });

    test('a proof with no M gets AUTH_MISSING_PARAM, and the handshake stays live for a correct proof', () async {
      final c = srpCase('srp-1');
      final h = SessionHarness(
        random: ScriptedRandom([
          c['password']['pw4'] as String,
          c['s']['randomBytes'] as String,
          c['b']['randomBytes'] as String,
        ]),
      );
      await h.receive(c['wire']['identifyToServer'] as String);
      final pairing = h.pairings.single;
      await h.receive('{"protocol":"setup","srp":{"stage":"proofToServer","securityLevel":2},"version":131072}');
      expect(h.sentJson.last['error'], {
        'code': 'AUTH_MISSING_PARAM',
        'messageParams': ['M'],
      });
      expect(pairing.isFinished, isFalse);
      expect(h.closes, isEmpty);

      await h.receive(c['wire']['proofToServer'] as String);
      expect(h.sentJson.last, serverWireJson(c['wire']['proofToClient'] as String));
      expect(h.session.authorised, isTrue);
      expect(h.closes, isEmpty);
    });

    test('a proof with no pairing in progress gets AUTH_FAILED and closes', () async {
      final h = SessionHarness(random: ScriptedRandom([]));
      await h.receive(_atServerVersion(srpCase('srp-1')['wire']['proofToServer'] as String));
      expect(h.sentJson.single, serverWireJson(errorCase('auth-failed-proof-without-handshake')['wire'] as String));
      _expectCloseLikeVector(h, 'auth-failed-proof-without-handshake');
      expect(h.sentJson.single['error'], {
        'code': 'AUTH_FAILED',
        'messageParams': ['Keys do not match'],
      });
      expect(h.sentJson.single['srp'], {'stage': 'proofToClient', 'securityLevel': 0});
      expect(h.session.authorised, isFalse);
      expect(h.closes, [KprpcCloseReason.pairingFailed]);
      expect(h.events, ['send', 'close']);
    });

    test('a proof with no pairing in progress and no M also gets AUTH_FAILED and closes', () async {
      final h = SessionHarness(random: ScriptedRandom([]));
      await h.receive(
        '{"protocol":"setup","srp":{"stage":"proofToServer","securityLevel":2},"version":$kprpcProtocolVersion}',
      );
      expect(h.sentJson.single['error']['code'], 'AUTH_FAILED');
      expect(h.closes, [KprpcCloseReason.pairingFailed]);
    });

    test('a proof that arrives after the timeout by the clock gets the vector AUTH_EXPIRED and closes, with no timer fired', () async {
      final c = srpCase('srp-1');
      final v = errorCase('auth-expired-late-proof');
      final sc = v['scenario'] as Map<String, dynamic>;
      expect(sc['proofIsCorrect'], isTrue, reason: 'the C# refused a correct proof because it was late');
      final timeout = Duration(milliseconds: sc['pairingTimeoutMs'] as int);
      var now = DateTime.utc(2030, 1, 1);
      final store = InMemoryPairedKeyStore();
      final h = SessionHarness(
        random: ScriptedRandom([
          c['password']['pw4'] as String,
          c['s']['randomBytes'] as String,
          c['b']['randomBytes'] as String,
        ]),
        store: store,
        pairingTimeout: timeout,
        now: () => now,
      );
      await h.receive(c['wire']['identifyToServer'] as String);
      final pairing = h.pairings.single;
      now = now.add(Duration(milliseconds: sc['proofAtMs'] as int));

      await h.receive(c['wire']['proofToServer'] as String);

      expect(h.sentJson.last, serverWireJson(v['wire'] as String));
      expect(h.sentJson.last, {
        'protocol': 'setup',
        'srp': {'stage': 'proofToClient', 'securityLevel': 0},
        'version': kprpcProtocolVersion,
        'error': {'code': 'AUTH_EXPIRED'},
      });
      _expectCloseLikeVector(h, 'auth-expired-late-proof');
      await pairing.done;
      expect(pairing.cancelRequested, isTrue);
      expect(h.session.authorised, isFalse);
      expect(h.closes, [KprpcCloseReason.pairingTimedOut]);
      expect(h.events, ['send', 'send', 'close']);
      expect(await store.list(), isEmpty);
    });

    test('a proof that arrives just inside the timeout by the clock is accepted', () async {
      final c = srpCase('srp-1');
      var now = DateTime.utc(2030, 1, 1);
      final h = SessionHarness(
        random: ScriptedRandom([
          c['password']['pw4'] as String,
          c['s']['randomBytes'] as String,
          c['b']['randomBytes'] as String,
        ]),
        now: () => now,
      );
      await h.receive(c['wire']['identifyToServer'] as String);
      now = now.add(const Duration(minutes: 10)).subtract(const Duration(milliseconds: 1));
      await h.receive(c['wire']['proofToServer'] as String);
      expect(h.sentJson.last, serverWireJson(c['wire']['proofToClient'] as String));
      expect(h.session.authorised, isTrue);
    });

    test('an overdue proof is refused before its M is looked at', () async {
      final c = srpCase('srp-1');
      var now = DateTime.utc(2030, 1, 1);
      final h = SessionHarness(
        random: ScriptedRandom([
          c['password']['pw4'] as String,
          c['s']['randomBytes'] as String,
          c['b']['randomBytes'] as String,
        ]),
        now: () => now,
      );
      await h.receive(c['wire']['identifyToServer'] as String);
      now = now.add(const Duration(minutes: 11));
      await h.receive('{"protocol":"setup","srp":{"stage":"proofToServer","securityLevel":2},"version":131072}');
      expect(h.sentJson.last['error'], {'code': 'AUTH_EXPIRED'});
      expect(h.closes, [KprpcCloseReason.pairingTimedOut]);
    });

    test('identify without I, and without A, gets AUTH_MISSING_PARAM with the vector envelope', () async {
      final c = srpCase('srp-1');
      final h = SessionHarness(
        random: ScriptedRandom([c['password']['pw4'] as String, c['s']['randomBytes'] as String]),
      );
      await h.receive(
        '{"protocol":"setup","srp":{"stage":"identifyToServer","A":"AB","securityLevel":2},"version":$kprpcProtocolVersion}',
      );
      expect(h.sentJson.single, serverWireJson(errorCase('auth-missing-param-I')['wire'] as String));
      _expectCloseLikeVector(h, 'auth-missing-param-I');
      expect(h.pairings, isEmpty);

      final noA = SessionHarness(
        random: ScriptedRandom([c['password']['pw4'] as String, c['s']['randomBytes'] as String]),
      );
      await noA.receive(
        '{"protocol":"setup","srp":{"stage":"identifyToServer","I":"x","securityLevel":2},"version":$kprpcProtocolVersion}',
      );
      expect(noA.sentJson.single['error'], {
        'code': 'AUTH_MISSING_PARAM',
        'messageParams': ['A'],
      });
      expect(noA.sentJson.single['features'], websocketFeaturesOffered);
    });

    test('the features offered are read for each session, so a passkey offer applies to the next session', () async {
      final c = srpCase('srp-1');
      var passkeys = false;
      List<String> offer() => withPasskeyFeature(websocketFeaturesOffered, offered: passkeys);
      const identify =
          '{"protocol":"setup","srp":{"stage":"identifyToServer","I":"x","securityLevel":2},"version":$kprpcProtocolVersion}';

      final first = SessionHarness(
        random: ScriptedRandom([c['password']['pw4'] as String, c['s']['randomBytes'] as String]),
        featuresOffered: offer,
      );
      await first.receive(identify);
      expect(first.sentJson.single['features'], websocketFeaturesOffered);

      // The setting changed between the two sessions (plan P4.4).
      passkeys = true;
      final second = SessionHarness(
        random: ScriptedRandom([c['password']['pw4'] as String, c['s']['randomBytes'] as String]),
        featuresOffered: offer,
      );
      await second.receive(identify);
      expect(second.sentJson.single['features'], [...websocketFeaturesOffered, 'KPRPC_FEATURE_PASSKEYS']);
    });

    test('an A that is zero gets AUTH_INVALID_PARAM and no dialog', () async {
      final c = srpCase('srp-1');
      final h = SessionHarness(
        random: ScriptedRandom([
          c['password']['pw4'] as String,
          c['s']['randomBytes'] as String,
          c['b']['randomBytes'] as String,
        ]),
      );
      await h.receive(
        '{"protocol":"setup","srp":{"stage":"identifyToServer","I":"x","A":"0","securityLevel":2},"version":$kprpcProtocolVersion}',
      );
      expect(h.sentJson.single['error'], {'code': 'AUTH_INVALID_PARAM'});
      expect(h.pairings, isEmpty);
    });

    test('an identify while a pairing is open replaces it, and the old dialog closes', () async {
      final c = srpCase('srp-1');
      final random = ScriptedRandom([
        c['password']['pw4'] as String,
        c['s']['randomBytes'] as String,
        c['b']['randomBytes'] as String,
        c['password']['pw4'] as String,
        c['s']['randomBytes'] as String,
        c['b']['randomBytes'] as String,
      ]);
      final h = SessionHarness(random: random);
      await h.receive(c['wire']['identifyToServer'] as String);
      final first = h.pairings.single;
      await h.receive(c['wire']['identifyToServer'] as String);
      expect(first.isFinished, isTrue);
      expect(h.pairings, hasLength(2));
      expect(h.closes, isEmpty);
    });

    test('cancelling the dialog closes the connection and completes done', () async {
      final c = srpCase('srp-1');
      final h = SessionHarness(
        random: ScriptedRandom([
          c['password']['pw4'] as String,
          c['s']['randomBytes'] as String,
          c['b']['randomBytes'] as String,
        ]),
      );
      await h.receive(c['wire']['identifyToServer'] as String);
      final pairing = h.pairings.single;
      pairing.cancel();
      await pairing.done;
      expect(h.closes, [KprpcCloseReason.pairingCancelled]);
      expect(pairing.isFinished, isTrue);
      expect(h.session.authorised, isFalse);
    });

    test('a proof that arrives after the user cancelled is not answered and does not authorise', () async {
      final c = srpCase('srp-1');
      final h = SessionHarness(
        random: ScriptedRandom([
          c['password']['pw4'] as String,
          c['s']['randomBytes'] as String,
          c['b']['randomBytes'] as String,
        ]),
      );
      await h.receive(c['wire']['identifyToServer'] as String);
      final pairing = h.pairings.single;
      pairing.cancel();
      final proof = h.receive(c['wire']['proofToServer'] as String);
      await proof;
      await pairing.done;
      expect(h.sentJson, hasLength(1), reason: 'only the identifyToClient reply');
      expect(h.session.authorised, isFalse);
      expect(h.closes, [KprpcCloseReason.pairingCancelled]);
    });

    test('cancelling after the pairing succeeded does nothing', () async {
      final h = await _pairSrp1();
      h.pairings.single.cancel();
      await Future<void>.delayed(Duration.zero);
      expect(h.closes, isEmpty);
      expect(h.session.authorised, isTrue);
    });

    test('the pairing times out after the injected duration and closes the connection', () async {
      final c = srpCase('srp-1');
      final h = SessionHarness(
        random: ScriptedRandom([
          c['password']['pw4'] as String,
          c['s']['randomBytes'] as String,
          c['b']['randomBytes'] as String,
        ]),
        pairingTimeout: const Duration(milliseconds: 20),
      );
      await h.receive(c['wire']['identifyToServer'] as String);
      final pairing = h.pairings.single;
      await pairing.done;
      expect(h.closes, [KprpcCloseReason.pairingTimedOut]);
      expect(h.session.authorised, isFalse);
    });

    test('when the timer fires the client is sent AUTH_EXPIRED before the connection closes', () async {
      final c = srpCase('srp-1');
      final h = SessionHarness(
        random: ScriptedRandom([
          c['password']['pw4'] as String,
          c['s']['randomBytes'] as String,
          c['b']['randomBytes'] as String,
        ]),
        pairingTimeout: const Duration(milliseconds: 20),
      );
      await h.receive(c['wire']['identifyToServer'] as String);
      await h.pairings.single.done;

      expect(h.sentJson.last, serverWireJson(errorCase('auth-expired-pairing-timeout')['wire'] as String));
      expect(h.sentJson.last, {
        'protocol': 'setup',
        'srp': {'stage': 'proofToClient', 'securityLevel': 0},
        'version': kprpcProtocolVersion,
        'error': {'code': 'AUTH_EXPIRED'},
      });
      _expectCloseLikeVector(h, 'auth-expired-pairing-timeout');
      expect(h.closes, [KprpcCloseReason.pairingTimedOut]);
      expect(h.events, ['send', 'send', 'close']);
    });

    test('the timer fires after exactly the pairing timeout of the vector, and not a millisecond before', () {
      final v = errorCase('auth-expired-pairing-timeout');
      final sc = v['scenario'] as Map<String, dynamic>;
      final timeout = Duration(milliseconds: sc['pairingTimeoutMs'] as int);
      expect(timeout, const Duration(minutes: 10), reason: 'the session default is the C# default');
      fakeAsync((async) {
        final c = srpCase('srp-1');
        final h = SessionHarness(
          random: ScriptedRandom([
            c['password']['pw4'] as String,
            c['s']['randomBytes'] as String,
            c['b']['randomBytes'] as String,
          ]),
        );
        unawaited(h.receive(c['wire']['identifyToServer'] as String));
        async.flushMicrotasks();
        expect(h.sent, hasLength(1), reason: 'identifyToClient');

        async.elapse(timeout - const Duration(milliseconds: 1));
        expect(h.sent, hasLength(1), reason: 'nothing happens one millisecond early (the C# sent nothing either)');
        expect(h.closes, isEmpty);

        async.elapse(const Duration(milliseconds: 1));
        async.flushMicrotasks();
        expect(h.sentJson.last, serverWireJson(v['wire'] as String));
        _expectCloseLikeVector(h, 'auth-expired-pairing-timeout');
        expect(h.closes, [KprpcCloseReason.pairingTimedOut]);
        expect(h.events, ['send', 'send', 'close']);
      });
    });

    for (final (name, secondIdentify, extraDraws) in [
      (
        'missing A',
        '{"protocol":"setup","srp":{"stage":"identifyToServer","I":"x","securityLevel":2},"version":$kprpcProtocolVersion}',
        2,
      ),
      (
        'missing I',
        '{"protocol":"setup","srp":{"stage":"identifyToServer","A":"AB","securityLevel":2},"version":$kprpcProtocolVersion}',
        2,
      ),
      (
        'invalid A',
        '{"protocol":"setup","srp":{"stage":"identifyToServer","I":"x","A":"0","securityLevel":2},"version":$kprpcProtocolVersion}',
        3,
      ),
    ]) {
      test(
        'an identify with $name ends an earlier pairing, and a proof for the earlier handshake then fails',
        () async {
          final c = srpCase('srp-1');
          final draws = [
            c['password']['pw4'] as String,
            c['s']['randomBytes'] as String,
            c['b']['randomBytes'] as String,
          ];
          final h = SessionHarness(random: ScriptedRandom([...draws, ...draws.take(extraDraws)]));
          await h.receive(c['wire']['identifyToServer'] as String);
          final first = h.pairings.single;

          await h.receive(secondIdentify);
          expect(h.sentJson.last['error'], isNotNull);
          expect(first.isFinished, isTrue, reason: 'the earlier dialog closes');
          expect(h.pairings, hasLength(1), reason: 'no new dialog');
          expect(h.closes, isEmpty, reason: 'an ordinary protocol error does not close');

          await h.receive(c['wire']['proofToServer'] as String);
          expect(h.sentJson.last['error'], {
            'code': 'AUTH_FAILED',
            'messageParams': ['Keys do not match'],
          });
          expect(h.session.authorised, isFalse);
          expect(h.closes, [KprpcCloseReason.pairingFailed]);
        },
      );
    }

    test('a pairing that has succeeded is not closed by the timeout', () async {
      final h = SessionHarness(
        random: ScriptedRandom([
          srpCase('srp-1')['password']['pw4'] as String,
          srpCase('srp-1')['s']['randomBytes'] as String,
          srpCase('srp-1')['b']['randomBytes'] as String,
        ]),
        pairingTimeout: const Duration(milliseconds: 20),
      );
      await h.receive(srpCase('srp-1')['wire']['identifyToServer'] as String);
      await h.receive(srpCase('srp-1')['wire']['proofToServer'] as String);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(h.closes, isEmpty);
      expect(h.session.authorised, isTrue);
    });

    test('the transport closing ends the pairing without asking to close', () async {
      final c = srpCase('srp-1');
      final h = SessionHarness(
        random: ScriptedRandom([
          c['password']['pw4'] as String,
          c['s']['randomBytes'] as String,
          c['b']['randomBytes'] as String,
        ]),
      );
      await h.receive(c['wire']['identifyToServer'] as String);
      final pairing = h.pairings.single;
      h.session.transportClosed();
      await pairing.done;
      expect(h.closes, isEmpty);
      expect(h.session.authorised, isFalse);
    });

    test('a dialog that throws cancels the pairing', () async {
      final c = srpCase('srp-1');
      final h = SessionHarness(
        random: ScriptedRandom([
          c['password']['pw4'] as String,
          c['s']['randomBytes'] as String,
          c['b']['randomBytes'] as String,
        ]),
        pairingUi: (_) => Future<void>.error(StateError('no window')),
      );
      await h.receive(c['wire']['identifyToServer'] as String);
      await h.pairings.single.done;
      expect(h.closes, [KprpcCloseReason.pairingCancelled]);
    });

    test('security level 3 authorises the connection but writes no shared key', () async {
      final store = InMemoryPairedKeyStore();
      final h = await _pairSrp1(store: store, securityLevel: 3);
      expect(h.sentJson.first['srp']['securityLevel'], 3);
      expect(h.sentJson.last['srp']['securityLevel'], 3);
      expect(h.session.authorised, isTrue);
      expect(await store.list(), isEmpty);
    });

    test('the expiry is the injected authorisation expiry from the pairing time', () async {
      final now = DateTime.utc(2030, 6, 1);
      final store = InMemoryPairedKeyStore();
      await _pairSrp1(store: store, now: () => now);
      final stored = (await store.list()).single;
      expect(stored.expiry, now.add(const Duration(seconds: 31536000)));
    });
  });

  group('client name and description are sanitised before they reach the dialog or the store', () {
    test('the genuine extension name and description come through unchanged', () async {
      final c = srpCase('srp-1');
      final identify = wireJson(c['wire']['identifyToServer'] as String);
      expect(identify['clientDisplayName'], 'Kee');
      final h = _srp1Harness();
      await h.receive(c['wire']['identifyToServer'] as String);
      expect(h.pairings.single.clientDisplayName, identify['clientDisplayName']);
      expect(h.pairings.single.clientDisplayDescription, identify['clientDisplayDescription']);
    });

    test('a hostile name and description reach the dialog and the stored key sanitised', () async {
      final store = InMemoryPairedKeyStore();
      final h = _srp1Harness(store: store, now: () => DateTime.utc(2030, 1, 1));
      await h.receive(
        _srp1IdentifyWith(
          name: '\u202Eeek\u202C <script>Real\nKee</script> \u{1F600}${'x' * 200}',
          description: 'Line one\r\nLine two\u2028\u202E\u200Bhidden\u0000\t\t  end ${'y' * 400}',
        ),
      );

      final pairing = h.pairings.single;
      final expectedName = 'eek scriptRealKeescript ${'x' * 200}'.substring(0, 64).trim();
      expect(pairing.clientDisplayName, expectedName);
      expect(pairing.clientDisplayName.runes.length, lessThanOrEqualTo(64));
      final expectedDescription = 'Line one Line two hidden end ${'y' * 400}'.substring(0, 200);
      expect(pairing.clientDisplayDescription, expectedDescription);
      expect(pairing.clientDisplayDescription, isNot(contains('\n')));

      await h.receive(srpCase('srp-1')['wire']['proofToServer'] as String);
      expect(h.session.authorised, isTrue);
      final stored = await store.read(srpCase('srp-1')['I'] as String);
      expect(stored, isNotNull);
      expect(stored!.clientName, expectedName);
      expect(stored.clientDescription, expectedDescription);
    });

    test('a name and description with no valid characters give empty strings', () async {
      final store = InMemoryPairedKeyStore();
      final h = _srp1Harness(store: store, now: () => DateTime.utc(2030, 1, 1));
      await h.receive(_srp1IdentifyWith(name: '<>!\u202E\n', description: '\u200B\u202E \n\t'));
      expect(h.pairings.single.clientDisplayName, '');
      expect(h.pairings.single.clientDisplayDescription, '');
      await h.receive(srpCase('srp-1')['wire']['proofToServer'] as String);
      final stored = await store.read(srpCase('srp-1')['I'] as String);
      expect(stored!.clientName, '');
      expect(stored.clientDescription, '');
    });

    test('an identify with no name or description gives empty strings', () async {
      final store = InMemoryPairedKeyStore();
      final h = _srp1Harness(store: store, now: () => DateTime.utc(2030, 1, 1));
      await h.receive(_srp1IdentifyWith(omitName: true, omitDescription: true));
      expect(h.pairings.single.clientDisplayName, '');
      expect(h.pairings.single.clientDisplayDescription, '');
      await h.receive(srpCase('srp-1')['wire']['proofToServer'] as String);
      expect(h.session.authorised, isTrue);
      final stored = await store.read(srpCase('srp-1')['I'] as String);
      expect(stored!.clientName, '');
      expect(stored.clientDescription, '');
    });

    test('a name and description that are not strings give empty strings', () async {
      final h = _srp1Harness();
      await h.receive(_srp1IdentifyWith(name: 42, description: ['a', 'b']));
      expect(h.pairings.single.clientDisplayName, '');
      expect(h.pairings.single.clientDisplayDescription, '');
    });
  });

  group('a correct proof cancels the pairing timer before the key is stored', () {
    test('a key store slower than the pairing timeout does not time the pairing out', () async {
      final c = srpCase('srp-1');
      final store = _SlowWriteStore(const Duration(milliseconds: 60));
      // The clock is fixed, so only the timer (20 ms) could end the pairing while the key is being written (60 ms).
      final h = _srp1Harness(
        store: store,
        pairingTimeout: const Duration(milliseconds: 20),
        now: () => DateTime.utc(2030, 1, 1),
      );
      await h.receive(c['wire']['identifyToServer'] as String);
      final pairing = h.pairings.single;
      await h.receive(c['wire']['proofToServer'] as String);

      expect(h.session.authorised, isTrue);
      expect(h.sentJson.last, serverWireJson(c['wire']['proofToClient'] as String));
      expect(h.closes, isEmpty);
      expect(pairing.isFinished, isTrue);
      expect(pairing.cancelRequested, isFalse);
      expect(await store.read(c['I'] as String), isNotNull);

      // Nothing fires late either.
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(h.closes, isEmpty);
      expect(h.session.authorised, isTrue);
    });
  });

  group('pairing throttle', () {
    final start = DateTime.utc(2030, 1, 1);
    final identify = srpCase('srp-1')['wire']['identifyToServer'] as String;
    const noA =
        '{"protocol":"setup","srp":{"stage":"identifyToServer","I":"x","securityLevel":2},"version":$kprpcProtocolVersion}';
    const noI =
        '{"protocol":"setup","srp":{"stage":"identifyToServer","A":"AB","securityLevel":2},"version":$kprpcProtocolVersion}';

    // A throttle with all of its free attempts used up at [start]. [clock] is what it reads.
    KprpcPairingThrottle exhausted(DateTime Function() clock) {
      final throttle = KprpcPairingThrottle(now: clock);
      for (var i = 0; i < KprpcPairingThrottle.defaultFreeAttempts; i++) {
        expect(throttle.tryBeginAttempt(), isNull);
      }
      return throttle;
    }

    ScriptedRandom srp1Random() {
      final c = srpCase('srp-1');
      return ScriptedRandom([
        c['password']['pw4'] as String,
        c['s']['randomBytes'] as String,
        c['b']['randomBytes'] as String,
      ]);
    }

    String message(int seconds) => 'Too many unsuccessful pairing attempts. Try again in $seconds seconds.';

    test('a throttled identify draws no random bytes, shows no dialog, replies with the message and closes', () async {
      var now = start;
      final throttle = exhausted(() => now);
      now = start.add(const Duration(seconds: 10));
      final random = srp1Random();
      final h = SessionHarness(random: random, pairingThrottle: throttle);

      await h.receive(identify);

      expect(h.sentJson, [
        {
          'protocol': 'setup',
          'srp': {'stage': 'identifyToClient', 'securityLevel': 0},
          'version': kprpcProtocolVersion,
          'features': websocketFeaturesOffered,
          'error': {
            'code': 'AUTH_FAILED',
            'messageParams': [message(20)],
          },
        },
      ]);
      expect(random.unused, 3, reason: 'no random bytes were drawn');
      expect(h.pairings, isEmpty);
      expect(h.closes, [KprpcCloseReason.pairingThrottled]);
      expect(h.events, ['send', 'close']);
      expect(h.session.authorised, isFalse);

      // The connection is closed, and there was no SRP state to check a proof against.
      await h.receive(srpCase('srp-1')['wire']['proofToServer'] as String);
      expect(h.sent, hasLength(1));
    });

    // The two throttle vectors: a real PairingThrottle of the C# with a fixed clock, then a real identify. The Dart
    // throttle gets the same limits, the same allowed attempts at the same offsets and the same identify instant.
    for (final id in ['auth-failed-pairing-throttled', 'auth-failed-pairing-throttled-doubled-cooldown']) {
      test('$id: the reply equals the vector, and the connection closes as the C# closed its socket', () async {
        final v = errorCase(id);
        final sc = v['scenario'] as Map<String, dynamic>;
        final limits = sc['throttle'] as Map<String, dynamic>;
        final clockStart = DateTime.parse(sc['clockStartUtc'] as String);
        expect(clockStart.isUtc, isTrue);
        var now = clockStart;
        final throttle = KprpcPairingThrottle(
          now: () => now,
          freeAttempts: limits['freeAttempts'] as int,
          initialCooldown: Duration(milliseconds: limits['initialCooldownMs'] as int),
          maxCooldown: Duration(milliseconds: limits['maxCooldownMs'] as int),
          quietReset: Duration(milliseconds: limits['quietResetMs'] as int),
        );
        for (final at in (sc['allowedAttemptsAtMs'] as List).cast<int>()) {
          now = clockStart.add(Duration(milliseconds: at));
          expect(throttle.tryBeginAttempt(), isNull, reason: 'the C# allowed the attempt at $at ms');
        }
        now = clockStart.add(Duration(milliseconds: sc['identifyAtMs'] as int));
        final random = ScriptedRandom([]);
        final h = SessionHarness(random: random, pairingThrottle: throttle);

        await h.receive(identify);

        expect(h.sentJson, [serverWireJson(v['wire'] as String)]);
        expect(h.sentJson.single['features'], websocketFeaturesOffered);
        _expectCloseLikeVector(h, id);
        expect(h.closes, [KprpcCloseReason.pairingThrottled]);
        expect(h.events, ['send', 'close']);
        expect(h.pairings, isEmpty);
        expect(
          throttle.tryBeginAttempt(),
          Duration(milliseconds: sc['retryAfterMs'] as int),
          reason: 'the wait the C# throttle reported at that instant',
        );
      });
    }

    test('the seconds in the message are rounded up, and are at least one', () async {
      var now = start;
      final throttle = exhausted(() => now);

      now = start.add(const Duration(seconds: 10, milliseconds: -1)); // 20.001 s left
      final rounded = SessionHarness(random: srp1Random(), pairingThrottle: throttle);
      await rounded.receive(identify);
      expect(rounded.sentJson.single['error']['messageParams'], [message(21)]);

      now = start.add(const Duration(seconds: 30, milliseconds: -1)); // 1 ms left
      final minimum = SessionHarness(random: srp1Random(), pairingThrottle: throttle);
      await minimum.receive(identify);
      expect(minimum.sentJson.single['error']['messageParams'], [message(1)]);
    });

    test('a refused identify does not extend the cool-down', () async {
      var now = start;
      final throttle = exhausted(() => now);
      now = start.add(const Duration(seconds: 29));
      final h = SessionHarness(random: srp1Random(), pairingThrottle: throttle);
      await h.receive(identify);
      expect(h.closes, [KprpcCloseReason.pairingThrottled]);

      now = start.add(const Duration(seconds: 30));
      expect(throttle.tryBeginAttempt(), isNull);
    });

    test('an identify with no I or no A is not counted by the throttle', () async {
      var now = start;
      final throttle = exhausted(() => now);
      now = start.add(const Duration(seconds: 30)); // one attempt is available
      final c = srpCase('srp-1');
      final h = SessionHarness(
        random: ScriptedRandom([
          for (var i = 0; i < 2; i++) ...[c['password']['pw4'] as String, c['s']['randomBytes'] as String],
        ]),
        pairingThrottle: throttle,
      );

      await h.receive(noA);
      await h.receive(noI);

      expect(h.sentJson.map((m) => m['error']['code']), ['AUTH_MISSING_PARAM', 'AUTH_MISSING_PARAM']);
      expect(h.closes, isEmpty, reason: 'ordinary protocol errors do not close');
      expect(throttle.tryBeginAttempt(), isNull, reason: 'the available attempt was not used up');
    });

    test('an identify that is allowed is counted when it starts', () async {
      var now = start;
      final throttle = exhausted(() => now);
      now = start.add(const Duration(seconds: 30)); // one attempt is available
      final h = SessionHarness(random: srp1Random(), pairingThrottle: throttle);
      await h.receive(identify);
      expect(h.pairings, hasLength(1));
      expect(h.closes, isEmpty);

      expect(throttle.tryBeginAttempt(), const Duration(seconds: 60));
    });

    test('attempts on different sessions count together', () async {
      final throttle = KprpcPairingThrottle(now: () => start, freeAttempts: 1);

      final first = SessionHarness(random: srp1Random(), pairingThrottle: throttle);
      await first.receive(identify);
      expect(first.pairings, hasLength(1));

      final second = SessionHarness(random: srp1Random(), pairingThrottle: throttle);
      await second.receive(identify);
      expect(second.pairings, isEmpty);
      expect(second.closes, [KprpcCloseReason.pairingThrottled]);
      expect(second.sentJson.single['error']['messageParams'], [message(30)]);
      expect(first.closes, isEmpty, reason: 'the first connection is not affected');
    });

    test('with no throttle, identifies are never refused', () async {
      final c = srpCase('srp-1');
      final draws = [c['password']['pw4'] as String, c['s']['randomBytes'] as String, c['b']['randomBytes'] as String];
      final h = SessionHarness(random: ScriptedRandom([for (var i = 0; i < 10; i++) ...draws]));
      for (var i = 0; i < 10; i++) {
        await h.receive(identify);
      }
      expect(h.pairings, hasLength(10));
      expect(h.closes, isEmpty);
    });

    test('a successful pairing resets the throttle', () async {
      var now = start;
      final throttle = exhausted(() => now);
      now = start.add(const Duration(seconds: 30)); // one attempt is available
      final h = SessionHarness(random: srp1Random(), pairingThrottle: throttle, now: () => now);
      await h.receive(identify);
      await h.receive(srpCase('srp-1')['wire']['proofToServer'] as String);
      expect(h.session.authorised, isTrue);

      for (var i = 0; i < KprpcPairingThrottle.defaultFreeAttempts; i++) {
        expect(throttle.tryBeginAttempt(), isNull, reason: 'free again after the success, attempt $i');
      }
      expect(throttle.tryBeginAttempt(), const Duration(seconds: 30));
    });

    test('a failed proof does not reset the throttle', () async {
      var now = start;
      final throttle = exhausted(() => now);
      now = start.add(const Duration(seconds: 30)); // one attempt is available
      final h = SessionHarness(random: srp1Random(), pairingThrottle: throttle);
      await h.receive(identify);
      await h.receive(
        jsonEncode({
          'protocol': 'setup',
          'srp': {'stage': 'proofToServer', 'M': '0' * 64, 'securityLevel': 2},
          'version': 131072,
        }),
      );
      expect(h.closes, [KprpcCloseReason.pairingFailed]);
      expect(throttle.tryBeginAttempt(), const Duration(seconds: 60));
    });
  });

  group('reconnection with the stored key: key step 1 gets sc, key step 2 gets sr', () {
    test('the vector step 1 and step 3 replies (kcr-1)', () async {
      final k1 = keyCase('kcr-1');
      final store = await _storeWith(_srp1StoredKey());
      final h = SessionHarness(random: ScriptedRandom([k1['sc']['randomBytes'] as String]), store: store);
      await h.receive(jsonEncode(tsStep1Message(_srp1Id)));
      expect(h.sentJson.single, serverWireJson(k1['wire']['step1'] as String));
      expect(h.session.authorised, isFalse);

      await h.receive(k1['wire']['step2'] as String);
      expect(h.sentJson.last, serverWireJson(k1['wire']['step3'] as String));
      expect(h.session.authorised, isTrue);
    });

    test('5.2: a reconnect with the stored key gives the session the client name it was paired with', () async {
      final store = await _storeWith(_srp1StoredKey());
      final h = await _reconnectSrp1(store: store);
      expect(h.session.authorised, isTrue);
      expect(
        h.session.clientName,
        'Kee',
        reason: 'the key step sends no clientDisplayName, so it comes from the store',
      );
    });

    test('5.2: a stored name is sanitised again on reconnect before it can reach the audit line', () async {
      final key = PairedKey(
        username: _srp1Id,
        keyHex: _srp1Key,
        expiry: DateTime.utc(2100),
        clientName: 'Kee\u{202E}\u0007 Pass<script>',
        clientDescription: '',
        securityLevel: 2,
      );
      final store = await _storeWith(key);
      final h = await _reconnectSrp1(store: store);
      expect(h.session.authorised, isTrue);
      expect(h.session.clientName, 'Kee Passscript');
    });

    test('leading zero in cc is hashed as sent (kcr-2)', () async {
      final k2 = keyCase('kcr-2-leading-zero-cc');
      final store = await _storeWith(
        PairedKey(
          username: k2['username'] as String,
          keyHex: k2['K'] as String,
          expiry: DateTime.utc(2100),
          clientName: 'Kee',
          clientDescription: '',
          securityLevel: 2,
        ),
      );
      final h = SessionHarness(random: ScriptedRandom([k2['sc']['randomBytes'] as String]), store: store);
      await h.receive(
        jsonEncode({
          'protocol': 'setup',
          'key': {'username': k2['username'], 'securityLevel': 2},
          'version': 131072,
          'features': wireJson(srpCase('srp-1')['wire']['identifyToServer'] as String)['features'],
        }),
      );
      expect(h.sentJson.single, serverWireJson(k2['wire']['step1'] as String));
      await h.receive(k2['wire']['step2'] as String);
      expect(h.sentJson.last, serverWireJson(k2['wire']['step3'] as String));
      expect(h.session.authorised, isTrue);
    });

    test('a wrong key response gets the vector AUTH_FAILED envelope (kcr-3)', () async {
      final k3 = keyCase('kcr-3-wrong-key');
      final store = await _storeWith(_srp1StoredKey());
      final h = SessionHarness(random: ScriptedRandom([k3['sc']['randomBytes'] as String]), store: store);
      await h.receive(jsonEncode(tsStep1Message(_srp1Id)));
      await h.receive(k3['wire']['step2'] as String);
      expect(h.sentJson.last, serverWireJson(errorCase('auth-failed-keys-do-not-match')['wire'] as String));
      _expectCloseLikeVector(h, 'auth-failed-keys-do-not-match');
      expect(h.session.authorised, isFalse);
    });

    test('no stored key gets the vector AUTH_FAILED envelope', () async {
      final h = SessionHarness(random: ScriptedRandom([]));
      await h.receive(jsonEncode(tsStep1Message(_srp1Id)));
      expect(h.sentJson.single, serverWireJson(errorCase('auth-failed-stored-key-missing')['wire'] as String));
      _expectCloseLikeVector(h, 'auth-failed-stored-key-missing');
      expect(h.closes, [KprpcCloseReason.setupRefused]);
      expect(h.events, ['send', 'close'], reason: 'the reply goes out before the close');
    });

    test('a stored key that belongs to another username gets the vector mismatch envelope', () async {
      final h = SessionHarness(random: ScriptedRandom([]), store: _MismatchedStore());
      await h.receive(jsonEncode(tsStep1Message(_srp1Id)));
      expect(h.sentJson.single, serverWireJson(errorCase('auth-failed-username-mismatch')['wire'] as String));
      _expectCloseLikeVector(h, 'auth-failed-username-mismatch');
    });

    test('an expired key gets AUTH_EXPIRED, and identify then starts a new pairing', () async {
      final c = srpCase('srp-1');
      final store = await _storeWith(_srp1StoredKey(expiry: DateTime.utc(2001)));
      final h = SessionHarness(
        random: ScriptedRandom([
          c['password']['pw4'] as String,
          c['s']['randomBytes'] as String,
          c['b']['randomBytes'] as String,
        ]),
        store: store,
      );
      await h.receive(jsonEncode(tsStep1Message(_srp1Id)));
      expect(h.sentJson.single, serverWireJson(errorCase('auth-expired')['wire'] as String));
      _expectCloseLikeVector(h, 'auth-expired');
      expect(h.session.authorised, isFalse);

      await h.receive(c['wire']['identifyToServer'] as String);
      expect(h.sentJson.last, serverWireJson(c['wire']['identifyToClient'] as String));
      expect(h.pairings, hasLength(1));
    });

    test('an expired key is refused at step 2 even if step 1 was skipped', () async {
      final k1 = keyCase('kcr-1');
      final store = await _storeWith(_srp1StoredKey(expiry: DateTime.utc(2001)));
      final h = SessionHarness(random: ScriptedRandom([]), store: store);
      await h.receive(_atServerVersion(k1['wire']['step2'] as String));
      expect(h.sentJson.single['error'], {
        'code': 'AUTH_FAILED',
        'messageParams': [isA<String>()],
      });
      expect(h.session.authorised, isFalse);
    });

    test('step 2 without step 1 is refused', () async {
      final h = SessionHarness(random: ScriptedRandom([]));
      await h.receive(_atServerVersion(keyCase('kcr-1')['wire']['step2'] as String));
      expect(h.sentJson.single, serverWireJson(errorCase('auth-failed-key-challenge-not-started')['wire'] as String));
      _expectCloseLikeVector(h, 'auth-failed-key-challenge-not-started');
      expect(h.session.authorised, isFalse);
    });

    test('a key message with neither username nor cc/cr gets no reply', () async {
      final h = SessionHarness(random: ScriptedRandom([]));
      await h.receive('{"protocol":"setup","key":{"securityLevel":2},"version":$kprpcProtocolVersion}');
      expect(h.sent, isEmpty);
      expect(h.closes, isEmpty);
    });
  });

  group('encrypted JSON-RPC with the vector keys', () {
    test('enc-1: the request reaches the handler decrypted, and the reply equals the vector', () async {
      final e = encCase('enc-1-short');
      final sv = e['serverToClientDeterministic'] as Map<String, dynamic>;
      final k1 = keyCase('kcr-1');
      final store = await _storeWith(_srp1StoredKey());
      final h = await _reconnectSrp1(
        store: store,
        draws: [sv['serverIvHex'] as String],
        handler: (request) {
          expect(request, e['plaintext']);
          return sv['plaintext'] as String;
        },
      );
      expect(h.session.authorised, isTrue);

      await h.receive((e['clientToServer'] as Map<String, dynamic>)['wire'] as String);
      expect(h.jsonRpcRequests, [e['plaintext']]);
      expect(h.clientFeaturesSeen, contains(kprpcFeatureDtoV2));
      expect(h.sentJson.last, serverWireJson(sv['wire'] as String));
      expect(k1['K'], _srp1Key);
    });

    test('enc-2: a reply with trailing spaces in its plaintext is reproduced exactly', () async {
      final e = encCase('enc-2-multi-block');
      final sv = e['serverToClientDeterministic'] as Map<String, dynamic>;
      final store = await _storeWith(_srp1StoredKey());
      final h = await _reconnectSrp1(
        store: store,
        draws: [sv['serverIvHex'] as String],
        handler: (_) => sv['plaintext'] as String,
      );
      await h.receive((e['clientToServer'] as Map<String, dynamic>)['wire'] as String);
      expect(h.jsonRpcRequests, [e['plaintext']]);
      expect(h.sentJson.last, serverWireJson(sv['wire'] as String));
      expect(h.sent.last, sv['wire']);
    });

    test('enc-3: unicode request and reply', () async {
      final e = encCase('enc-3-unicode');
      final sv = e['serverToClientDeterministic'] as Map<String, dynamic>;
      final store = await _storeWith(_srp1StoredKey());
      final h = await _reconnectSrp1(
        store: store,
        draws: [sv['serverIvHex'] as String],
        handler: (_) => sv['plaintext'] as String,
      );
      await h.receive((e['clientToServer'] as Map<String, dynamic>)['wire'] as String);
      expect(h.jsonRpcRequests, [e['plaintext']]);
      expect(h.sentJson.last, serverWireJson(sv['wire'] as String));
    });

    test('a jsonrpc before authorisation is refused and the handler is not called', () async {
      final e = encCase('enc-1-short');
      final h = SessionHarness(random: ScriptedRandom([]), handler: (_) => 'unused');
      await h.receive(_atServerVersion((e['clientToServer'] as Map<String, dynamic>)['wire'] as String));
      expect(h.sentJson.single['protocol'], 'error');
      expect(h.sentJson.single['error'], {
        'code': 'AUTH_FAILED',
        'messageParams': ['Not authorised'],
      });
      expect(h.jsonRpcRequests, isEmpty);
    });

    test('a tampered MAC gets no reply and no handler call, and the session stays authorised', () async {
      final e = encCase('enc-1-short');
      final sv = e['serverToClientDeterministic'] as Map<String, dynamic>;
      final store = await _storeWith(_srp1StoredKey());
      final h = await _reconnectSrp1(
        store: store,
        draws: [sv['serverIvHex'] as String, sv['serverIvHex'] as String],
        handler: (_) => sv['plaintext'] as String,
      );
      final sentBefore = h.sent.length;

      final wire = wireJson((e['clientToServer'] as Map<String, dynamic>)['wire'] as String);
      final container = Map<String, dynamic>.of(wire['jsonrpc'] as Map<String, dynamic>);
      final mac = base64.decode(container['hmac'] as String);
      mac[0] ^= 0x01;
      container['hmac'] = base64.encode(mac);
      await h.receive(jsonEncode({...wire, 'jsonrpc': container}));

      expect(h.sent, hasLength(sentBefore));
      expect(h.jsonRpcRequests, isEmpty);
      expect(h.session.authorised, isTrue);

      // The session still works for a good message.
      await h.receive((e['clientToServer'] as Map<String, dynamic>)['wire'] as String);
      expect(h.jsonRpcRequests, [e['plaintext']]);
      expect(h.sentJson.last, serverWireJson(sv['wire'] as String));
    });

    test('a handler that throws sends nothing, and the session stays up', () async {
      final e = encCase('enc-1-short');
      final store = await _storeWith(_srp1StoredKey());
      final h = await _reconnectSrp1(store: store, handler: (_) => throw StateError('dispatcher bug'));
      final sentBefore = h.sent.length;
      await h.receive((e['clientToServer'] as Map<String, dynamic>)['wire'] as String);
      expect(h.sent, hasLength(sentBefore));
      expect(h.session.authorised, isTrue);
    });

    test('a notification (no reply from the handler) gets no reply, and the session stays authorised', () async {
      final e = encCase('enc-1-short');
      final store = await _storeWith(_srp1StoredKey());
      final h = await _reconnectSrp1(store: store, handler: (_) => null);
      final sentBefore = h.sent.length;
      await h.receive((e['clientToServer'] as Map<String, dynamic>)['wire'] as String);
      expect(h.jsonRpcRequests, hasLength(1));
      expect(h.sent, hasLength(sentBefore));
      expect(h.session.authorised, isTrue);
    });

    test(
      'a reply that cannot be encrypted is answered with AUTH_RESTART "Encryption error" and de-authorises',
      () async {
        final e = encCase('enc-1-short');
        final store = await _storeWith(_srp1StoredKey());
        // No random draws are left for the reply's IV, so encryption fails.
        final h = await _reconnectSrp1(store: store, handler: (_) => 'a reply');
        await h.receive((e['clientToServer'] as Map<String, dynamic>)['wire'] as String);
        expect(h.sentJson.last, {
          'protocol': 'error',
          'version': kprpcProtocolVersion,
          'error': {
            'code': 'AUTH_RESTART',
            'messageParams': ['Encryption error'],
          },
        });
        expect(h.session.authorised, isFalse);
      },
    );

    test('an empty handler response also gets no reply and keeps the session authorised', () async {
      final e = encCase('enc-1-short');
      final store = await _storeWith(_srp1StoredKey());
      final h = await _reconnectSrp1(store: store, handler: (_) => '');
      final sentBefore = h.sent.length;
      await h.receive((e['clientToServer'] as Map<String, dynamic>)['wire'] as String);
      expect(h.sent, hasLength(sentBefore));
      expect(h.session.authorised, isTrue);
    });

    test('a message that is not an encrypted container is dropped', () async {
      final store = await _storeWith(_srp1StoredKey());
      final h = await _reconnectSrp1(store: store, handler: (_) => 'unused');
      final sentBefore = h.sent.length;
      await h.receive('{"protocol":"jsonrpc","jsonrpc":{"message":"x"},"version":$kprpcProtocolVersion}');
      expect(h.sent, hasLength(sentBefore));
      expect(h.jsonRpcRequests, isEmpty);
    });

    test('sendNotification is silent before authorisation and encrypts after it', () async {
      final e = encCase('enc-1-short');
      final sv = e['serverToClientDeterministic'] as Map<String, dynamic>;
      final store = await _storeWith(_srp1StoredKey());
      final unauthorised = SessionHarness(random: ScriptedRandom([]));
      unauthorised.session.sendNotification('{"id":5,"method":"KPRPCListener","params":[3]}');
      expect(unauthorised.sent, isEmpty);

      final h = await _reconnectSrp1(store: store, draws: [sv['serverIvHex'] as String]);
      const signal = '{"id":5,"method":"KPRPCListener","params":[3]}';
      h.session.sendNotification(signal);
      final frame = h.sentJson.last;
      expect(frame['protocol'], 'jsonrpc');
      expect(frame['version'], kprpcProtocolVersion);
      final client = KprpcChannelCrypto(keyHex: _srp1Key, random: ScriptedRandom([]).draw);
      expect(client.decrypt(KprpcEncryptedContainer.fromJson(frame['jsonrpc'])!), signal);
    });

    test('after the transport closes, nothing is sent', () async {
      final store = await _storeWith(_srp1StoredKey());
      final h = await _reconnectSrp1(store: store, handler: (_) => 'x');
      h.session.transportClosed();
      final sentBefore = h.sent.length;
      h.session.sendNotification('{"id":1}');
      await h.receive(encCase('enc-1-short')['clientToServer']['wire'] as String);
      expect(h.sent, hasLength(sentBefore));
    });
  });

  group('error envelopes from the vectors', () {
    test('the C# closes its socket after exactly these executed envelopes, and each is replayed in this file', () {
      final envelopes = (vectors['errorEnvelopes'] as List).cast<Map<String, dynamic>>();
      expect(envelopes.where((e) => e['socketClosed'] == true).map((e) => e['id']), [
        'auth-client-security-level-too-low',
        'auth-failed-srp-proof',
        'auth-failed-stored-key-missing',
        'auth-failed-pairing-throttled',
        'auth-failed-pairing-throttled-doubled-cooldown',
        'auth-expired-pairing-timeout',
        'auth-expired-late-proof',
        'auth-failed-proof-without-handshake',
      ]);
      // Every envelope is executed against the real C#, so each records the socket.
      expect(envelopes.where((e) => e['socketClosed'] == null), isEmpty);
    });

    test('invalid-message: text that is not JSON', () async {
      final h = SessionHarness(random: ScriptedRandom([]));
      await h.receive('this is not json');
      expect(h.sentJson.single, serverWireJson(errorCase('invalid-message')['wire'] as String));
      _expectCloseLikeVector(h, 'invalid-message');
      expect(h.session.authorised, isFalse);
    });

    test('invalid-message: JSON that is not an object', () async {
      final h = SessionHarness(random: ScriptedRandom([]));
      await h.receive('[1,2,3]');
      expect(h.sentJson.single, serverWireJson(errorCase('invalid-message')['wire'] as String));
      _expectCloseLikeVector(h, 'invalid-message');
    });

    test('unrecognised-protocol', () async {
      final h = SessionHarness(random: ScriptedRandom([]));
      await h.receive('{"protocol":"bogus","version":$kprpcProtocolVersion}');
      expect(h.sentJson.single, serverWireJson(errorCase('unrecognised-protocol')['wire'] as String));
      _expectCloseLikeVector(h, 'unrecognised-protocol');
    });

    test('unrecognised-protocol also covers a message with no protocol', () async {
      final h = SessionHarness(random: ScriptedRandom([]));
      await h.receive('{"version":$kprpcProtocolVersion}');
      expect(h.sentJson.single['error']['code'], 'UNRECOGNISED_PROTOCOL');
    });

    test('version-client-too-low: a different version with no required features', () async {
      final h = SessionHarness(random: ScriptedRandom([]));
      await h.receive('{"protocol":"setup","version":131072}');
      expect(h.sentJson.single, serverWireJson(errorCase('version-client-too-low')['wire'] as String));
      _expectCloseLikeVector(h, 'version-client-too-low');
    });

    test('a different version with the required features is accepted', () async {
      final c = srpCase('srp-1');
      final h = SessionHarness(
        random: ScriptedRandom([
          c['password']['pw4'] as String,
          c['s']['randomBytes'] as String,
          c['b']['randomBytes'] as String,
        ]),
      );
      // The extension sends version 131072 and the features in its identify message: that is the normal path.
      await h.receive(c['wire']['identifyToServer'] as String);
      expect(h.sentJson.single['protocol'], 'setup');
      expect(h.session.clientFeatures, isNotEmpty);
    });

    test('auth-client-security-level-too-low: key path', () async {
      final h = SessionHarness(random: ScriptedRandom([]));
      await h.receive(
        '{"protocol":"setup","version":$kprpcProtocolVersion,"key":{"securityLevel":1,"username":"$_srp1Id"}}',
      );
      expect(h.sentJson.single, serverWireJson(errorCase('auth-client-security-level-too-low')['wire'] as String));
      _expectCloseLikeVector(h, 'auth-client-security-level-too-low');
    });

    test('auth-client-security-level-too-low: SRP path is refused before a dialog is shown', () async {
      final h = SessionHarness(random: ScriptedRandom([]));
      await h.receive(
        jsonEncode({
          'protocol': 'setup',
          'version': kprpcProtocolVersion,
          'srp': {'stage': 'identifyToServer', 'I': _srp1Id, 'A': 'AB', 'securityLevel': 1},
        }),
      );
      expect(h.sentJson.single, serverWireJson(errorCase('auth-client-security-level-too-low')['wire'] as String));
      _expectCloseLikeVector(h, 'auth-client-security-level-too-low');
      expect(h.pairings, isEmpty);
    });

    test('a security level of 0 (missing) is refused too', () async {
      final h = SessionHarness(random: ScriptedRandom([]));
      await h.receive('{"protocol":"setup","version":$kprpcProtocolVersion,"key":{"username":"x"}}');
      expect(h.sentJson.single['error']['code'], 'AUTH_CLIENT_SECURITY_LEVEL_TOO_LOW');
    });

    test('auth-restart-already-authorised', () async {
      final h = await _pairSrp1();
      await h.receive(
        '{"protocol":"setup","srp":{"stage":"identifyToServer","securityLevel":2},"version":$kprpcProtocolVersion}',
      );
      expect(h.sentJson.last, serverWireJson(errorCase('auth-restart-already-authorised')['wire'] as String));
      _expectCloseLikeVector(h, 'auth-restart-already-authorised');
      // KeePassRPC's AbortWithMessageToClient clears Authorised, so this connection must authenticate again.
      expect(h.session.authorised, isFalse);
    });

    test('a setup message with neither srp nor key is invalid-message', () async {
      final h = SessionHarness(random: ScriptedRandom([]));
      await h.receive('{"protocol":"setup","version":$kprpcProtocolVersion}');
      expect(h.sentJson.single['error']['code'], 'INVALID_MESSAGE');
    });

    test('an unknown srp stage gets no reply', () async {
      final h = SessionHarness(random: ScriptedRandom([]));
      await h.receive('{"protocol":"setup","srp":{"stage":"other","securityLevel":2},"version":$kprpcProtocolVersion}');
      expect(h.sent, isEmpty);
    });

    test('features are recorded from the first message that has them, and later sets are ignored', () async {
      final h = SessionHarness(random: ScriptedRandom([]));
      // An unknown stage gets no reply and does not abort, so the features are kept.
      await h.receive(
        jsonEncode({
          'protocol': 'setup',
          'srp': {'stage': 'other', 'securityLevel': 2},
          'version': kprpcProtocolVersion,
          'features': ['A', 'B'],
        }),
      );
      await h.receive(
        jsonEncode({
          'protocol': 'setup',
          'srp': {'stage': 'other', 'securityLevel': 2},
          'version': kprpcProtocolVersion,
          'features': ['C'],
        }),
      );
      expect(h.session.clientFeatures, ['A', 'B']);
      expect(h.sent, isEmpty);
    });

    test('an abort (here an unrecognised protocol) clears the features, as KeePassRPC does', () async {
      final h = SessionHarness(random: ScriptedRandom([]));
      await h.receive(
        jsonEncode({
          'protocol': 'bogus',
          'version': kprpcProtocolVersion,
          'features': ['A'],
        }),
      );
      expect(h.session.clientFeatures, isEmpty);
      expect(h.sentJson.single['error']['code'], 'UNRECOGNISED_PROTOCOL');
    });
  });

  group('construction', () {
    test('a security level other than 2 or 3 is refused, as level 1 is not offered', () {
      expect(
        () => KprpcSecureSession(
          send: (_) {},
          close: (_) {},
          keyStore: InMemoryPairedKeyStore(),
          onPairingRequested: (_) async {},
          handleJsonRpc: (_, _) async => null,
          securityLevel: 1,
        ),
        throwsArgumentError,
      );
    });
  });
}
