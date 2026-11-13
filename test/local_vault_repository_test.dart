import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/locked_vault_file.dart';
import 'package:keevault/storage/vault_storage.dart';
import 'package:keevault/vault_backend/user.dart';

class _MemoryStorage implements VaultStorage {
  final Map<String, StoredBytes> files = {};
  int clock = 1000;

  @override
  Future<StoredBytes?> read(String key) async => files[key];

  @override
  Future<DateTime?> lastModified(String key) async => files[key]?.lastModified;

  @override
  Future<DateTime> write(String key, Uint8List bytes) async {
    final modified = DateTime.fromMillisecondsSinceEpoch(clock++);
    files[key] = StoredBytes(Uint8List.fromList(bytes), modified);
    return modified;
  }

  @override
  Future<bool> exists(String key) async => files.containsKey(key);

  @override
  Future<void> delete(String key) async => files.remove(key);

  @override
  Future<void> copy(String fromKey, String toKey) async {
    await write(toKey, files[fromKey]!.bytes);
  }

  @override
  Future<List<String>> list(String prefix) async => files.keys.where((k) => k.startsWith(prefix)).toList()..sort();
}

void main() {
  late _MemoryStorage storage;
  late LocalVaultRepository repo;
  final user = User()..idB64url = 'user-1_a.';

  setUp(() {
    storage = _MemoryStorage();
    repo = LocalVaultRepository(QuickUnlocker(), storage: storage);
  });

  LockedVaultFile locked(List<int> bytes) =>
      LockedVaultFile(Uint8List.fromList(bytes), DateTime.fromMillisecondsSinceEpoch(0), null, null, null);

  test('account vault is created, found and removed with the established key layout', () async {
    await repo.create(user, locked([1, 2, 3]));
    expect(storage.files.keys, ['user-1_a./current.kdbx']);
    expect(await repo.localFreeExists(), isFalse);

    await repo.stageUpdate(user, locked([4]));
    expect(await repo.hasStagedUpdate(user), isTrue);
    expect(storage.files.keys, containsAll(['user-1_a./current.kdbx', 'user-1_a./staged.kdbx']));

    await repo.removeStagedUpdate(user);
    expect(await repo.hasStagedUpdate(user), isFalse);
    await repo.removeStagedUpdate(user);

    await repo.stageUpdate(user, locked([5]));
    await repo.remove(user);
    expect(storage.files, isEmpty);
  });

  test('free vault uses its own folder and can be removed', () async {
    storage.files['local_user/current.kdbx'] = StoredBytes(Uint8List.fromList([1]), DateTime.now());
    expect(await repo.localFreeExists(), isTrue);
    expect((await repo.loadFreeUserLocked())!.kdbxBytes, [1]);
    expect(await repo.removeFreeUser(), isTrue);
    expect(await repo.localFreeExists(), isFalse);
    expect(await repo.loadFreeUserLocked(), isNull);
  });

  test('empty files are treated as missing', () async {
    storage.files['local_user/current.kdbx'] = StoredBytes(Uint8List(0), DateTime.now());
    expect(await repo.loadFreeUserLocked(), isNull);
  });

  test('only the newest five merge backups are kept', () async {
    for (final ms in [100, 90, 1000, 20, 3000, 10, 5, 50000, 7]) {
      storage.files['user-1_a./backup-$ms.kdbx'] = StoredBytes(Uint8List(1), DateTime.now());
    }
    storage.files['user-1_a./current.kdbx'] = StoredBytes(Uint8List(1), DateTime.now());
    storage.files['other./backup-1.kdbx'] = StoredBytes(Uint8List(1), DateTime.now());
    await repo.pruneBackups(user);
    expect((await storage.list('user-1_a./backup-')).toSet(), {
      'user-1_a./backup-50000.kdbx',
      'user-1_a./backup-3000.kdbx',
      'user-1_a./backup-1000.kdbx',
      'user-1_a./backup-100.kdbx',
      'user-1_a./backup-90.kdbx',
    });
    expect(storage.files.containsKey('user-1_a./current.kdbx'), isTrue);
    expect(storage.files.containsKey('other./backup-1.kdbx'), isTrue);
  });
}
