import 'dart:async';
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
import 'package:keevault/kprpc/passkeys/passkey_store.dart';
import 'package:keevault/kprpc/service/kdbx_to_dto.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/locked_vault_file.dart';
import 'package:keevault/remote_vault_repository.dart';
import 'package:keevault/storage/vault_storage.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/vault_file.dart';
import 'package:shared_preferences/shared_preferences.dart';

// applyChangeDurably (plan P4.2, decision D6): the passkey write returns once the local save has completed, waits for a
// busy vault for at most the timeout, and rolls the change back when the local save fails, on the current copy and on the
// pending copy. The harness is the one in test/vault_cubit_external_change_test.dart.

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
    super.autocomplete,
  );
  void setState(VaultState s) => emit(s);
}

void main() {
  late _MemoryStorage storage;
  late _TestVaultCubit cubit;
  late KdbxFile file;

  LocalVaultFile vaultFor(KdbxFile f, {KdbxFile? pending}) => LocalVaultFile(
    VaultFileVersions(
      current: f,
      pending: pending,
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
    file = KdbxFormat(
      null,
      null,
    ).create(Credentials(ProtectedValue.fromString('pw')), 'durable write test', header: KdbxHeader.createV3());
    final existing = KdbxEntry.create(file, file.body.rootGroup)..setString(KdbxKeyCommon.TITLE, PlainValue('before'));
    file.body.rootGroup.addEntry(existing);
    cubit = _TestVaultCubit(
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
    file.onSaved();
  });

  Future<Set<String>> savedTitles() async {
    final saved = storage.files['local_user/current.kdbx']!;
    final reopened = await KdbxFormat(null, null).read(saved.bytes, Credentials(ProtectedValue.fromString('pw')));
    return reopened.body.rootGroup.entries.values.map((e) => e.getString(KdbxKeyCommon.TITLE)!.getText()).toSet();
  }

  /// Lets the queued upload (the tail of a durable write) run.
  Future<void> settle() async {
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  String addPasskeyLikeEntry(KdbxFile f) {
    final added = KdbxEntry.create(f, f.body.rootGroup)..setString(KdbxKeyCommon.TITLE, PlainValue('passkey'));
    f.body.rootGroup.addEntry(added);
    return kprpcUuidHex(added.uuid);
  }

  test('returns once the local save has completed, and the change is stored', () async {
    cubit.setState(VaultLoaded(vaultFor(file)));
    final uuid = await cubit.applyChangeDurably<String>(addPasskeyLikeEntry, removeUnsavedPasskeyEntry);

    expect(await savedTitles(), {'before', 'passkey'});
    expect(uuid, isNotEmpty);
    await settle();
    expect(cubit.state, isA<VaultLoaded>());
    expect(cubit.state, isNot(isA<VaultSaving>()));
  });

  test('a failed local save rolls the change back, records no tombstone, and reports the failure', () async {
    cubit.setState(VaultLoaded(vaultFor(file)));
    final tombstonesBefore = file.body.deletedObjects.length;
    storage.failWrites = true;

    await expectLater(
      cubit.applyChangeDurably<String>(addPasskeyLikeEntry, removeUnsavedPasskeyEntry),
      throwsA(isA<Exception>()),
    );

    storage.failWrites = false;
    expect(file.body.rootGroup.entries.values.map((e) => e.getString(KdbxKeyCommon.TITLE)!.getText()), ['before']);
    expect(file.body.deletedObjects.length, tombstonesBefore, reason: 'the rolled back entry must not sync as deleted');
    expect(cubit.state, isA<VaultBackgroundError>(), reason: 'the retryable save error is shown, as for any save');
  });

  test('a failed local save also rolls back the pending copy of the vault', () async {
    final bytes = await KdbxFormat(null, null).save(file);
    final pendingFile = await KdbxFormat(null, null).read(bytes, Credentials(ProtectedValue.fromString('pw')));
    cubit.setState(VaultLoaded(vaultFor(file, pending: pendingFile)));
    storage.failWrites = true;

    String? addedUuid;
    await expectLater(
      cubit.applyChangeDurably<String>((f) {
        addedUuid = addPasskeyLikeEntry(f);
        return addedUuid!;
      }, removeUnsavedPasskeyEntry),
      throwsA(isA<Exception>()),
    );

    storage.failWrites = false;
    final pendingTitles = pendingFile.body.rootGroup
        .getAllEntries(enterRecycleBin: true)
        .values
        .where((e) => kprpcUuidHex(e.uuid) == addedUuid);
    expect(pendingTitles, isEmpty, reason: 'the pending copy must not keep the rolled back entry');
    final currentUuids = file.body.rootGroup
        .getAllEntries(enterRecycleBin: true)
        .values
        .map((e) => kprpcUuidHex(e.uuid));
    expect(currentUuids, isNot(contains(addedUuid)));
  });

  test('a change that throws is not saved, and its exception is passed on', () async {
    cubit.setState(VaultLoaded(vaultFor(file)));
    await expectLater(
      cubit.applyChangeDurably<void>((f) {
        addPasskeyLikeEntry(f);
        throw StateError('refused in the middle');
      }, (f, _) {}),
      throwsA(isA<StateError>()),
    );
    expect(storage.files, isEmpty);
  });

  test('a busy vault that stays busy past the timeout refuses the write without running the change', () async {
    cubit.setState(VaultRefreshing(vaultFor(file)));
    var ran = false;
    await expectLater(
      cubit.applyChangeDurably<void>((f) => ran = true, (f, _) {}, busyTimeout: const Duration(milliseconds: 50)),
      throwsA(isA<VaultExternalChangeRefused>().having((e) => e.busy, 'busy', isTrue)),
    );
    expect(ran, isFalse);
  });

  test('a busy vault that becomes idle within the timeout is waited for, and the write goes ahead', () async {
    cubit.setState(VaultRefreshing(vaultFor(file)));
    unawaited(
      Future<void>.delayed(const Duration(milliseconds: 20), () => cubit.setState(VaultLoaded(vaultFor(file)))),
    );
    await cubit.applyChangeDurably<void>(
      (f) => addPasskeyLikeEntry(f),
      (f, _) {},
      busyTimeout: const Duration(seconds: 5),
    );
    expect(await savedTitles(), {'before', 'passkey'});
  });

  test('no vault loaded refuses the write as not open, without running the change', () async {
    cubit.setState(const VaultInitial());
    var ran = false;
    await expectLater(
      cubit.applyChangeDurably<void>((f) => ran = true, (f, _) {}),
      throwsA(isA<VaultExternalChangeRefused>().having((e) => e.busy, 'busy', isFalse)),
    );
    expect(ran, isFalse);
  });

  test('an upload that waits behind another operation is dropped if the vault was closed and opened again meanwhile', () async {
    cubit.setState(VaultLoaded(vaultFor(file)));
    final reopenedFile = KdbxFormat(
      null,
      null,
    ).create(Credentials(ProtectedValue.fromString('pw')), 'reopened', header: KdbxHeader.createV3());
    final reopened = vaultFor(reopenedFile);
    // The first VaultSaving is the durable write's, the second the queued save's: the vault is locked and opened again
    // while that save runs, so before the durable write's upload (queued behind the save) starts.
    var savingStates = 0;
    final sub = cubit.stream.listen((s) {
      if (s is VaultSaving && ++savingStates == 2) {
        cubit.lock();
        cubit.setState(VaultLoaded(reopened));
      }
    });
    addTearDown(sub.cancel);

    final durable = cubit.applyChangeDurably<String>(addPasskeyLikeEntry, removeUnsavedPasskeyEntry);
    final saving = cubit.save(null);
    await durable;
    await saving;
    await settle();

    expect(savingStates, 2);
    final state = cubit.state;
    expect(state, isA<VaultLoaded>());
    expect(identical((state as VaultLoaded).vault, reopened), isTrue, reason: 'the reopened vault is still shown');
  });
}
