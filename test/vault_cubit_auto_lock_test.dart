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
import 'package:keevault/kdf_cache.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/locked_vault_file.dart';
import 'package:keevault/password_mismatch_recovery_situation.dart';
import 'package:keevault/remote_vault_repository.dart';
import 'package:keevault/storage/vault_storage.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/vault_backend/user.dart';
import 'package:keevault/vault_file.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemoryStorage implements VaultStorage {
  final Map<String, StoredBytes> files = {};
  bool failWrites = false;

  @override
  Future<StoredBytes?> read(String key) async => files[key];
  @override
  Future<DateTime?> lastModified(String key) async => files[key]?.lastModified;
  @override
  Future<DateTime> write(String key, Uint8List bytes) async {
    if (failWrites) throw Exception('disk full');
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
    super.autocomplete, {
    super.onVaultSaved,
  });
  void setState(VaultState s) => emit(s);
}

void main() {
  late _MemoryStorage storage;
  late EntryCubit entryCubit;
  late _TestVaultCubit cubit;
  late KdbxFile file;
  late KdbxEntry existing;
  var savedCallbacks = 0;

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

  setUp(() async {
    await CurrentStrings.load(const Locale('en'));
    SharedPreferences.setMockInitialValues({});
    await Settings.init(cacheProvider: SharePreferenceCache());
    storage = _MemoryStorage();
    savedCallbacks = 0;
    entryCubit = EntryCubit();
    final accountCubit = AccountCubit(_FakeUserRepo());
    // AES-KDF so the test needs no native Argon2 library
    file = KdbxFormat(
      null,
      null,
    ).create(Credentials(ProtectedValue.fromString('pw')), 'auto lock test', header: KdbxHeader.createV3());
    existing = KdbxEntry.create(file, file.body.rootGroup)..setString(KdbxKeyCommon.TITLE, PlainValue('before'));
    file.body.rootGroup.addEntry(existing);
    cubit = _TestVaultCubit(
      _FakeUserRepo(),
      QuickUnlocker(),
      _FakeRemoteRepo(),
      LocalVaultRepository(QuickUnlocker(), storage: storage),
      entryCubit,
      () => false,
      GeneratorProfilesCubit(),
      accountCubit,
      AutocompleteCubit(),
      onVaultSaved: () => savedCallbacks++,
    );
    // Start from a saved state so only the test's own edits are unsaved
    file.onSaved();
  });

  Future<KdbxFile> savedFile() async {
    final saved = storage.files['local_user/current.kdbx']!;
    return await KdbxFormat(null, null).read(saved.bytes, Credentials(ProtectedValue.fromString('pw')));
  }

  test('a clean vault just locks, and secrets are cleared', () async {
    cubit.setState(VaultLoaded(vaultFor(file)));
    KeeVaultKdfCache().putItemByKey('k', Uint8List.fromList([1]));
    expect(await cubit.autoLock(), isTrue);
    expect(cubit.state, isA<VaultLocalFileCredentialsRequired>());
    expect(storage.files, isEmpty);
    expect(KeeVaultKdfCache().getItemByKey('k'), isNull);
  });

  test('unsaved vault changes are saved locally before locking', () async {
    existing.setString(KdbxKeyCommon.TITLE, PlainValue('after'));
    expect(file.isDirty, isTrue);
    cubit.setState(VaultLoaded(vaultFor(file)));
    expect(await cubit.autoLock(), isTrue);
    expect(cubit.state, isA<VaultLocalFileCredentialsRequired>());
    final titles = (await savedFile()).body.rootGroup.entries.values.map(
      (e) => e.getString(KdbxKeyCommon.TITLE)!.getText(),
    );
    expect(titles, ['after']);
  });

  test('the auto-lock\'s own save does not count as activity, so it cannot restart the idle timer', () async {
    existing.setString(KdbxKeyCommon.TITLE, PlainValue('after'));
    cubit.setState(VaultLoaded(vaultFor(file)));
    expect(await cubit.autoLock(), isTrue);
    expect(savedCallbacks, 0);
  });

  test('any other save counts as activity', () async {
    existing.setString(KdbxKeyCommon.TITLE, PlainValue('after'));
    cubit.setState(VaultLoaded(vaultFor(file)));
    await cubit.save(null);
    expect(savedCallbacks, 1);
  });

  test('a save that fails does not count as activity', () async {
    existing.setString(KdbxKeyCommon.TITLE, PlainValue('after'));
    cubit.setState(VaultLoaded(vaultFor(file)));
    storage.failWrites = true;
    await expectLater(cubit.save(null), throwsException);
    expect(savedCallbacks, 0);
  });

  test('an entry open for editing with changes is committed, saved and then the vault locks', () async {
    cubit.setState(VaultLoaded(vaultFor(file)));
    entryCubit.startEditing(existing);
    entryCubit.updateField(KdbxKeyCommon.TITLE, null, value: PlainValue('edited in the editor'));
    final editing = (entryCubit.state as EntryLoaded).entry;
    expect(editing.isDirty, isTrue);
    expect(await cubit.autoLock(), isTrue);
    expect(entryCubit.state, isA<EntryInitial>());
    final titles = (await savedFile()).body.rootGroup.entries.values.map(
      (e) => e.getString(KdbxKeyCommon.TITLE)!.getText(),
    );
    expect(titles, ['edited in the editor']);
  });

  test('a new entry that is open and changed is added and saved', () async {
    cubit.setState(VaultLoaded(vaultFor(file)));
    entryCubit.startCreating(file);
    entryCubit.updateField(KdbxKeyCommon.TITLE, null, value: PlainValue('brand new'));
    expect(await cubit.autoLock(), isTrue);
    final titles = (await savedFile()).body.rootGroup.entries.values
        .map((e) => e.getString(KdbxKeyCommon.TITLE)!.getText())
        .toSet();
    expect(titles, {'before', 'brand new'});
  });

  test('an open entry without changes is simply closed', () async {
    cubit.setState(VaultLoaded(vaultFor(file)));
    entryCubit.startEditing(existing);
    expect(await cubit.autoLock(), isTrue);
    expect(entryCubit.state, isA<EntryInitial>());
    expect(storage.files, isEmpty);
  });

  test('if the local save fails the vault stays open, an error is shown and a later attempt can succeed', () async {
    existing.setString(KdbxKeyCommon.TITLE, PlainValue('after'));
    cubit.setState(VaultLoaded(vaultFor(file)));
    storage.failWrites = true;
    expect(await cubit.autoLock(), isFalse);
    expect(cubit.state, isA<VaultBackgroundError>());
    expect((cubit.state as VaultBackgroundError).vault.files.current.isDirty, isTrue);
    storage.failWrites = false;
    expect(await cubit.autoLock(), isTrue);
    expect(cubit.state, isA<VaultLocalFileCredentialsRequired>());
    expect(storage.files.containsKey('local_user/current.kdbx'), isTrue);
  });

  test('a save already in progress defers the lock', () async {
    cubit.setState(VaultSaving(vaultFor(file), true, false));
    expect(await cubit.autoLock(), isFalse);
    expect(cubit.state, isA<VaultSaving>());
  });

  test('a vault waiting for the password to refresh is locked rather than deferred', () async {
    cubit.setState(
      VaultRefreshCredentialsRequired(vaultFor(file), 'no message', false, PasswordMismatchRecoverySituation.none),
    );
    expect(await cubit.autoLock(), isTrue);
    expect(cubit.state, isA<VaultLocalFileCredentialsRequired>());
  });

  test('a vault waiting for the password to upload saves new changes locally and locks', () async {
    existing.setString(KdbxKeyCommon.TITLE, PlainValue('after'));
    cubit.setState(VaultUploadCredentialsRequired(vaultFor(file), false, PasswordMismatchRecoverySituation.none));
    expect(await cubit.autoLock(), isTrue);
    expect(cubit.state, isA<VaultLocalFileCredentialsRequired>());
    final titles = (await savedFile()).body.rootGroup.entries.values.map(
      (e) => e.getString(KdbxKeyCommon.TITLE)!.getText(),
    );
    expect(titles, ['after']);
  });

  test('when nothing is unlocked there is nothing to do', () async {
    cubit.setState(const VaultLocalFileCredentialsRequired('locked', false));
    expect(await cubit.autoLock(), isTrue);
  });

  group('closing the vault forgets the entry open in the editor', () {
    KdbxFile otherVault() {
      final other = KdbxFormat(
        null,
        null,
      ).create(Credentials(ProtectedValue.fromString('other')), 'another account', header: KdbxHeader.createV3());
      other.onSaved();
      return other;
    }

    final closes = <String, Future<void> Function(VaultCubit)>{
      'lock': (c) async => c.lock(),
      'sign out': (c) async => c.signout(),
      'remove': (c) => c.removeVault(User()),
    };
    for (final MapEntry(key: name, value: close) in closes.entries) {
      test('$name: an edited entry is discarded and not carried into the next vault', () async {
        cubit.setState(VaultLoaded(vaultFor(file)));
        entryCubit.startEditing(existing);
        entryCubit.updateField(KdbxKeyCommon.TITLE, null, value: PlainValue('edited then discarded'));
        expect(cubit.hasUnsavedChanges, isTrue);
        await close(cubit);
        expect(entryCubit.state, isA<EntryInitial>());
        // Another account's vault is opened next
        cubit.setState(VaultLoaded(vaultFor(otherVault())));
        expect(entryCubit.state, isA<EntryInitial>());
        expect(cubit.hasUnsavedChanges, isFalse);
        expect(existing.getString(KdbxKeyCommon.TITLE)!.getText(), 'before');
      });

      test('$name: a new entry being created is discarded', () async {
        cubit.setState(VaultLoaded(vaultFor(file)));
        entryCubit.startCreating(file);
        entryCubit.updateField(KdbxKeyCommon.TITLE, null, value: PlainValue('never added'));
        await close(cubit);
        expect(entryCubit.state, isA<EntryInitial>());
        expect(file.body.rootGroup.getAllEntries().length, 1);
      });
    }

    test('unlocking the same vault again does not bring back edits that locking discarded', () async {
      cubit.setState(VaultLoaded(vaultFor(file)));
      entryCubit.startEditing(existing);
      entryCubit.updateField(KdbxKeyCommon.TITLE, null, value: PlainValue('edited then discarded'));
      cubit.lock();
      cubit.setState(VaultLoaded(vaultFor(file)));
      expect(entryCubit.state, isA<EntryInitial>());
      expect(cubit.hasUnsavedChanges, isFalse);
    });

    test('the auto-lock still keeps the changes, as it commits them before it closes the vault', () async {
      cubit.setState(VaultLoaded(vaultFor(file)));
      entryCubit.startEditing(existing);
      entryCubit.updateField(KdbxKeyCommon.TITLE, null, value: PlainValue('kept'));
      expect(await cubit.autoLock(), isTrue);
      expect(entryCubit.state, isA<EntryInitial>());
      expect(existing.getString(KdbxKeyCommon.TITLE)!.getText(), 'kept');
    });
  });
}
