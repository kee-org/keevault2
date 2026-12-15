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
import 'package:keevault/remote_vault_repository.dart';
import 'package:keevault/storage/vault_storage.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/vault_file.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A save while there are changes from another device waiting ("Save needed") merges the open vault into the copy that
/// has them and continues with that copy. The entry open in the editor must follow it, or committing it would move it
/// out of the vault and into the copy that is no longer used.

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
  final credentials = Credentials(ProtectedValue.fromString('pw'));
  late _MemoryStorage storage;
  late EntryCubit entryCubit;
  late _TestVaultCubit cubit;
  late KdbxFile file;
  late KdbxGroup work;
  late KdbxEntry existing;

  Future<KdbxFile> copyOf(KdbxFile f) async => KdbxFormat(null, null).read(await f.save(), credentials);

  /// Opens [file] with [pending], the copy of the vault that has changes from another device in it
  void openWithPending(KdbxFile pending) => cubit.setState(
    VaultLoaded(
      LocalVaultFile(
        VaultFileVersions(
          current: file,
          pending: pending,
          remoteMergeTargetLocked: LockedVaultFile(Uint8List(0), DateTime.now(), credentials, null, null),
        ),
        DateTime.now(),
        DateTime.now(),
        file.body.rootGroup.uuid.uuid,
        null,
        null,
      ),
    ),
  );

  KdbxFile openFile() => cubit.currentVaultFile!.files.current;
  KdbxEntry? inVault(KdbxUuid uuid) => openFile().body.rootGroup.getAllEntries()[uuid.uuid];
  String title(KdbxEntry e) => e.getString(KdbxKeyCommon.TITLE)!.getText();
  EntryLoaded loaded() => entryCubit.state as EntryLoaded;

  Future<KdbxFile> savedFile() async =>
      KdbxFormat(null, null).read(storage.files['local_user/current.kdbx']!.bytes, credentials);

  setUp(() async {
    await CurrentStrings.load(const Locale('en'));
    SharedPreferences.setMockInitialValues({});
    await Settings.init(cacheProvider: SharePreferenceCache());
    storage = _MemoryStorage();
    entryCubit = EntryCubit();
    // AES-KDF so the test needs no native Argon2 library
    file = KdbxFormat(null, null).create(credentials, 'merged save test', header: KdbxHeader.createV3());
    work = file.createGroup(parent: file.body.rootGroup, name: 'Work');
    existing = KdbxEntry.create(file, work)
      ..setString(KdbxKeyCommon.TITLE, PlainValue('before'))
      ..createBinary(isProtected: false, name: 'notes.txt', bytes: Uint8List.fromList([1, 2, 3]));
    work.addEntry(existing);
    cubit = _TestVaultCubit(
      _FakeUserRepo(),
      QuickUnlocker(),
      _FakeRemoteRepo(),
      LocalVaultRepository(QuickUnlocker(), storage: storage),
      entryCubit,
      () => false,
      GeneratorProfilesCubit(),
      AccountCubit(_FakeUserRepo()),
      AutocompleteCubit(),
    );
    file.onSaved();
  });

  test('an entry with changes stays open with them, attached to the merged copy, and commits into the vault', () async {
    final pending = await copyOf(file);
    openWithPending(pending);
    entryCubit.startEditing(existing);
    entryCubit.updateField(KdbxKeyCommon.TITLE, null, value: PlainValue('typed'));
    final generation = loaded().generation;

    // Another change makes the vault dirty, so the save has something to merge into the pending copy
    file.body.rootGroup.addEntry(KdbxEntry.create(file, file.body.rootGroup));
    await cubit.save(null, skipRemote: true);
    expect(openFile(), same(pending), reason: 'the save continued with the merged copy');

    final editing = loaded().entry;
    expect(editing.isDirty, isTrue);
    expect(editing.fields.firstWhere((f) => f.key == KdbxKeyCommon.TITLE).textValue, 'typed');
    expect(editing.group.file, same(pending));
    expect(editing.group.uuid, work.uuid);
    expect(loaded().generation, generation, reason: 'the editor keeps what is being typed');

    final target = inVault(existing.uuid)!;
    final binaryBefore = target.binaryEntries.single.value;
    entryCubit.endEditing(target);
    final after = inVault(existing.uuid);
    expect(after, isNotNull, reason: 'the entry must not be moved out of the vault');
    expect(title(after!), 'typed');
    expect(after.parent.uuid, work.uuid);
    expect(after.binaryEntries.single.value, same(binaryBefore), reason: 'unchanged attachments are left alone');

    await cubit.save(null, skipRemote: true);
    final saved = (await savedFile()).body.rootGroup.getAllEntries()[existing.uuid.uuid];
    expect(saved, isNotNull);
    expect(title(saved!), 'typed');
  });

  test('an entry without changes is loaded again, showing what the merge changed in it', () async {
    final pending = await copyOf(file);
    pending.body.rootGroup.getAllEntries()[existing.uuid.uuid]!
      ..setString(KdbxKeyCommon.TITLE, PlainValue('from another device'))
      ..times.lastModificationTime.set(DateTime.now().toUtc().add(const Duration(minutes: 1)));
    openWithPending(pending);
    entryCubit.startEditing(existing);
    final generation = loaded().generation;

    file.body.rootGroup.addEntry(KdbxEntry.create(file, file.body.rootGroup));
    await cubit.save(null, skipRemote: true);
    expect(openFile(), same(pending));

    expect(loaded().entry.isDirty, isFalse);
    expect(loaded().entry.fields.firstWhere((f) => f.key == KdbxKeyCommon.TITLE).textValue, 'from another device');
    expect(loaded().entry.group.file, same(pending));
    expect(loaded().generation, greaterThan(generation), reason: 'the editor starts again from the new values');
  });

  test('a new entry being created is added to the merged copy', () async {
    final pending = await copyOf(file);
    openWithPending(pending);
    entryCubit.startCreating(file);
    entryCubit.updateField(KdbxKeyCommon.TITLE, null, value: PlainValue('brand new'));

    file.body.rootGroup.addEntry(KdbxEntry.create(file, file.body.rootGroup));
    await cubit.save(null, skipRemote: true);
    expect(loaded().entry.group.file, same(pending));

    final created = entryCubit.endCreating(openFile())!;
    expect(created.file, same(pending));
    expect(inVault(created.uuid), same(created));
  });

  test('an entry without changes that the merge deleted is closed', () async {
    final pending = await copyOf(file);
    pending.deleteEntry(pending.body.rootGroup.getAllEntries()[existing.uuid.uuid]!, true);
    openWithPending(pending);
    entryCubit.startEditing(existing);

    // The deletion on the other device is newer than anything here, so the merge keeps it
    file.body.rootGroup.addEntry(KdbxEntry.create(file, file.body.rootGroup));
    await cubit.save(null, skipRemote: true);
    expect(openFile(), same(pending));
    expect(inVault(existing.uuid), isNull);
    expect(entryCubit.state, isA<EntryInitial>());
  });

  test('a stale view model can never move the entry into another copy of the vault', () async {
    final copy = await copyOf(file);
    entryCubit.startEditing(existing);
    entryCubit.updateField(KdbxKeyCommon.TITLE, null, value: PlainValue('typed'));
    final target = copy.body.rootGroup.getAllEntries()[existing.uuid.uuid]!;
    // Committed straight into the other copy, without following it first
    entryCubit.endEditing(target);
    expect(target.file, same(copy));
    expect(copy.body.rootGroup.getAllEntries()[existing.uuid.uuid], same(target));
    expect(target.parent.uuid, work.uuid);
    expect(title(target), 'typed');
  });
}
