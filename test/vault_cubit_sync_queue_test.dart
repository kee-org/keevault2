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
import 'package:keevault/cubit/vault_sync_queue.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/locked_vault_file.dart';
import 'package:keevault/remote_vault_repository.dart';
import 'package:keevault/storage/vault_storage.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/vault_backend/exceptions.dart';
import 'package:keevault/vault_backend/user.dart';
import 'package:keevault/vault_file.dart';
import 'package:keevault/vault_work/vault_work.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Save, upload, refresh and the merges run one at a time (VaultSyncQueue). Before that, the one-minute refresh could
// start while a slow (web) local save was running, upload the vault as it was before the save and clear the upload
// pending marker, while the save's own upload was dropped as "already uploading". These tests pause storage and the
// server at the points where that happened, and also check that no failure leaves the vault stuck in a busy state.

const _password = 'pw';
const _email = 'sync@example.com';

/// Vault storage in memory that can be paused before a write completes, or made to fail
class _Storage implements VaultStorage {
  final Map<String, StoredBytes> files = {};
  Completer<void>? holdWrites;
  Object? failWritesWith;

  @override
  Future<StoredBytes?> read(String key) async => files[key];
  @override
  Future<DateTime?> lastModified(String key) async => files[key]?.lastModified;
  @override
  Future<DateTime> write(String key, Uint8List bytes) async {
    final hold = holdWrites;
    if (hold != null) await hold.future;
    final failure = failWritesWith;
    if (failure != null) throw failure;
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

/// The server: one file whose etag changes with every upload
class _Server implements RemoteVaultRepository {
  _Server(this.bytes);

  Uint8List bytes;
  int version = 1;
  String get etag => 'etag-$version';
  final List<Uint8List> uploads = [];
  int etagChecks = 0;
  int downloads = 0;
  Completer<void>? holdUploads;
  Object? failUploadsWith;
  Object? failEtagChecksWith;

  @override
  Future<String> latestEtag(User user) async {
    etagChecks++;
    final failure = failEtagChecksWith;
    if (failure != null) throw failure;
    return etag;
  }

  @override
  Future<LockedVaultFile?> download(User user, Credentials? credentials, String? lastRemoteEtag) async {
    etagChecks++;
    if (lastRemoteEtag == etag) return null;
    downloads++;
    return LockedVaultFile(bytes, DateTime.now(), credentials, etag, 'version-$version');
  }

  @override
  Future<LockedVaultFile> upload(User user, LockedVaultFile vault) async {
    final hold = holdUploads;
    if (hold != null) await hold.future;
    final failure = failUploadsWith;
    if (failure != null) throw failure;
    uploads.add(vault.kdbxBytes);
    bytes = vault.kdbxBytes;
    version++;
    return LockedVaultFile(vault.kdbxBytes, DateTime.now(), vault.credentials, etag, 'version-$version');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeUserRepo implements UserRepository {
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

Future<List<String>> _titles(Uint8List bytes) async {
  final file = await KdbxFormat(null, null).read(bytes, Credentials(ProtectedValue.fromString(_password)));
  return file.body.rootGroup.getAllEntries().values.map((e) => e.getString(KdbxKeyCommon.TITLE)!.getText()).toList()
    ..sort();
}

void _addEntry(KdbxFile file, String title) {
  final entry = KdbxEntry.create(file, file.body.rootGroup)..setString(KdbxKeyCommon.TITLE, PlainValue(title));
  file.body.rootGroup.addEntry(entry);
}

void main() {
  late _Storage storage;
  late _Server server;
  late EntryCubit entryCubit;
  late _TestVaultCubit cubit;
  late KdbxFile file;
  late Uint8List initialBytes;
  late SharedPreferences prefs;
  final user = User()
    ..email = _email
    ..idB64url = 'user-1';

  LocalVaultFile vaultFor(KdbxFile current, Uint8List savedBytes, {KdbxFile? pending}) => LocalVaultFile(
    VaultFileVersions(
      current: current,
      pending: pending,
      remoteMergeTargetLocked: LockedVaultFile(savedBytes, DateTime.now(), current.credentials, null, null),
    ),
    DateTime.now(),
    DateTime.now(),
    current.body.rootGroup.uuid.uuid,
    null,
    null,
  );

  setUp(() async {
    await CurrentStrings.load(const Locale('en'));
    SharedPreferences.setMockInitialValues({});
    await Settings.init(cacheProvider: SharePreferenceCache());
    prefs = await SharedPreferences.getInstance();
    storage = _Storage();
    entryCubit = EntryCubit();
    file = KdbxFormat(
      null,
      null,
    ).create(Credentials(ProtectedValue.fromString(_password)), 'sync queue test', header: KdbxHeader.createV3());
    _addEntry(file, 'existing');
    initialBytes = await KdbxFormat(null, null).save(file);
    server = _Server(initialBytes);
    // This device last synchronised with the server's current version
    await prefs.setString('user.$_email.lastRemoteEtag', server.etag);
    cubit = _TestVaultCubit(
      _FakeUserRepo(),
      QuickUnlocker(),
      server,
      LocalVaultRepository(QuickUnlocker(), storage: storage),
      entryCubit,
      () => false,
      GeneratorProfilesCubit(),
      AccountCubit(_FakeUserRepo()),
      AutocompleteCubit(),
    );
    cubit.setState(VaultLoaded(vaultFor(file, initialBytes)));
  });

  bool uploadPending() => prefs.getBool('user.$_email.uploadPending') ?? false;

  test('a refresh asked for during a slow local save is skipped and the save uploads the new change', () async {
    // The worst case before: an earlier upload had not finished, so the refresh would upload the vault as it was
    await prefs.setBool('user.$_email.uploadPending', true);
    _addEntry(file, 'added');
    storage.holdWrites = Completer<void>();

    final saving = cubit.save(user);
    await pumpEventQueue();
    expect(cubit.state, isA<VaultSaving>());
    expect(cubit.isSyncing, isTrue);

    await cubit.refresh(user);
    expect(server.etagChecks, 0, reason: 'the refresh must not run while the save is running');

    storage.holdWrites!.complete();
    storage.holdWrites = null;
    await saving;

    expect(server.uploads, hasLength(1));
    expect(await _titles(server.uploads.single), ['added', 'existing']);
    expect(cubit.state.runtimeType, VaultLoaded);
    expect(uploadPending(), isFalse);
    expect(prefs.getString('user.$_email.lastRemoteEtag'), server.etag);
    expect(cubit.isSyncing, isFalse);
  });

  test('a save shows that it is saving, and waits for that to be drawn, before it starts the work', () async {
    final drawn = Completer<void>();
    VaultWork.showBusyState = () => drawn.future;
    addTearDown(() => VaultWork.showBusyState = () async {});
    _addEntry(file, 'added');

    final saving = cubit.save(user);
    await pumpEventQueue();
    expect(cubit.state, isA<VaultSaving>().having((s) => s.locally, 'locally', isTrue));
    expect(storage.files, isEmpty, reason: 'nothing is serialised or stored until the saving state has been drawn');
    expect(file.isDirty, isTrue);

    drawn.complete();
    await saving;
    expect(storage.files, isNotEmpty);
    expect(cubit.state.runtimeType, VaultLoaded);
  });

  test('a save asked for during an upload waits for it and is not dropped', () async {
    _addEntry(file, 'first');
    server.holdUploads = Completer<void>();
    final firstSave = cubit.save(user);
    // The local save runs key derivation on another isolate, so wait for the upload rather than for the event queue
    await cubit.stream.firstWhere((s) => s is VaultSaving && s.remotely).timeout(const Duration(seconds: 30));

    _addEntry((cubit.state as VaultLoaded).vault.files.current, 'second');
    final secondSave = cubit.save(user);
    await pumpEventQueue();

    server.holdUploads!.complete();
    server.holdUploads = null;
    await firstSave;
    await secondSave;

    expect(server.uploads, hasLength(2));
    expect(await _titles(server.uploads.last), ['existing', 'first', 'second']);
    expect(cubit.state.runtimeType, VaultLoaded);
    expect((cubit.state as VaultLoaded).vault.files.current.isDirty, isFalse);
  });

  test('an Error (not an Exception) while storing does not leave the vault stuck in the saving state', () async {
    _addEntry(file, 'added');
    // What IndexedDB failures throw on the web
    storage.failWritesWith = StateError('IndexedDB transaction aborted');

    await expectLater(cubit.save(user), throwsStateError);

    final failed = cubit.state;
    expect(failed, isA<VaultBackgroundError>().having((s) => s.retryable, 'retryable', isTrue));
    expect((failed as VaultLoaded).vault.files.current.isDirty, isTrue, reason: 'the change is still unsaved');
    expect(cubit.isSyncing, isFalse);
    expect(server.uploads, isEmpty);

    storage.failWritesWith = null;
    await cubit.retrySync(user);

    expect(cubit.state.runtimeType, VaultLoaded);
    expect((cubit.state as VaultLoaded).vault.files.current.isDirty, isFalse);
    expect(await _titles(server.uploads.single), ['added', 'existing']);
  });

  test('the Save buttons\' save reports a failure only through the state, never as an unexpected error', () async {
    _addEntry(file, 'added');
    storage.failWritesWith = StateError('IndexedDB transaction aborted');

    // Completes normally: an error passed on would reach the app's unexpected error dialog
    await cubit.saveFromUser(user);

    expect(cubit.state, isA<VaultBackgroundError>().having((s) => s.retryable, 'retryable', isTrue));
    expect(cubit.isSyncing, isFalse);
  });

  test('an Error while uploading does not fail the saved change and Try again uploads it', () async {
    _addEntry(file, 'added');
    // What reading a response header that the browser does not expose throws
    server.failUploadsWith = TypeError();

    await cubit.save(user);

    expect(cubit.state, isA<VaultBackgroundError>().having((s) => s.retryable, 'retryable', isTrue));
    expect((cubit.state as VaultLoaded).vault.files.current.isDirty, isFalse, reason: 'saved on this device');
    expect(uploadPending(), isTrue, reason: 'so that the next refresh uploads it');
    expect(cubit.isSyncing, isFalse);

    server.failUploadsWith = null;
    await cubit.retrySync(user);

    expect(cubit.state.runtimeType, VaultLoaded);
    expect(await _titles(server.uploads.single), ['added', 'existing']);
    expect(uploadPending(), isFalse);
  });

  test('changes merged from another device ("Save needed") can be saved and are then uploaded', () async {
    final pending = await KdbxFormat(null, null).read(initialBytes, Credentials(ProtectedValue.fromString(_password)));
    _addEntry(pending, 'from another device');
    final vault = vaultFor(file, initialBytes, pending: pending);
    cubit.setState(VaultLoaded(vault));
    expect(vault.hasPendingChanges, isTrue);
    expect(file.isDirty, isFalse, reason: 'nothing changed on this device, which is when Save used to be hidden');

    await cubit.save(user);

    final saved = cubit.state as VaultLoaded;
    expect(saved.vault.hasPendingChanges, isFalse);
    expect(await _titles(storage.files['user-1/current.kdbx']!.bytes), ['existing', 'from another device']);
    expect(await _titles(server.uploads.single), ['existing', 'from another device']);
  });

  test('an upload that needs the password asks for it even when an unchanged entry is open (wide layout)', () async {
    entryCubit.startEditing(file.body.rootGroup.entries.values.single);
    _addEntry(file, 'added');
    server.failEtagChecksWith = KeeLoginRequiredException();

    await cubit.save(user);

    expect(cubit.state, isA<VaultUploadCredentialsRequired>());
    expect(entryCubit.state, isA<EntryInitial>(), reason: 'the unchanged entry is closed for the prompt');
    expect(uploadPending(), isTrue);

    // A save while the prompt waits (the browser extension, say) is stored here and the prompt stays
    final waiting = cubit.state as VaultLoaded;
    _addEntry(waiting.vault.files.current, 'while waiting');
    await cubit.save(user);
    expect(cubit.state, isA<VaultUploadCredentialsRequired>());
    expect(await _titles(storage.files['user-1/current.kdbx']!.bytes), ['added', 'existing', 'while waiting']);
    expect(cubit.isSyncing, isFalse);
  });

  test('a locked vault is not reopened by a save that finishes afterwards', () async {
    _addEntry(file, 'added');
    storage.holdWrites = Completer<void>();
    final saving = cubit.save(user);
    await pumpEventQueue();

    cubit.lock();
    storage.holdWrites!.complete();
    storage.holdWrites = null;
    await saving;

    expect(cubit.state, isA<VaultLocalFileCredentialsRequired>());
    expect(uploadPending(), isTrue, reason: 'the next refresh after unlocking uploads what was saved');
    expect(server.uploads, isEmpty);
  });

  group('VaultSyncQueue', () {
    test('runs operations one at a time in the order they were asked for', () async {
      final queue = VaultSyncQueue();
      final log = <String>[];
      final gate = Completer<void>();
      final first = queue.run('first', () async {
        log.add('first start');
        await gate.future;
        log.add('first end');
      });
      final second = queue.run('second', () async => log.add('second'));
      await pumpEventQueue();
      expect(log, ['first start']);
      expect(queue.isBusy, isTrue);
      expect(queue.activeName, 'first');

      gate.complete();
      await Future.wait([first, second]);
      expect(log, ['first start', 'first end', 'second']);
      expect(queue.isBusy, isFalse);
    });

    test('a failed operation does not stop the next one', () async {
      final queue = VaultSyncQueue();
      final failing = queue.run<void>('failing', () async => throw StateError('boom'));
      final next = queue.run('next', () async => 42);
      await expectLater(failing, throwsStateError);
      expect(await next, 42);
      expect(queue.isBusy, isFalse);
    });

    test('an operation started from inside another one runs at once rather than waiting for itself', () async {
      final queue = VaultSyncQueue();
      final result = await queue
          .run('outer', () => queue.run('inner', () async => 'inner ran'))
          .timeout(const Duration(seconds: 5));
      expect(result, 'inner ran');
      expect(queue.isBusy, isFalse);
    });
  });
}
