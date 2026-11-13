import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/storage/vault_storage.dart';

Uint8List _bytes(List<int> v) => Uint8List.fromList(v);

/// Behaviour that every [VaultStorage] must share, so that the repository works identically on all platforms.
void runVaultStorageContract(Future<VaultStorage> Function() create) {
  late VaultStorage storage;
  setUp(() async {
    storage = await create();
  });

  test('missing key', () async {
    expect(await storage.read('u1/current.kdbx'), isNull);
    expect(await storage.lastModified('u1/current.kdbx'), isNull);
    expect(await storage.exists('u1/current.kdbx'), isFalse);
  });

  test('write then read round-trips bytes and reports a recent modified time', () async {
    final before = DateTime.now().subtract(const Duration(seconds: 2));
    final data = _bytes(List.generate(5000, (i) => i % 256));
    final modified = await storage.write('u1/current.kdbx', data);
    final stored = await storage.read('u1/current.kdbx');
    expect(stored, isNotNull);
    expect(stored!.bytes, data);
    expect(modified.isAfter(before), isTrue);
    expect(modified.isBefore(DateTime.now().add(const Duration(seconds: 2))), isTrue);
    // File systems may have coarser resolution than the value returned from write
    expect((stored.lastModified.difference(modified)).abs() < const Duration(seconds: 2), isTrue);
    expect(await storage.exists('u1/current.kdbx'), isTrue);
    expect(await storage.lastModified('u1/current.kdbx'), isNotNull);
  });

  test('write replaces existing content, including with a shorter value', () async {
    await storage.write('u1/current.kdbx', _bytes([1, 2, 3, 4, 5]));
    await storage.write('u1/current.kdbx', _bytes([9]));
    expect((await storage.read('u1/current.kdbx'))!.bytes, [9]);
  });

  test('empty values can be stored', () async {
    await storage.write('u1/current.kdbx', _bytes([]));
    expect((await storage.read('u1/current.kdbx'))!.bytes, isEmpty);
    expect(await storage.exists('u1/current.kdbx'), isTrue);
  });

  test('later writes have a modified time that is not earlier', () async {
    final first = await storage.write('u1/current.kdbx', _bytes([1]));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final second = await storage.write('u1/current.kdbx', _bytes([2]));
    expect(second.isBefore(first), isFalse);
  });

  test('delete removes the key and tolerates a missing key', () async {
    await storage.write('u1/staged.kdbx', _bytes([1]));
    await storage.delete('u1/staged.kdbx');
    expect(await storage.exists('u1/staged.kdbx'), isFalse);
    await storage.delete('u1/staged.kdbx');
    await storage.delete('never/existed.kdbx');
  });

  test('copy duplicates content and leaves the source', () async {
    await storage.write('u1/current.kdbx', _bytes([1, 2, 3]));
    await storage.copy('u1/current.kdbx', 'u1/backup-1.kdbx');
    expect((await storage.read('u1/backup-1.kdbx'))!.bytes, [1, 2, 3]);
    expect((await storage.read('u1/current.kdbx'))!.bytes, [1, 2, 3]);
  });

  test('copy overwrites an existing destination', () async {
    await storage.write('u1/current.kdbx', _bytes([1, 2, 3]));
    await storage.write('u1/backup-1.kdbx', _bytes([7, 7, 7, 7]));
    await storage.copy('u1/current.kdbx', 'u1/backup-1.kdbx');
    expect((await storage.read('u1/backup-1.kdbx'))!.bytes, [1, 2, 3]);
  });

  test('copy of a missing source fails and does not create the destination', () async {
    await expectLater(storage.copy('u1/current.kdbx', 'u1/backup-1.kdbx'), throwsA(anything));
    expect(await storage.exists('u1/backup-1.kdbx'), isFalse);
  });

  test('keys are isolated by user folder', () async {
    await storage.write('u1/current.kdbx', _bytes([1]));
    await storage.write('u2/current.kdbx', _bytes([2]));
    await storage.write('local_user/current.kdbx', _bytes([3]));
    expect((await storage.read('u1/current.kdbx'))!.bytes, [1]);
    expect((await storage.read('u2/current.kdbx'))!.bytes, [2]);
    expect((await storage.read('local_user/current.kdbx'))!.bytes, [3]);
  });

  test('list returns sorted keys with the prefix only', () async {
    await storage.write('u1/current.kdbx', _bytes([1]));
    await storage.write('u1/backup-200.kdbx', _bytes([1]));
    await storage.write('u1/backup-100.kdbx', _bytes([1]));
    await storage.write('u2/backup-300.kdbx', _bytes([1]));
    expect(await storage.list('u1/backup-'), ['u1/backup-100.kdbx', 'u1/backup-200.kdbx']);
    expect(await storage.list('u1/'), ['u1/backup-100.kdbx', 'u1/backup-200.kdbx', 'u1/current.kdbx']);
    expect(await storage.list('u3/'), isEmpty);
    expect(await storage.list('u1/zzz'), isEmpty);
  });

  test('invalid keys are rejected', () async {
    for (final key in ['', '/abs/current.kdbx', '../x', 'a/../b', 'a//b', 'a\\b', 'a/./b']) {
      await expectLater(storage.write(key, _bytes([1])), throwsA(isA<ArgumentError>()), reason: key);
      await expectLater(storage.read(key), throwsA(isA<ArgumentError>()), reason: key);
    }
  });
}
