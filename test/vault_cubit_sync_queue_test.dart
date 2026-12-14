import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' show Locale;

import 'package:argon2_ffi_base/argon2_ffi_base.dart';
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
import 'package:keevault/extension_methods.dart';
import 'package:keevault/kdf/argon2_factory.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/locked_vault_file.dart';
import 'package:keevault/password_mismatch_recovery_situation.dart';
import 'package:keevault/remote_vault_repository.dart';
import 'package:keevault/storage/vault_storage.dart';
import 'package:keevault/sync_record.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/vault_backend/exceptions.dart';
import 'package:keevault/vault_backend/user.dart';
import 'package:keevault/vault_file.dart';
import 'package:keevault/vault_work/vault_work.dart';
import 'package:keevault/widgets/sync_credentials_banner.dart';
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

  /// How the version check (HEAD) writes the ETag: S3 quotes it, and HTTP stacks keep or drop the quotes
  String Function(String etag) headEtag = (etag) => etag;

  /// A new ETag for the same content, as when the server copies or re-encrypts the object, or a stale answer from a
  /// cache: the content is still what this device uploaded, so it is not a change
  void changeEtagOnly() => version++;
  final List<Uint8List> uploads = [];
  int etagChecks = 0;
  int downloads = 0;
  Completer<void>? holdUploads;
  Object? failUploadsWith;
  Object? failEtagChecksWith;

  Completer<void>? holdEtagChecks;

  /// Set once an upload has got as far as checking the server's version
  bool etagCheckStarted = false;

  @override
  Future<String> latestEtag(User user) async {
    etagCheckStarted = true;
    final hold = holdEtagChecks;
    if (hold != null) await hold.future;
    etagChecks++;
    final failure = failEtagChecksWith;
    if (failure != null) throw failure;
    return headEtag(etag);
  }

  Completer<void>? holdDownloads;
  Object? failDownloadsWith;

  @override
  Future<LockedVaultFile?> download(User user, Credentials? credentials, String? lastRemoteEtag) async {
    final hold = holdDownloads;
    if (hold != null) await hold.future;
    final downloadFailure = failDownloadsWith;
    if (downloadFailure != null) throw downloadFailure;
    etagChecks++;
    if (SyncRecord.sameEtag(headEtag(etag), lastRemoteEtag)) return null;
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

/// A fast stand-in for Argon2, which a merge needs (the app upgrades what it opens to KDBX 4) and the VM tests cannot
/// load natively. The result depends on every argument, as the real one does.
class _FakeArgon2 extends Argon2 {
  const _FakeArgon2();

  @override
  bool get isFfi => false;
  @override
  bool get isImplemented => true;

  @override
  Uint8List argon2(Argon2Arguments args) {
    final result = Uint8List(args.length);
    for (var i = 0; i < result.length; i++) {
      result[i] = (args.key[i % args.key.length] * 31 + args.salt[i % args.salt.length] + args.iterations + i) & 0xff;
    }
    return result;
  }

  @override
  Future<Uint8List> argon2Async(Argon2Arguments args) async => argon2(args);
}

class _FakeUserRepo implements UserRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestAccountCubit extends AccountCubit {
  _TestAccountCubit() : super(_FakeUserRepo());
  void setState(AccountState s) => emit(s);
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
  // With the Argon2 stand-in that the app uses in these tests, for what it upgraded to KDBX 4
  final file = await KdbxFormat(
    null,
    const _FakeArgon2(),
  ).read(bytes, Credentials(ProtectedValue.fromString(_password)));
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
  late _TestAccountCubit accountCubit;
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

  setUpAll(() => argon2ForTesting = const _FakeArgon2());
  tearDownAll(() => argon2ForTesting = null);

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
    accountCubit = _TestAccountCubit()..setState(AccountAuthenticated(user));
    cubit = _TestVaultCubit(
      _FakeUserRepo(),
      QuickUnlocker(),
      server,
      LocalVaultRepository(QuickUnlocker(), storage: storage),
      entryCubit,
      () => false,
      GeneratorProfilesCubit(),
      accountCubit,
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

  group('the server copy that this device last synchronised is never taken for a change', () {
    // Before, an ETag that compared differently (quotes, a stale or re-issued ETag) made every save after the first,
    // and every refresh, download the server copy and merge it, and with changes open show "Save needed" for changes
    // that did not exist. Saving then went round in circles.

    test('saving twice when the version check quotes the ETag and the upload does not', () async {
      server.headEtag = (etag) => '"$etag"';
      _addEntry(file, 'first');
      await cubit.save(user);
      _addEntry((cubit.state as VaultLoaded).vault.files.current, 'second');
      await cubit.save(user);

      expect(server.downloads, 0, reason: 'nothing changed on the server but our own uploads');
      expect(server.uploads, hasLength(2));
      expect(await _titles(server.uploads.last), ['existing', 'first', 'second']);
      expect(cubit.state.runtimeType, VaultLoaded);
      expect(uploadPending(), isFalse);
    });

    test('a refresh, with changes open, finds a new ETag on the copy this device uploaded', () async {
      _addEntry(file, 'saved');
      await cubit.save(user);
      server.changeEtagOnly();
      final current = (cubit.state as VaultLoaded).vault.files.current;
      _addEntry(current, 'still open');

      await cubit.refresh(user);
      expect(server.downloads, 1, reason: 'the content is only known to be the same once downloaded');
      final vault = (cubit.state as VaultLoaded).vault;
      expect(vault.hasPendingChanges, isFalse, reason: 'no "Save needed" without a change from elsewhere');
      expect(vault.files.current.isDirty, isTrue, reason: 'the open change is still to be saved');
      expect(SyncRecord.sameEtag(prefs.getString('user.$_email.lastRemoteEtag'), server.etag), isTrue);

      await cubit.refresh(user);
      expect(server.downloads, 1, reason: 'the new ETag was recorded, so the next refresh does not download again');

      await cubit.save(user);
      expect(server.downloads, 1);
      expect(await _titles(server.uploads.last), ['existing', 'saved', 'still open']);
      expect(cubit.state.runtimeType, VaultLoaded);
    });

    test('a save finds a new ETag on the copy this device uploaded', () async {
      _addEntry(file, 'first');
      await cubit.save(user);
      server.changeEtagOnly();
      _addEntry((cubit.state as VaultLoaded).vault.files.current, 'second');
      await cubit.save(user);

      expect(server.downloads, 1);
      expect(server.uploads, hasLength(2));
      expect(await _titles(server.uploads.last), ['existing', 'first', 'second']);
      final vault = (cubit.state as VaultLoaded).vault;
      expect(vault.hasPendingChanges, isFalse);
      expect(cubit.state.runtimeType, VaultLoaded);
      expect(uploadPending(), isFalse);
    });

    test('a real change from elsewhere is still merged', () async {
      // Another device's version of the vault, uploaded to the server
      final other = await KdbxFormat(null, null).read(server.bytes, Credentials(ProtectedValue.fromString(_password)));
      _addEntry(other, 'from elsewhere');
      server.bytes = await KdbxFormat(null, null).save(other);
      server.changeEtagOnly();
      _addEntry(file, 'here');

      await cubit.save(user);
      expect(server.downloads, 1);
      expect(await _titles(server.uploads.last), ['existing', 'from elsewhere', 'here']);
    });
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

  test('an upload that needs the password asks for it without closing the open entry', () async {
    entryCubit.startEditing(file.body.rootGroup.entries.values.single);
    _addEntry(file, 'added');
    server.failEtagChecksWith = KeeLoginRequiredException();

    await cubit.save(user);

    expect(cubit.state, isA<VaultUploadCredentialsRequired>());
    expect(entryCubit.state, isA<EntryLoaded>(), reason: 'the vault stays usable while it waits for the password');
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

  group('an operation still running when the vault is locked does not change what is shown afterwards', () {
    // A sync error after the lock used to replace the unlock screen with an error message (VaultError), and a refresh
    // that finished after the vault had been locked and opened again replaced the newly opened vault with the one from
    // before the lock, merged.
    final lockedState = isA<VaultLocalFileCredentialsRequired>();

    for (final failure in <String, Object>{
      'network': KeeServiceTransportException(),
      'unexpected': Exception('test'),
      'subscription expired': KeeSubscriptionExpiredException(),
    }.entries) {
      test('a refresh whose download fails (${failure.key}) after the lock', () async {
        server.failDownloadsWith = failure.value;
        server.holdDownloads = Completer<void>();
        final refreshing = cubit.refresh(user);
        await pumpEventQueue();
        expect(cubit.state, isA<VaultRefreshing>());

        cubit.lock();
        server.holdDownloads!.complete();
        await refreshing;
        expect(cubit.state, lockedState);
      });

      test('an upload whose version check fails (${failure.key}) after the lock', () async {
        server.failEtagChecksWith = failure.value;
        server.holdEtagChecks = Completer<void>();
        _addEntry(file, 'added');
        final saving = cubit.save(user);
        while (!server.etagCheckStarted) {
          await pumpEventQueue();
        }

        cubit.lock();
        server.holdEtagChecks!.complete();
        await saving;
        expect(cubit.state, lockedState);
        expect(uploadPending(), isTrue, reason: 'the saved change is uploaded after the vault is next opened');
      });
    }

    test('a refresh that finishes after the vault has been locked and opened again', () async {
      final other = await KdbxFormat(
        null,
        const _FakeArgon2(),
      ).read(server.bytes, Credentials(ProtectedValue.fromString(_password)));
      _addEntry(other, 'from another device');
      server.bytes = await KdbxFormat(null, const _FakeArgon2()).save(other);
      server.version++;
      server.holdDownloads = Completer<void>();
      final refreshing = cubit.refresh(user);
      await pumpEventQueue();

      cubit.lock();
      final reopened = vaultFor(file, initialBytes);
      cubit.setState(VaultLoaded(reopened));
      server.holdDownloads!.complete();
      await refreshing;
      expect(cubit.state.runtimeType, VaultLoaded);
      expect((cubit.state as VaultLoaded).vault, same(reopened));

      // The next refresh, in the new session, brings in the change
      await cubit.refresh(user);
      expect(
        await _titles(
          await KdbxFormat(null, const _FakeArgon2()).save((cubit.state as VaultLoaded).vault.files.current),
        ),
        ['existing', 'from another device'],
      );
    });
  });

  group('saving while synchronising waits for the password', () {
    const newPassword = 'changed elsewhere';

    Future<List<String>> titlesWith(Uint8List bytes, String password) async {
      final file = await KdbxFormat(
        null,
        const _FakeArgon2(),
      ).read(bytes, Credentials(ProtectedValue.fromString(password)));
      return file.body.rootGroup.getAllEntries().values.map((e) => e.getString(KdbxKeyCommon.TITLE)!.getText()).toList()
        ..sort();
    }

    /// Another device adds an entry and changes the vault's password, and uploads it
    Future<void> changePasswordOnServer() async {
      final format = KdbxFormat(null, const _FakeArgon2());
      final other = await format.read(server.bytes, Credentials(ProtectedValue.fromString(_password)));
      // As the app does with what it opens: a new password needs KDBX 4's key derivation parameters
      other.ensureLatestVersion();
      _addEntry(other, 'from another device');
      other.changeCredentials(Credentials(ProtectedValue.fromString(newPassword)));
      // Later than anything here, whichever second the test runs in (KDBX keeps whole seconds)
      other.body.meta.masterKeyChanged.set(DateTime.now().toUtc().add(const Duration(minutes: 1)));
      server.bytes = await format.save(other);
      server.version++;
    }

    VaultRefreshCredentialsRequired waitingForRefresh(PasswordMismatchRecoverySituation recovery) =>
        VaultRefreshCredentialsRequired((cubit.state as VaultLoaded).vault, 'no message', false, recovery);

    test(
      'a refresh waiting for the new password of the server copy: saves here, tries no upload, keeps asking',
      () async {
        await changePasswordOnServer();
        cubit.setState(waitingForRefresh(PasswordMismatchRecoverySituation.remoteFileDiffers));
        _addEntry(file, 'while waiting');
        final checksBefore = server.etagChecks;

        await cubit.save(user);

        expect(cubit.state, isA<VaultRefreshCredentialsRequired>());
        expect(
          (cubit.state as VaultRefreshCredentialsRequired).recovery,
          PasswordMismatchRecoverySituation.remoteFileDiffers,
        );
        expect(server.etagChecks, checksBefore, reason: 'nothing is asked of the server');
        expect(server.uploads, isEmpty);
        expect(uploadPending(), isTrue);
        expect(await _titles(storage.files['user-1/current.kdbx']!.bytes), ['existing', 'while waiting']);
      },
    );

    test('then the new password merges, adopts that password and uploads everything', () async {
      await changePasswordOnServer();
      cubit.setState(waitingForRefresh(PasswordMismatchRecoverySituation.remoteFileDiffers));
      _addEntry(file, 'while waiting');
      await cubit.save(user);

      expect(await submitSyncPassword(cubit, user, newPassword), isTrue);

      expect(cubit.state.runtimeType, VaultLoaded);
      expect(uploadPending(), isFalse);
      expect(await titlesWith(server.uploads.single, newPassword), [
        'existing',
        'from another device',
        'while waiting',
      ], reason: 'uploaded with the new password, not the old one');
    });

    test('a wrong password asks again rather than showing an error, and the right one still works', () async {
      await changePasswordOnServer();
      cubit.setState(waitingForRefresh(PasswordMismatchRecoverySituation.remoteFileDiffers));
      _addEntry(file, 'while waiting');
      await cubit.save(user);

      expect(await submitSyncPassword(cubit, user, 'wrong'), isFalse);
      expect(cubit.state, isA<VaultUploadCredentialsRequired>());
      expect(
        (cubit.state as VaultUploadCredentialsRequired).recovery,
        PasswordMismatchRecoverySituation.remoteFileDiffers,
      );
      expect(server.uploads, isEmpty);
      expect(uploadPending(), isTrue);

      expect(await submitSyncPassword(cubit, user, newPassword), isTrue);
      expect(await titlesWith(server.uploads.single, newPassword), [
        'existing',
        'from another device',
        'while waiting',
      ]);
    });

    test('an ordinary upload that meets a server copy with a new password asks for it', () async {
      await changePasswordOnServer();
      _addEntry(file, 'added');

      await cubit.save(user);

      expect(cubit.state, isA<VaultUploadCredentialsRequired>(), reason: 'not an error that says to restart');
      expect(
        (cubit.state as VaultUploadCredentialsRequired).recovery,
        PasswordMismatchRecoverySituation.remoteFileDiffers,
      );
      expect(uploadPending(), isTrue);

      expect(await submitSyncPassword(cubit, user, newPassword), isTrue);
      expect(await titlesWith(server.uploads.single, newPassword), ['added', 'existing', 'from another device']);
    });

    test('a refresh waiting for the account password: saves here and tries no upload', () async {
      server.failEtagChecksWith = KeeLoginRequiredException();
      cubit.setState(waitingForRefresh(PasswordMismatchRecoverySituation.remoteUserDiffers));
      _addEntry(file, 'while waiting');

      await cubit.save(user);

      expect(cubit.state, isA<VaultRefreshCredentialsRequired>());
      expect(server.etagChecks, 0);
      expect(uploadPending(), isTrue);
      expect(await _titles(storage.files['user-1/current.kdbx']!.bytes), ['existing', 'while waiting']);
    });
  });

  group('the email address was not verified within the grace period', () {
    // The server stops issuing storage tokens. The refresh's sign out used to be dropped, as a state from an operation
    // that started before the vault was closed (closing it is what ends that session), so the vault stayed open and
    // showed that it was refreshing for good, while the email verification page waited unseen behind it.
    test('a refresh signs out to the email verification page', () async {
      server.failDownloadsWith = KeeAccountUnverifiedException();

      await cubit.refresh(user);

      expect(cubit.state, isA<VaultInitial>());
      expect(accountCubit.state, isA<AccountEmailNotVerified>());
      expect(cubit.isSyncing, isFalse);
    });

    test('with unsaved changes, a refresh keeps the vault open and the save that follows signs out', () async {
      _addEntry(file, 'added');
      server.failDownloadsWith = KeeAccountUnverifiedException();
      server.failEtagChecksWith = KeeAccountUnverifiedException();

      await cubit.refresh(user);
      expect(cubit.state, isA<VaultBackgroundError>());
      expect(
        accountCubit.state,
        isA<AccountAuthenticated>().having((s) => s, 'state', isNot(isA<AccountEmailNotVerified>())),
      );

      await cubit.save(user);
      expect(await _titles(storage.files['user-1/current.kdbx']!.bytes), ['added', 'existing']);
      expect(uploadPending(), isTrue, reason: 'uploaded once the email address has been verified');
      expect(cubit.state, isA<VaultInitial>());
      expect(accountCubit.state, isA<AccountEmailNotVerified>());
    });
  });
}
