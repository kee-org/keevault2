import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/locked_vault_file.dart';
import 'package:keevault/vault_file.dart';
import 'package:keevault/vault_repair/entry_repair.dart';
import 'package:keevault/vault_repair/kprpc_empty_fields_repair.dart';
import 'package:keevault/vault_repair/vault_repairs.dart';

import 'repair_fixtures.dart';

class _ThrowingRepair implements EntryRepair {
  int calls = 0;
  @override
  String get id => 'always-throws';
  @override
  @override
  bool needsRepair(KdbxEntry entry) => true;
  @override
  void repair(KdbxEntry entry) {
    calls++;
    throw StateError('secret-looking detail that must not be logged');
  }
}

void main() {
  late List<EntryRepair> original;
  setUp(() async {
    original = VaultRepairs.entryRepairs;
    VaultRepairs.entryRepairs = [KprpcEmptyFieldsRepair()];
  });
  tearDown(() => VaultRepairs.entryRepairs = original);

  test('repairs every broken entry once and reports counts per id', () async {
    final file = newVault();
    addEntry(file, json: brokenJson, userName: 'alice', password: 'secret');
    addEntry(file, json: brokenJson, password: 'secret');
    addEntry(file, json: healthyJson, userName: 'bob', password: 'secret');
    addEntry(file, userName: 'no config');

    final report = (await VaultRepairs.run(file));

    expect(report.repaired, {'kprpc-empty-fields': 2});
    expect(report.failed, isEmpty);
  });

  test('running twice repairs once', () async {
    final file = newVault();
    addEntry(file, json: brokenJson, userName: 'alice', password: 'secret');
    expect((await VaultRepairs.run(file)).repaired, {'kprpc-empty-fields': 1});
    final second = (await VaultRepairs.run(file));
    expect(second.isEmpty, isTrue);
  });

  test('walks the recycle bin and groups, but not history entries', () async {
    final file = newVault();
    final group = KdbxGroup.create(ctx: file.ctx, parent: file.body.rootGroup, name: 'Group');
    file.body.rootGroup.addGroup(group);
    final inGroup = KdbxEntry.create(file, group)..setCustomData('KPRPC JSON', brokenJson);
    inGroup.setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('secret'));
    group.addEntry(inGroup);
    final oldVersion = KdbxEntry.create(file, file.body.rootGroup)..setCustomData('KPRPC JSON', brokenJson);
    oldVersion.setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('secret'));
    file.body.rootGroup.addEntry(oldVersion);
    expect((await VaultRepairs.run(file)).repaired, {'kprpc-empty-fields': 2});

    // A history entry of a broken entry is not a current entry and is never repaired.
    final historic = KdbxEntry.create(file, file.body.rootGroup)..setCustomData('KPRPC JSON', brokenJson);
    historic.setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('old'));
    final current = addEntry(file, userName: 'x');
    current.history.add(historic);
    expect((await VaultRepairs.run(file)).isEmpty, isTrue);
    expect(historic.getCustomData('KPRPC JSON'), brokenJson);
  });

  test('a configuration with exactly one of the two fields is left alone', () async {
    final file = newVault();
    final userNameOnly =
        '{"version":2,"matcherConfigs":[{"matcherType":"Url"}],"fields":['
        '{"uuid":"AAAAAAAAAAAAAAAAAAAAAA==","valuePath":"UserName","type":"Text","matcherConfigs":[]}]}';
    final entry = addEntry(file, json: userNameOnly, userName: 'alice', password: 'secret');

    expect((await VaultRepairs.run(file)).isEmpty, isTrue);
    expect(entry.getCustomData('KPRPC JSON'), userNameOnly);
    expect(entry.history, isEmpty);
  });

  test('an exception in one repair on one entry is logged and does not stop the others', () async {
    final throwing = _ThrowingRepair();
    VaultRepairs.entryRepairs = [throwing, KprpcEmptyFieldsRepair()];
    final file = newVault();
    final entry = addEntry(file, json: brokenJson, userName: 'alice', password: 'secret');
    addEntry(file, json: brokenJson, userName: 'bob', password: 'secret');

    final report = (await VaultRepairs.run(file));

    expect(throwing.calls, 2);
    expect(report.failed, {'always-throws': 2});
    expect(report.repaired, {'kprpc-empty-fields': 2});
    expect((entry.browserSettings.fields ?? []).map((f) => f.valuePath), ['UserName', 'Password']);
  });

  test('prepareAfterRead repairs and reports whether the format was upgraded', () async {
    final file = newVault();
    addEntry(file, json: brokenJson, userName: 'alice', password: 'secret');
    expect(await file.prepareAfterRead(), isFalse, reason: 'a current format is not upgraded');
    expect((await VaultRepairs.run(file)).isEmpty, isTrue, reason: 'the repair already ran');
  });

  test('reading a vault through the app path repairs it and leaves it clean', () async {
    final file = newVault(header: aesHeader());
    addEntry(file, json: brokenJson, userName: 'alice', password: 'secret');
    final bytes = await file.save();
    final credentials = Credentials(ProtectedValue.fromString('test password'));
    final locked = LockedVaultFile(bytes, DateTime.fromMillisecondsSinceEpoch(0), credentials, null, null);

    final local = await LocalVaultFile.unlock(locked);

    final entry = local.files.current.body.rootGroup.entries.values.single;
    expect((entry.browserSettings.fields ?? []).map((f) => f.valuePath), ['UserName', 'Password']);
    expect(local.files.current.isDirty, isFalse);
    expect(local.files.hasPendingChanges, isFalse);
  });

  test('the remote copy is repaired when it is read for a merge', () async {
    final file = newVault(header: aesHeader());
    addEntry(file, json: brokenJson, userName: 'alice', password: 'secret');
    final bytes = await file.save();
    final credentials = Credentials(ProtectedValue.fromString('test password'));
    final remote = await RemoteVaultFile.unlock(
      LockedVaultFile(bytes, DateTime.fromMillisecondsSinceEpoch(0), credentials, null, null),
    );
    final entry = remote.kdbx.body.rootGroup.entries.values.single;
    expect((entry.browserSettings.fields ?? []).length, 2);
    expect(remote.kdbx.isDirty, isFalse);
  });
}
