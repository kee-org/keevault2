import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/credentials/quick_unlock/quick_unlock_backend.dart';
import 'package:keevault/credentials/quick_unlock/quick_unlock_record_auth.dart';
import 'package:keevault/credentials/quick_unlock/record_store.dart';
import 'package:keevault/credentials/quick_unlock/wrapped_blob_backend.dart';

import 'fake_key_releaser.dart';

String _b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

List<int> _unb64(String text) => base64Url.decode(text + '=' * ((4 - text.length % 4) % 4));

/// The stored record, decoded to a mutable map, for tampering tests.
Map<String, dynamic> _record(MemoryQuickUnlockRecordStore store) => jsonDecode(store.record!) as Map<String, dynamic>;

void _save(MemoryQuickUnlockRecordStore store, Map<String, dynamic> record) => store.record = jsonEncode(record);

/// What the holder of [keyPair] can read from the stored record: the blob, if it was encrypted to them.
Future<String> _decryptWith(SimpleKeyPair keyPair, String raw) async {
  final record = jsonDecode(raw) as Map<String, dynamic>;
  final blob = record['blob'] as Map<String, dynamic>;
  final epk = _unb64(blob['epk'] as String);
  final shared = await X25519().sharedSecretKey(
    keyPair: keyPair,
    remotePublicKey: SimplePublicKey(epk, type: KeyPairType.x25519),
  );
  final key = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
    secretKey: shared,
    nonce: [...epk, ...(await keyPair.extractPublicKey()).bytes],
    info: utf8.encode('keevault quick unlock v1 blob|dev'),
  );
  final ct = _unb64(blob['ct'] as String);
  final plain = await AesGcm.with256bits().decrypt(
    SecretBox(ct.sublist(0, ct.length - 16), nonce: _unb64(blob['iv'] as String), mac: Mac(ct.sublist(ct.length - 16))),
    secretKey: key,
    aad: utf8.encode('kvqu1|blob|dev|${blob['epk']}'),
  );
  return utf8.decode(plain);
}

QuickUnlockKdfParams _kdf({int salt = 1, int memoryKiB = 1024}) => QuickUnlockKdfParams(
  type: 0,
  version: 0x13,
  salt: List.filled(32, salt),
  memoryKiB: memoryKiB,
  iterations: 1,
  parallelism: 4,
);

/// Stands in for Argon2 over [password]: the result depends on the password and every parameter that these tests vary.
Uint8List _derive(int password, QuickUnlockKdfParams kdf) =>
    Uint8List.fromList(List.generate(32, (i) => (password * 31 + kdf.salt.first * 7 + kdf.memoryKiB + i) & 0xff));

/// The proof of someone who has opened the vault with [password]. Adds to [derivations] when asked to derive again.
QuickUnlockRecordAuth _auth({
  String user = 'u1',
  int password = 1,
  QuickUnlockKdfParams? kdf,
  List<QuickUnlockKdfParams>? derivations,
}) => QuickUnlockRecordAuth(
  userId: user,
  kdf: kdf ?? _kdf(),
  kdfResult: _derive(password, kdf ?? _kdf()),
  deriveWith: (other) async {
    derivations?.add(other);
    return _derive(password, other);
  },
);

void main() {
  late FakeKeyReleaser releaser;
  late MemoryQuickUnlockRecordStore store;
  late WrappedBlobBackend backend;

  setUp(() {
    releaser = FakeKeyReleaser();
    store = MemoryQuickUnlockRecordStore();
    backend = WrappedBlobBackend(releaser: releaser, store: store, stage: 'dev');
  });

  test('not enrolled initially', () async {
    expect(backend.needsEnrolment, isTrue);
    expect(backend.readNeedsUserAction, isTrue);
    expect(await backend.isEnrolled(), isFalse);
    expect(await backend.read(), isNull);
    expect(await backend.write('hello', {}), isFalse);
  });

  test('enrol, write and read in the same session release nothing', () async {
    await backend.enrol();
    expect(await backend.isEnrolled(), isTrue);
    expect(await backend.write('hello', {'u1': 123}), isTrue);
    expect(await backend.read(), 'hello');
    expect(releaser.releaseCount, 0);
  });

  test('after lock, write does not release and read releases once', () async {
    await backend.enrol();
    await backend.write('old', {});
    backend.lock();

    expect(await backend.write('newest', {}), isTrue);
    expect(releaser.releaseCount, 0);

    expect(await backend.read(), 'newest');
    expect(releaser.releaseCount, 1);

    expect(await backend.read(), 'newest');
    expect(releaser.releaseCount, 1);
  });

  test('a fresh backend over the same store reads with one release', () async {
    await backend.enrol();
    await backend.write('hello', {});

    final restarted = WrappedBlobBackend(releaser: releaser, store: store, stage: 'dev');
    expect(await restarted.isEnrolled(), isTrue);
    expect(await restarted.read(), 'hello');
    expect(releaser.releaseCount, 1);
  });

  test('stored expiry hints are answered by user id', () async {
    await backend.enrol();
    await backend.write('hello', {'u1': 123});
    expect(await backend.storedExpiryFor('u1'), 123);
    expect(await backend.storedExpiryFor('other'), isNull);
  });

  test('the stored record holds neither the contents nor the user id in clear', () async {
    await backend.enrol();
    await backend.write('hello', {'u1': 123});
    final raw = store.record!;
    // A bare substring check for 'u1' would match random base64 now and then, so check the JSON key form.
    expect(raw.contains('hello'), isFalse);
    expect(raw.contains('"u1"'), isFalse);
  });

  test('a changed blob ciphertext is reported as corrupt', () async {
    await backend.enrol();
    await backend.write('hello', {});

    final record = _record(store);
    final blob = record['blob'] as Map<String, dynamic>;
    final ct = _unb64(blob['ct'] as String);
    ct[0] ^= 1;
    blob['ct'] = _b64(ct);
    _save(store, record);

    expect(await backend.read(), isNull);
    expect(backend.lastReadFailure, QuickUnlockReason.corrupt);
  });

  test('a changed slot wrapped key is reported as corrupt after lock', () async {
    await backend.enrol();
    await backend.write('hello', {});
    backend.lock();

    final record = _record(store);
    final slot = (record['slots'] as List).first as Map<String, dynamic>;
    final wrapped = _unb64(slot['wrapped'] as String);
    wrapped[0] ^= 1;
    slot['wrapped'] = _b64(wrapped);
    _save(store, record);

    expect(await backend.read(), isNull);
    expect(backend.lastReadFailure, QuickUnlockReason.corrupt);
    expect(releaser.releaseCount, 1);
  });

  test('a release that gives a different secret is reported as corrupt', () async {
    await backend.enrol();
    await backend.write('hello', {});
    backend.lock();
    releaser.secret = Uint8List.fromList(List<int>.filled(32, 9));

    expect(await backend.read(), isNull);
    expect(backend.lastReadFailure, QuickUnlockReason.corrupt);
  });

  test('a cancelled release is reported with its reason', () async {
    await backend.enrol();
    await backend.write('hello', {});
    backend.lock();
    releaser.throwOnRelease = const QuickUnlockException(QuickUnlockReason.cancelled);

    expect(await backend.read(), isNull);
    expect(backend.lastReadFailure, QuickUnlockReason.cancelled);
  });

  test('a record for another stage is not enrolled here', () async {
    await backend.enrol();
    await backend.write('hello', {});

    final record = _record(store);
    record['stage'] = 'beta';
    _save(store, record);

    expect(await backend.isEnrolled(), isFalse);
    expect(await backend.read(), isNull);
    expect(backend.lastReadFailure, QuickUnlockReason.notEnrolled);
  });

  test('re-enrolling forgets the first slot and drops the old blob', () async {
    await backend.enrol();
    await backend.write('hello', {});
    await backend.enrol();

    expect(releaser.forgotten, [
      {'credentialId': 'fake-1'},
    ]);
    expect(await backend.read(), isNull);
  });

  test('delete forgets the slots, removes the record and reports success', () async {
    await backend.enrol();
    await backend.write('hello', {});

    expect(await backend.delete(), isTrue);
    expect(releaser.forgotten, [
      {'credentialId': 'fake-1'},
    ]);
    expect(store.record, isNull);
    expect(await backend.isEnrolled(), isFalse);
  });

  test('enrol with a secret that is not 32 bytes throws prfFailed', () async {
    releaser.secret = Uint8List.fromList(List<int>.filled(16, 1));
    await expectLater(
      backend.enrol(),
      throwsA(isA<QuickUnlockException>().having((e) => e.reason, 'reason', QuickUnlockReason.prfFailed)),
    );
    expect(store.record, isNull);
  });

  test('overlapping writes run in turn and the last one wins', () async {
    await backend.enrol();
    final first = backend.write('a', {});
    final second = backend.write('b', {});
    expect(await Future.wait([first, second]), [true, true]);
    expect(await backend.read(), 'b');
  });

  group('a record this process has not enrolled or released', () {
    /// The app after a restart, with the same releaser and store.
    WrappedBlobBackend restart() => WrappedBlobBackend(releaser: releaser, store: store, stage: 'dev');

    Future<void> expectRefused(WrappedBlobBackend backend, {QuickUnlockRecordAuth? auth}) async {
      final before = store.record;
      expect(await backend.write('secret', {'u1': 1}, auth: auth), isFalse);
      expect(backend.lastWriteFailure, QuickUnlockReason.recordUntrusted);
      expect(store.record, before, reason: 'nothing is stored');
      expect(releaser.releaseCount, 0, reason: 'and nothing prompts');
    }

    setUp(() async {
      await backend.enrol();
      expect(await backend.write('first', {'u1': 123}, auth: _auth()), isTrue);
      expect(backend.lastWriteFailure, isNull);
    });

    test('is written to without a prompt when its tag is valid', () async {
      final restarted = restart();
      expect(await restarted.write('second', {'u1': 123}, auth: _auth()), isTrue);
      expect(releaser.releaseCount, 0);
      expect(await restarted.read(), 'second');
      expect(releaser.releaseCount, 1);
    });

    test('with a swapped public key is refused, and the attacker gets nothing', () async {
      final attacker = await X25519().newKeyPair();
      final record = _record(store);
      record['publicKey'] = _b64((await attacker.extractPublicKey()).bytes);
      _save(store, record);
      await expectRefused(restart(), auth: _auth());
    });

    test('that was planted for someone who never enrolled is refused', () async {
      final attacker = await X25519().newKeyPair();
      // Everything the attacker can choose, including a tag made with a key derivation result of their own.
      final other = MemoryQuickUnlockRecordStore();
      final theirs = WrappedBlobBackend(releaser: FakeKeyReleaser(), store: other, stage: 'dev');
      await theirs.enrol();
      await theirs.write('theirs', {'u1': 123}, auth: _auth(password: 99));
      final planted = _record(other);
      planted['publicKey'] = _b64((await attacker.extractPublicKey()).bytes);
      final untagged = {...planted}..remove('auth');
      for (final record in [planted, _record(other), untagged]) {
        _save(store, record);
        await expectRefused(restart(), auth: _auth());
      }
    });

    test('is refused without a proof', () async {
      await expectRefused(restart());
    });

    test('is refused when anything the tag covers has changed', () async {
      final original = store.record!;
      void slot(String key, Object value) {
        final record = _record(store);
        ((record['slots'] as List).first as Map)[key] = value;
        _save(store, record);
      }

      for (final change in [
        () => slot('id', 'other'),
        () => slot('params', {'credentialId': 'attacker'}),
        () => slot('iv', 'AAAA'),
        () => slot('wrapped', 'AAAA'),
        () {
          final record = _record(store);
          (record['slots'] as List).add((record['slots'] as List).first);
          _save(store, record);
        },
        () {
          final record = _record(store);
          final auth = record['auth'] as Map;
          ((auth.values.single as Map)['kdf'] as Map)['iterations'] = 2;
          _save(store, record);
        },
      ]) {
        store.record = original;
        change();
        await expectRefused(restart(), auth: _auth());
      }
    });

    test('is refused for another user and after the password changed elsewhere', () async {
      await expectRefused(restart(), auth: _auth(user: 'u2'));
      await expectRefused(restart(), auth: _auth(password: 2));
    });

    test('a tag of another user cannot be moved to this one', () async {
      final record = _record(store);
      final auth = record['auth'] as Map;
      final tag = auth.values.single;
      record['auth'] = {'AAAA': tag};
      _save(store, record);
      await expectRefused(restart(), auth: _auth());
    });

    test('reading it once vouches for it, so a changed password can be stored', () async {
      final restarted = restart();
      expect(await restarted.read(), 'first');
      restarted.lock();
      expect(await restarted.write('new password', {'u1': 5}, auth: _auth(password: 2)), isTrue);
      // The tag was made again, for the new password only.
      expect(await restart().write('later', {'u1': 5}, auth: _auth(password: 2)), isTrue);
      expect(await restart().write('later', {'u1': 5}, auth: _auth()), isFalse);
    });

    test('when the key derivation settings have changed, the recorded ones are derived with once', () async {
      final derivations = <QuickUnlockKdfParams>[];
      final now = _kdf(salt: 2, memoryKiB: 2048);
      expect(await restart().write('x', {'u1': 1}, auth: _auth(kdf: now, derivations: derivations)), isTrue);
      expect(derivations, [_kdf()]);

      // The new tag uses the vault's current settings.
      derivations.clear();
      expect(await restart().write('y', {'u1': 1}, auth: _auth(kdf: now, derivations: derivations)), isTrue);
      expect(derivations, isEmpty);
    });

    test('key derivation settings that would cost too much are not tried', () async {
      final record = _record(store);
      final tag = (record['auth'] as Map).values.single as Map;
      (tag['kdf'] as Map)['memory'] = 64 * 1024 * 1024;
      _save(store, record);
      final derivations = <QuickUnlockKdfParams>[];
      await expectRefused(restart(), auth: _auth(derivations: derivations));
      expect(derivations, isEmpty);
    });

    test('two users who both used it can each write after a restart', () async {
      expect(await backend.write('both', {'u1': 1, 'u2': 2}, auth: _auth(user: 'u2', password: 2)), isTrue);
      expect(await restart().write('one', {'u1': 1}, auth: _auth()), isTrue);
      expect(await restart().write('two', {'u2': 2}, auth: _auth(user: 'u2', password: 2)), isTrue);
    });
  });

  test('a record swapped while the app runs is ignored and replaced by the genuine one', () async {
    await backend.enrol();
    await backend.write('first', {'u1': 1}, auth: _auth());
    final genuine = _record(store)['publicKey'];
    backend.lock();

    final attacker = await X25519().newKeyPair();
    final record = _record(store);
    record['publicKey'] = _b64((await attacker.extractPublicKey()).bytes);
    _save(store, record);

    expect(await backend.write('second', {'u1': 1}, auth: _auth()), isTrue);
    expect(_record(store)['publicKey'], genuine);
    await expectLater(_decryptWith(attacker, store.record!), throwsA(isA<SecretBoxAuthenticationError>()));
    expect(await backend.read(), 'second');
  });

  test('a record removed while the app runs is not brought back', () async {
    await backend.enrol();
    await backend.write('first', {}, auth: _auth());
    store.record = null;
    expect(await backend.write('second', {}, auth: _auth()), isFalse);
    expect(backend.lastWriteFailure, QuickUnlockReason.notEnrolled);
    expect(store.record, isNull);
  });

  test('an enrolment made by another tab is adopted when its tag is valid', () async {
    await backend.enrol();
    await backend.write('first', {'u1': 1}, auth: _auth());

    final otherTab = WrappedBlobBackend(releaser: releaser, store: store, stage: 'dev');
    await otherTab.enrol();
    await otherTab.write('from the other tab', {'u1': 1}, auth: _auth());
    final theirs = _record(store)['publicKey'];

    expect(await backend.read(), 'from the other tab', reason: 'with its own release, not the old key');
    expect(await backend.write('second', {'u1': 1}, auth: _auth()), isTrue);
    expect(_record(store)['publicKey'], theirs);
  });

  group('a version 1 record', () {
    setUp(() async {
      await backend.enrol();
      await backend.write('old', {'u1': 123});
      final record = _record(store)
        ..['v'] = 1
        ..remove('auth');
      _save(store, record);
      backend = WrappedBlobBackend(releaser: releaser, store: store, stage: 'dev');
    });

    test('counts as not enrolled and is removed with its credential', () async {
      expect(await backend.isEnrolled(), isFalse);
      expect(await backend.write('secret', {'u1': 1}, auth: _auth()), isFalse);
      expect(backend.lastWriteFailure, QuickUnlockReason.notEnrolled);
      expect(await backend.storedExpiryFor('u1'), isNull);
      await pumpEventQueue();
      expect(store.record, isNull);
      expect(releaser.forgotten, [
        {'credentialId': 'fake-1'},
      ]);
      expect(releaser.releaseCount, 0);
    });

    test('is replaced by an enrolment, which the removal leaves alone', () async {
      final checked = backend.isEnrolled();
      await backend.enrol();
      expect(await checked, isFalse);
      await pumpEventQueue();
      expect(await backend.isEnrolled(), isTrue);
      expect(await backend.write('new', {'u1': 1}, auth: _auth()), isTrue);
      expect(await backend.read(), 'new');
    });
  });
}
