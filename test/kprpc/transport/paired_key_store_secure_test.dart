@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kprpc/session/paired_key_store.dart';
import 'package:keevault/kprpc/session/paired_key_store_secure.dart';

const _keyA = 'ad1020cf087afce0be9fc0e8d638deed54529f0b1dab1ec7581ef9f987ed30c2';
const _keyB = '00c29008c954253e482812332c1f5100f460aa00c29008c954253e482812332c';

final DateTime _now = DateTime.utc(2030, 6, 1);

PairedKey _key({
  String username = '7f0c2a3e-1d4b-4c8e-9a61-2b5f0e7d9c01',
  String keyHex = _keyA,
  DateTime? expiry,
  String clientName = 'Kee',
  String clientDescription = 'A browser addon',
  int securityLevel = 2,
}) => PairedKey(
  username: username,
  keyHex: keyHex,
  expiry: expiry ?? DateTime.utc(2031, 6, 1),
  clientName: clientName,
  clientDescription: clientDescription,
  securityLevel: securityLevel,
);

/// A secret file in memory. Each failure can be switched on, and each read and write can be made slow.
final class _FakeSecretFile implements KprpcSecretFile {
  _FakeSecretFile({this.content});

  String? content;
  Object? readError;
  Object? writeError;
  Future<void>? writeDelay;
  int writeCalls = 0;

  @override
  Future<String?> read() async {
    final error = readError;
    if (error != null) throw error;
    return content;
  }

  @override
  Future<void> write(String text) async {
    writeCalls++;
    final delay = writeDelay;
    if (delay != null) await delay;
    final error = writeError;
    if (error != null) throw error;
    content = text;
  }

  @override
  Future<void> delete() async {
    content = null;
  }

  /// The stored document, decoded.
  Map<String, dynamic>? get document => content == null ? null : jsonDecode(content!) as Map<String, dynamic>;
}

void main() {
  group('the stored document', () {
    test('keys survive an encode and decode, with UTC expiry and the security level', () {
      final original = [_key(), _key(username: 'second', keyHex: _keyB, securityLevel: 3)];
      final decoded = decodePairedKeys(encodePairedKeys(original));
      expect(decoded.skipped, 0);
      expect(decoded.keys.map((k) => k.username), ['7f0c2a3e-1d4b-4c8e-9a61-2b5f0e7d9c01', 'second']);
      expect(decoded.keys[0].keyHex, _keyA);
      expect(decoded.keys[0].expiry, DateTime.utc(2031, 6, 1));
      expect(decoded.keys[0].expiry.isUtc, isTrue);
      expect(decoded.keys[0].clientName, 'Kee');
      expect(decoded.keys[1].securityLevel, 3);
    });

    test('the document is version 1 with a keys list', () {
      final text = encodePairedKeys([_key()]);
      final json = jsonDecode(text) as Map<String, dynamic>;
      expect(json['version'], 1);
      expect((json['keys'] as List).single, {
        'username': '7f0c2a3e-1d4b-4c8e-9a61-2b5f0e7d9c01',
        'key': _keyA,
        'expiry': '2031-06-01T00:00:00.000Z',
        'clientName': 'Kee',
        'clientDescription': 'A browser addon',
        'securityLevel': 2,
      });
    });

    test('a document that is not JSON, or not version 1, is a FormatException', () {
      expect(() => decodePairedKeys('not json'), throwsFormatException);
      expect(() => decodePairedKeys('[]'), throwsFormatException);
      expect(() => decodePairedKeys('{"version":2,"keys":[]}'), throwsFormatException);
      expect(() => decodePairedKeys('{"version":1}'), throwsFormatException);
    });

    test('invalid entries are skipped and counted, and the valid ones are kept', () {
      final valid = jsonDecode(encodePairedKeys([_key()]))['keys'][0] as Map<String, dynamic>;
      final text = jsonEncode({
        'version': 1,
        'keys': [
          valid,
          {...valid, 'key': 'XYZ'},
          {...valid, 'expiry': '2031-06-01T00:00:00'},
          {...valid, 'securityLevel': 1},
          {...valid, 'username': ''},
          'not an object',
        ],
      });
      final decoded = decodePairedKeys(text);
      expect(decoded.keys, hasLength(1));
      expect(decoded.skipped, 5);
    });

    test('client-supplied names are clipped', () {
      final long = 'x' * 500;
      final decoded = decodePairedKeys(encodePairedKeys([_key(clientName: long, clientDescription: long)]));
      expect(decoded.keys.single.clientName, hasLength(200));
      expect(decoded.keys.single.clientDescription, hasLength(200));
    });
  });

  group('opening', () {
    test('no secret store gives a memory-only store that still works for the run', () async {
      final store = await SecurePairedKeyStore.open(file: null, now: () => _now);
      expect(store.isPersistent, isFalse);
      await store.write(_key());
      expect((await store.read('7f0c2a3e-1d4b-4c8e-9a61-2b5f0e7d9c01'))?.keyHex, _keyA);
    });

    test('a read that throws gives a memory-only store, and nothing is written to the store', () async {
      final file = _FakeSecretFile()..readError = StateError('no secret service');
      final store = await SecurePairedKeyStore.open(file: file, now: () => _now);
      expect(store.isPersistent, isFalse);
      await store.write(_key());
      expect(await store.list(), hasLength(1));
      expect(file.writeCalls, 0);
    });

    test('a read that never answers gives a memory-only store after the timeout', () async {
      final file = _NeverAnsweringSecretFile();
      final store = await SecurePairedKeyStore.open(
        file: file,
        now: () => _now,
        timeout: const Duration(milliseconds: 20),
      );
      expect(store.isPersistent, isFalse);
    });

    test('keys already in the store are loaded', () async {
      final file = _FakeSecretFile(content: encodePairedKeys([_key()]));
      final store = await SecurePairedKeyStore.open(file: file, now: () => _now);
      expect(store.isPersistent, isTrue);
      expect((await store.read('7f0c2a3e-1d4b-4c8e-9a61-2b5f0e7d9c01'))?.keyHex, _keyA);
    });

    test('corrupt content is treated as empty, and the next write replaces it', () async {
      final file = _FakeSecretFile(content: '{corrupt');
      final store = await SecurePairedKeyStore.open(file: file, now: () => _now);
      expect(store.isPersistent, isTrue);
      expect(await store.list(), isEmpty);
      await store.write(_key());
      expect(file.document!['keys'], hasLength(1));
    });
  });

  group('persistence', () {
    test('a write is stored, and a new store on the same file reads it back (a restart)', () async {
      final file = _FakeSecretFile();
      final first = await SecurePairedKeyStore.open(file: file, now: () => _now);
      await first.write(_key());
      expect(file.writeCalls, 1);

      final afterRestart = await SecurePairedKeyStore.open(file: file, now: () => _now);
      final key = await afterRestart.read('7f0c2a3e-1d4b-4c8e-9a61-2b5f0e7d9c01');
      expect(key?.keyHex, _keyA);
      expect(key?.clientName, 'Kee');
    });

    test('delete is stored', () async {
      final file = _FakeSecretFile();
      final store = await SecurePairedKeyStore.open(file: file, now: () => _now);
      await store.write(_key());
      await store.write(_key(username: 'other', keyHex: _keyB));
      await store.delete('7f0c2a3e-1d4b-4c8e-9a61-2b5f0e7d9c01');
      expect(file.document!['keys'], hasLength(1));
      expect((await SecurePairedKeyStore.open(file: file, now: () => _now)).list(), completion(hasLength(1)));
    });

    test('a failed write turns persistence off for the run and keeps the keys in memory', () async {
      final file = _FakeSecretFile()..writeError = StateError('keyring locked');
      final store = await SecurePairedKeyStore.open(file: file, now: () => _now);
      await store.write(_key());
      expect(store.isPersistent, isFalse);
      expect((await store.read('7f0c2a3e-1d4b-4c8e-9a61-2b5f0e7d9c01'))?.keyHex, _keyA);
      await store.write(_key(username: 'other', keyHex: _keyB));
      expect(file.writeCalls, 1, reason: 'no more writes once the store is off');
    });

    test('concurrent writes are applied one at a time, and the last state is stored', () async {
      final gate = Completer<void>();
      final file = _FakeSecretFile()..writeDelay = gate.future;
      final store = await SecurePairedKeyStore.open(file: file, now: () => _now);
      final writes = Future.wait([
        store.write(_key()),
        store.write(_key(username: 'b', keyHex: _keyB)),
        store.write(_key(username: 'c', keyHex: _keyB)),
      ]);
      gate.complete();
      await writes;
      final stored = (file.document!['keys'] as List).map((e) => (e as Map)['username']).toList();
      expect(stored, containsAll(['7f0c2a3e-1d4b-4c8e-9a61-2b5f0e7d9c01', 'b', 'c']));
    });
  });

  group('expiry', () {
    test('an expired key is pruned on read and removed from the stored document', () async {
      final file = _FakeSecretFile(content: encodePairedKeys([_key(expiry: DateTime.utc(2029, 1, 1))]));
      final store = await SecurePairedKeyStore.open(file: file, now: () => _now);
      expect(await store.read('7f0c2a3e-1d4b-4c8e-9a61-2b5f0e7d9c01'), isNull);
      expect(file.document!['keys'], isEmpty);
    });

    test('list prunes expired keys as well', () async {
      final file = _FakeSecretFile(
        content: encodePairedKeys([_key(expiry: DateTime.utc(2029, 1, 1)), _key(username: 'fresh', keyHex: _keyB)]),
      );
      final store = await SecurePairedKeyStore.open(file: file, now: () => _now);
      expect((await store.list()).map((k) => k.username), ['fresh']);
    });

    test('an expired key is pruned when the store is opened', () async {
      final file = _FakeSecretFile(content: encodePairedKeys([_key(expiry: DateTime.utc(2029, 1, 1))]));
      await SecurePairedKeyStore.open(file: file, now: () => _now);
      expect(file.document!['keys'], isEmpty);
    });
  });

  group('size limit', () {
    test('the document stays within the limit by dropping the keys nearest to expiry', () async {
      final file = _FakeSecretFile();
      final store = await SecurePairedKeyStore.open(file: file, now: () => _now);
      final longDescription = 'd' * 200;
      for (var i = 0; i < 12; i++) {
        await store.write(
          _key(
            username: 'client-$i-${'u' * 30}',
            keyHex: _keyB,
            clientDescription: longDescription,
            expiry: DateTime.utc(2031, 1, 1).add(Duration(days: i)),
          ),
        );
      }
      expect(utf8.encode(file.content!).length, lessThanOrEqualTo(kprpcSecureStoreMaxBytes));
      final remaining = await store.list();
      expect(remaining.length, lessThan(12));
      expect(remaining.map((k) => k.username), contains('client-11-${'u' * 30}'), reason: 'the newest expiry is kept');
      expect(
        remaining.map((k) => k.username),
        isNot(contains('client-0-${'u' * 30}')),
        reason: 'the earliest expiry is dropped first',
      );
    });
  });
}

/// A secret file whose read never completes, as a locked keyring that never answers would look.
final class _NeverAnsweringSecretFile implements KprpcSecretFile {
  @override
  Future<String?> read() => Completer<String?>().future;

  @override
  Future<void> write(String content) async {}

  @override
  Future<void> delete() async {}
}
