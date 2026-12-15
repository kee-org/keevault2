import 'dart:typed_data';
import 'dart:ui' show Locale;

import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/autocomplete_cubit.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/generator_profiles_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/remote_vault_repository.dart';
import 'package:keevault/storage/vault_storage.dart';
import 'package:keevault/user_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

// manageLocalFreeFileImport: once the free (local only) vault has been imported into an account vault, its file is kept
// for 90 days and then deleted at the next startup or sign-in. The cubit is built as in
// test/vault_cubit_external_change_test.dart.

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

void main() {
  const freeKey = 'local_user/current.kdbx';
  const importedAtKey = 'user.current.freeImportedAt';
  late _MemoryStorage storage;
  late VaultCubit cubit;

  int secondsAgo(Duration d) => (DateTime.now().subtract(d).millisecondsSinceEpoch / 1000).floor();

  Future<void> setUpWith(Map<String, Object> prefs) async {
    await CurrentStrings.load(const Locale('en'));
    SharedPreferences.setMockInitialValues(prefs);
    await Settings.init(cacheProvider: SharePreferenceCache());
    storage = _MemoryStorage()..files[freeKey] = StoredBytes(Uint8List.fromList([1, 2, 3]), DateTime.now());
    cubit = VaultCubit(
      _FakeUserRepo(),
      QuickUnlocker(),
      _FakeRemoteRepo(),
      LocalVaultRepository(QuickUnlocker(), storage: storage),
      EntryCubit(),
      () => false,
      GeneratorProfilesCubit(),
      AccountCubit(_FakeUserRepo()),
      AutocompleteCubit(),
    );
  }

  test('a free vault that was never imported is kept and an import is required', () async {
    await setUpWith({});
    expect(await cubit.manageLocalFreeFileImport(true), isTrue);
    expect(storage.files, contains(freeKey));
  });

  test('an imported free vault is kept for 90 days', () async {
    await setUpWith({importedAtKey: secondsAgo(const Duration(days: 89))});
    expect(await cubit.manageLocalFreeFileImport(true), isFalse);
    expect(storage.files, contains(freeKey));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt(importedAtKey), isNotNull);
  });

  test('an imported free vault is deleted once 90 days have passed', () async {
    await setUpWith({importedAtKey: secondsAgo(const Duration(days: 91))});
    expect(await cubit.manageLocalFreeFileImport(true), isFalse);
    expect(storage.files, isNot(contains(freeKey)));
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt(importedAtKey), isNull);
  });

  test('a free vault imported years ago is deleted', () async {
    await setUpWith({importedAtKey: secondsAgo(const Duration(days: 365 * 2 + 30))});
    expect(await cubit.manageLocalFreeFileImport(true), isFalse);
    expect(storage.files, isNot(contains(freeKey)));
  });
}
