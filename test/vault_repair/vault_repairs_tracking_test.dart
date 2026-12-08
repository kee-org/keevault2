import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/locked_vault_file.dart';
import 'package:keevault/storage/vault_storage.dart';
import 'package:keevault/vault_file.dart';
import 'package:keevault/vault_repair/entry_repair.dart';
import 'package:keevault/vault_repair/kprpc_empty_fields_repair.dart';
import 'package:keevault/vault_repair/vault_repairs.dart';
import 'package:keevault/vault_backend/user.dart';
import 'package:keevault/credentials/quick_unlocker.dart';

import 'repair_fixtures.dart';

void _sizeBandTests() {
  test('sizeBand puts every count in its band, at each boundary', () {
    final bands = {
      1: '1',
      2: '2-10',
      10: '2-10',
      11: '11-50',
      50: '11-50',
      51: '51-100',
      100: '51-100',
      101: '101-500',
      500: '101-500',
      501: '501+',
      100000: '501+',
    };
    bands.forEach((count, band) => expect(VaultRepairs.sizeBand(count), band, reason: 'count $count'));
  });

  test('a count of 0 has no band and is never sent', () {
    expect(() => VaultRepairs.sizeBand(0), throwsArgumentError);
  });
}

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

class _ThrowingRepair implements EntryRepair {
  @override
  String get id => 'always-throws';
  @override
  bool needsRepair(KdbxEntry entry) => true;
  @override
  void repair(KdbxEntry entry) => throw StateError('detail');
}

final _defaultTrack = VaultRepairs.track;

void main() {
  _sizeBandTests();

  late List<(String, String)> sent;
  late List<EntryRepair> originalRepairs;

  setUp(() {
    sent = [];
    originalRepairs = VaultRepairs.entryRepairs;
    VaultRepairs.entryRepairs = [KprpcEmptyFieldsRepair()];
    VaultRepairs.track = (action, name) => sent.add((action, name));
  });
  tearDown(() {
    VaultRepairs.entryRepairs = originalRepairs;
    VaultRepairs.track = _defaultTrack;
  });

  test('a run does not send anything: reads repair again and again', () async {
    final file = newVault();
    addEntry(file, json: brokenJson, userName: 'alice', password: 'secret');
    await VaultRepairs.run(file);
    expect(sent, isEmpty);
  });

  test('trackPersisted sends each repair once for a file, however often it is called', () async {
    final file = newVault();
    addEntry(file, json: brokenJson, userName: 'alice', password: 'secret');
    addEntry(file, json: brokenJson, userName: 'bob', password: 'secret');
    await VaultRepairs.run(file);

    VaultRepairs.trackPersisted(file);
    expect(sent, [('kprpc-empty-fields', 'repaired:2-10')]);

    VaultRepairs.trackPersisted(file);
    expect(sent, hasLength(1));
  });

  test('the reports of several runs on one file are added together', () async {
    final file = newVault();
    addEntry(file, json: brokenJson, userName: 'alice', password: 'secret');
    await VaultRepairs.run(file);
    await VaultRepairs.run(file); // nothing left to repair
    VaultRepairs.trackPersisted(file);
    expect(sent, [('kprpc-empty-fields', 'repaired:1')]);
  });

  test('a file that was never run sends nothing', () {
    VaultRepairs.trackPersisted(newVault());
    expect(sent, isEmpty);
  });

  test('failures are sent as failed', () async {
    VaultRepairs.entryRepairs = [_ThrowingRepair()];
    final file = newVault();
    addEntry(file, userName: 'alice', password: 'secret');
    addEntry(file, userName: 'bob', password: 'secret');
    await VaultRepairs.run(file);
    VaultRepairs.trackPersisted(file);
    expect(sent, [('always-throws', 'failed:2-10')]);
  });

  test('saving a local vault sends its repairs once, through LocalVaultRepository.save', () async {
    final file = newVault(header: aesHeader());
    addEntry(file, json: brokenJson, userName: 'alice', password: 'secret');
    final bytes = await file.save();
    final credentials = Credentials(ProtectedValue.fromString('test password'));
    final local = await LocalVaultFile.unlock(
      LockedVaultFile(bytes, DateTime.fromMillisecondsSinceEpoch(0), credentials, null, null),
    );
    expect(sent, isEmpty, reason: 'opening the vault sends nothing');

    final repo = LocalVaultRepository(QuickUnlocker(), storage: _MemoryStorage());
    final user = User()..idB64url = 'user-1_a.';
    final saved = await repo.save(user, local, (f) async => f);
    expect(sent, [('kprpc-empty-fields', 'repaired:1')]);

    // The file that was saved holds the repaired entry: saving it again sends nothing
    await repo.save(user, saved, (f) async => f);
    expect(sent, hasLength(1));
  });
}
