import 'dart:typed_data';
import 'dart:ui' show Locale;

import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/autocomplete_cubit.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/generator_profiles_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/kdbx_builder.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/locked_vault_file.dart';
import 'package:keevault/remote_vault_repository.dart';
import 'package:keevault/storage/vault_storage.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/vault_file.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemoryStorage implements VaultStorage {
  final Map<String, StoredBytes> files = {};

  @override
  Future<StoredBytes?> read(String key) async => files[key];
  @override
  Future<DateTime?> lastModified(String key) async => files[key]?.lastModified;
  @override
  Future<DateTime> write(String key, Uint8List bytes) async {
    final modified = DateTime.now();
    files[key] = StoredBytes(Uint8List.fromList(bytes), modified);
    return modified;
  }

  @override
  Future<bool> exists(String key) async => files.containsKey(key);
  @override
  Future<void> delete(String key) async => files.remove(key);
  @override
  Future<void> copy(String fromKey, String toKey) async => files[toKey] = files[fromKey]!;
  @override
  Future<List<String>> list(String prefix) async => files.keys.where((k) => k.startsWith(prefix)).toList();
}

class _FakeUserRepo implements UserRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRemoteRepo implements RemoteVaultRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A built file whose body cannot be read, so importing it fails with an [Exception].
class _UnreadableKdbxFile implements KdbxFile {
  @override
  KdbxBody get body => throw Exception('unreadable');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestVaultCubit extends VaultCubit {
  _TestVaultCubit(
    super.userRepo,
    super.qu,
    super.remote,
    super.local,
    super.entry,
    super.isAutofilling,
    super.gen,
    super.account,
    super.autocomplete,
  );
}

void main() {
  late _TestVaultCubit cubit;
  late KdbxFile file;

  LocalVaultFile vaultFor(KdbxFile f) => LocalVaultFile(
    VaultFileVersions(
      current: f,
      remoteMergeTargetLocked: LockedVaultFile(Uint8List(0), DateTime.now(), f.credentials, null, null),
    ),
    DateTime.now(),
    DateTime.now(),
    f.body.rootGroup.uuid.uuid,
    null,
    null,
  );

  KdbxFile builtFile(String title) {
    final built = KdbxFormat(null, null).create(Credentials(ProtectedValue.fromString('x')), 'built');
    final entry = KdbxEntry.create(built, built.body.rootGroup)..setString(KdbxKeyCommon.TITLE, PlainValue(title));
    built.body.rootGroup.addEntry(entry);
    return built;
  }

  setUp(() async {
    await CurrentStrings.load(const Locale('en'));
    SharedPreferences.setMockInitialValues({});
    await Settings.init(cacheProvider: SharePreferenceCache());
    // AES-KDF so the test needs no native Argon2 library
    file = KdbxFormat(
      null,
      null,
    ).create(Credentials(ProtectedValue.fromString('pw')), 'import external test', header: KdbxHeader.createV3());
    file.body.rootGroup.addEntry(
      KdbxEntry.create(file, file.body.rootGroup)..setString(KdbxKeyCommon.TITLE, PlainValue('before')),
    );
    cubit = _TestVaultCubit(
      _FakeUserRepo(),
      QuickUnlocker(),
      _FakeRemoteRepo(),
      LocalVaultRepository(QuickUnlocker(), storage: _MemoryStorage()),
      EntryCubit(),
      () => false,
      GeneratorProfilesCubit(),
      AccountCubit(_FakeUserRepo()),
      AutocompleteCubit(),
    );
    // Start from a saved state so only the import's own changes are unsaved
    file.onSaved();
  });

  test('success emits importing then imported, and adds the entries under a new group', () async {
    final destination = vaultFor(file);
    final states = expectLater(
      cubit.stream,
      emitsInOrder([
        isA<VaultImporting>(),
        isA<VaultImported>()
            .having((s) => s.vault, 'vault', same(destination))
            .having((s) => s.manual, 'manual', isTrue)
            .having((s) => s.fromPlaintext, 'fromPlaintext', isTrue),
      ]),
    );

    await cubit.importExternal(destination, builtFile('from csv'), groupName: 'Imported from CSV');
    await states;

    final root = file.body.rootGroup;
    expect(root.entries.values.map((e) => e.getString(KdbxKeyCommon.TITLE)!.getText()), ['before']);
    final imported = root.groups.values.where((g) => g.name.get() == 'Imported from CSV');
    expect(imported, hasLength(1));
    expect(imported.single.entries.values.map((e) => e.getString(KdbxKeyCommon.TITLE)!.getText()), ['from csv']);
    expect(file.isDirty, isTrue);
  });

  // KeePass and Kee Vault 1 give an entry the UUID of the history item it is restored from, so each history item must
  // have the UUID that the entry has in the vault, not the one it had in the file that was imported.
  test('the password history of an imported entry has the entry\'s UUID in the vault', () async {
    final built = ImportBatchToKdbx.build(
      ImportBatch(
        ImportFormatId.csv,
        items: [
          ImportedItem(
            title: 'with history',
            password: 'now',
            passwordHistory: [
              ImportedPasswordHistory('old2', time: DateTime.utc(2019)),
              ImportedPasswordHistory('old1', time: DateTime.utc(2018)),
            ],
          ),
        ],
      ),
      destinationMeta: file.body.meta,
      sourceName: 'Test source',
      sourceTag: 'Imported from Test',
    ).file;
    final source = built.body.rootGroup.getAllEntries().values.single;

    await cubit.importExternal(vaultFor(file), built, groupName: 'Imported from CSV');

    final entry = file.body.rootGroup.groups.values
        .singleWhere((g) => g.name.get() == 'Imported from CSV')
        .getAllEntries()
        .values
        .single;
    expect(entry.uuid, isNot(source.uuid));
    expect(entry.history.map((h) => h.getString(KdbxKeyCommon.PASSWORD)?.getText()), ['old1', 'old2']);
    expect(entry.history.map((h) => h.uuid), everyElement(entry.uuid));
  });

  test('an exception re-emits loaded and rethrows', () async {
    final destination = vaultFor(file);
    final states = expectLater(
      cubit.stream,
      emitsInOrder([isA<VaultImporting>(), isA<VaultLoaded>().having((s) => s.vault, 'vault', same(destination))]),
    );

    await expectLater(
      cubit.importExternal(destination, _UnreadableKdbxFile(), groupName: 'Imported from CSV'),
      throwsA(isA<Exception>()),
    );
    await states;
    expect(cubit.state, isA<VaultLoaded>());
    expect(file.body.rootGroup.groups.values.where((g) => g.name.get() == 'Imported from CSV'), isEmpty);
  });
}
