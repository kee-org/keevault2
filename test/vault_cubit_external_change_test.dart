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
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/locked_vault_file.dart';
import 'package:keevault/password_mismatch_recovery_situation.dart';
import 'package:keevault/remote_vault_repository.dart';
import 'package:keevault/storage/vault_storage.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/vault_file.dart';
import 'package:shared_preferences/shared_preferences.dart';

// applyExternalChange: the app-side entry point for the browser extension's writes (plan K1 step 5). It applies a change
// to the open vault and saves it as a user edit does, and it refuses when the vault is not open or is busy. The cubit
// is built as in test/vault_cubit_auto_lock_test.dart.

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
    file = KdbxFormat(
      null,
      null,
    ).create(Credentials(ProtectedValue.fromString('pw')), 'external change test', header: KdbxHeader.createV3());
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
    // Start from a saved state so only the test's own changes are unsaved
    file.onSaved();
  });

  Future<List<String>> savedTitles() async {
    final saved = storage.files['local_user/current.kdbx']!;
    final reopened = await KdbxFormat(null, null).read(saved.bytes, Credentials(ProtectedValue.fromString('pw')));
    return reopened.body.rootGroup.entries.values.map((e) => e.getString(KdbxKeyCommon.TITLE)!.getText()).toList();
  }

  test('a change from outside the app restarts the idle timer by saving, and a refused one does not', () async {
    cubit.setState(VaultLoaded(vaultFor(file)));
    await cubit.applyExternalChange<void>((f) {
      f.body.rootGroup.entries.values.single.setString(KdbxKeyCommon.TITLE, PlainValue('after'));
    });
    expect(savedCallbacks, 1);

    cubit.setState(const VaultInitial());
    await expectLater(cubit.applyExternalChange<void>((f) {}), throwsA(isA<VaultExternalChangeRefused>()));
    expect(savedCallbacks, 1);
  });

  test('applies the change to the open vault, saves it locally, and returns what the change returns', () async {
    cubit.setState(VaultLoaded(vaultFor(file)));
    final result = await cubit.applyExternalChange<String>((f) {
      f.body.rootGroup.entries.values.single.setString(KdbxKeyCommon.TITLE, PlainValue('after'));
      return 'the result';
    });
    expect(result, 'the result');
    expect(cubit.state, isA<VaultLoaded>());
    expect(cubit.state, isNot(isA<VaultSaving>()));
    expect(await savedTitles(), ['after']);
    expect(file.isDirty, isFalse);
  });

  test('a change that needs no save is not saved, and neither the state nor the idle timer changes', () async {
    cubit.setState(VaultLoaded(vaultFor(file)));
    final states = <VaultState>[];
    final subscription = cubit.stream.listen(states.add);
    final result = await cubit.applyExternalChange<bool>((f) => false, needsSave: (changed) => changed);
    await pumpEventQueue();
    await subscription.cancel();
    expect(result, isFalse);
    expect(storage.files, isEmpty);
    expect(savedCallbacks, 0);
    expect(states, isEmpty);
  });

  test('a change that needs a save is saved once', () async {
    cubit.setState(VaultLoaded(vaultFor(file)));
    await cubit.applyExternalChange<bool>((f) {
      f.body.rootGroup.entries.values.single.setString(KdbxKeyCommon.TITLE, PlainValue('after'));
      return true;
    }, needsSave: (changed) => changed);
    expect(await savedTitles(), ['after']);
    expect(savedCallbacks, 1);
  });

  test('a change that needs no save still saves what an earlier failed save left unsaved', () async {
    cubit.setState(VaultLoaded(vaultFor(file)));
    storage.failWrites = true;
    await expectLater(
      cubit.applyExternalChange<bool>((f) {
        f.body.rootGroup.entries.values.single.setString(KdbxKeyCommon.TITLE, PlainValue('after'));
        return true;
      }, needsSave: (changed) => changed),
      throwsA(isA<Exception>()),
    );
    storage.failWrites = false;
    await cubit.applyExternalChange<bool>((f) => false, needsSave: (changed) => changed);
    expect(await savedTitles(), ['after']);
    expect(file.isDirty, isFalse);
  });

  test('a new entry added by the change is saved', () async {
    cubit.setState(VaultLoaded(vaultFor(file)));
    await cubit.applyExternalChange<void>((f) {
      final added = KdbxEntry.create(f, f.body.rootGroup)..setString(KdbxKeyCommon.TITLE, PlainValue('added'));
      f.body.rootGroup.addEntry(added);
    });
    expect((await savedTitles()).toSet(), {'before', 'added'});
  });

  test('a change that throws is not saved, and the exception is passed on', () async {
    cubit.setState(VaultLoaded(vaultFor(file)));
    await expectLater(
      cubit.applyExternalChange<void>((f) {
        f.body.rootGroup.entries.values.single.setString(KdbxKeyCommon.TITLE, PlainValue('half done'));
        throw StateError('refused in the middle');
      }),
      throwsA(isA<StateError>()),
    );
    expect(storage.files, isEmpty);
    expect(cubit.state, isA<VaultLoaded>());
  });

  test('no vault loaded refuses the change without running it', () async {
    cubit.setState(const VaultLocalFileCredentialsRequired('locked', false));
    var ran = false;
    await expectLater(
      cubit.applyExternalChange<void>((f) => ran = true),
      throwsA(isA<VaultExternalChangeRefused>().having((e) => e.busy, 'busy', isFalse)),
    );
    expect(ran, isFalse);
  });

  for (final busy in <String, VaultState Function(LocalVaultFile v)>{
    'saving': (v) => VaultSaving(v, true, false),
    'uploading after a save': (v) => VaultReconcilingUpload(v, true, true),
    'refreshing': (v) => VaultRefreshing(v),
    'merging from the remote vault': (v) => VaultUpdatingLocalFromRemote(v),
    'changing the password': (v) => VaultChangingPassword(v, null),
  }.entries) {
    test('a busy vault (${busy.key}) refuses the change without running it', () async {
      final loaded = vaultFor(file);
      cubit.setState(busy.value(loaded));
      var ran = false;
      await expectLater(
        cubit.applyExternalChange<void>((f) => ran = true),
        throwsA(isA<VaultExternalChangeRefused>().having((e) => e.busy, 'busy', isTrue)),
      );
      expect(ran, isFalse);
      expect(cubit.isBusyForExternalChange, isTrue);
    });
  }

  for (final waiting in <String, VaultState Function(LocalVaultFile v)>{
    'refresh': (v) => VaultRefreshCredentialsRequired(v, 'why', false, _recovery),
    'upload': (v) => VaultUploadCredentialsRequired(v, false, _recovery),
  }.entries) {
    test('a vault whose ${waiting.key} waits for the password takes the change and saves it here', () async {
      cubit.setState(waiting.value(vaultFor(file)));
      expect(cubit.isBusyForExternalChange, isFalse);
      await cubit.applyExternalChange<void>(
        (f) => f.body.rootGroup.entries.values.single.setString(KdbxKeyCommon.TITLE, PlainValue('while waiting')),
      );
      expect(file.isDirty, isFalse);
      expect(storage.files, isNotEmpty);
    });
  }

  test('a save that fails leaves the vault loaded, not saving, and passes the error on', () async {
    cubit.setState(VaultLoaded(vaultFor(file)));
    storage.failWrites = true;
    await expectLater(
      cubit.applyExternalChange<void>(
        (f) => f.body.rootGroup.entries.values.single.setString(KdbxKeyCommon.TITLE, PlainValue('not saved')),
      ),
      throwsA(isA<Exception>()),
    );
    expect(cubit.state, isA<VaultLoaded>());
    expect(cubit.state, isNot(isA<VaultSaving>()));
    expect(file.isDirty, isTrue, reason: 'the change is still pending, so the user can save it later');
    storage.failWrites = false;
  });

  group('isBusyState', () {
    test('the busy states are saving, refreshing and a password change', () {
      final v = vaultFor(file);
      expect(VaultCubit.isBusyState(VaultSaving(v, true, false)), isTrue);
      expect(VaultCubit.isBusyState(VaultReconcilingUpload(v, true, true)), isTrue);
      expect(VaultCubit.isBusyState(VaultRefreshing(v)), isTrue);
      expect(VaultCubit.isBusyState(VaultUpdatingLocalFromAutofill(v)), isTrue);
      expect(VaultCubit.isBusyState(VaultChangingPassword(v, null)), isTrue);
    });

    test('waiting for the password to synchronise is not busy: the vault is used as usual meanwhile', () {
      final v = vaultFor(file);
      expect(VaultCubit.isBusyState(VaultUploadCredentialsRequired(v, false, _recovery)), isFalse);
      expect(VaultCubit.isBusyState(VaultRefreshCredentialsRequired(v, 'x', false, _recovery)), isFalse);
    });

    test('the idle states are a loaded vault, one with an error message, and the states where nothing is open', () {
      final v = vaultFor(file);
      expect(VaultCubit.isBusyState(VaultLoaded(v)), isFalse);
      expect(VaultCubit.isBusyState(VaultBackgroundError(v, 'an error', true)), isFalse);
      expect(VaultCubit.isBusyState(const VaultInitial()), isFalse);
      expect(VaultCubit.isBusyState(const VaultLocalFileCredentialsRequired('locked', false)), isFalse);
      expect(VaultCubit.isBusyState(const VaultOpening()), isFalse);
    });

    test('the cubit reports its own state', () {
      cubit.setState(VaultLoaded(vaultFor(file)));
      expect(cubit.isBusyForExternalChange, isFalse);
      cubit.setState(VaultRefreshing(vaultFor(file)));
      expect(cubit.isBusyForExternalChange, isTrue);
    });
  });
}

const PasswordMismatchRecoverySituation _recovery = PasswordMismatchRecoverySituation.none;
