import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/extension_methods.dart';
import 'package:keevault/password_strength.dart';

import 'package:keevault/locked_vault_file.dart';
import 'package:keevault/vault_backend/exceptions.dart';

import 'credentials/credential_lookup_result.dart';
import 'kdbx_format_factory.dart';
import 'logging/logger.dart';
import 'logging/perf_trace.dart';
import 'storage/vault_storage.dart';
import 'credentials/quick_unlocker.dart';
import 'vault_backend/user.dart';
import 'vault_file.dart';
import 'vault_repair/vault_repairs.dart';

class LocalVaultRepository {
  final QuickUnlocker qu;
  final VaultStorage storage;

  static const _freeUserFolder = 'local_user';
  static const _backupsToKeep = 5;

  LocalVaultRepository(this.qu, {VaultStorage? storage}) : storage = storage ?? createVaultStorage();

  static String _currentKey(User? user) => '${user?.idB64url ?? _freeUserFolder}/current.kdbx';
  static String _stagedKey(User user) => '${user.idB64url}/staged.kdbx';

  // KdbxFormat orchestrates methods for dealing with files and data streams in the form of a kdbx file
  static KdbxFormat kdbxFormat() {
    return createKdbxFormat();
  }

  Future<LockedVaultFile?> _loadFile(String key, [DateTime? ifNewerThan]) async {
    Uint8List kdbxData;
    DateTime persistedDate;
    try {
      if (ifNewerThan != null) {
        final modified = await storage.lastModified(key);
        if (modified == null || !modified.isAfter(ifNewerThan)) {
          return null;
        }
      }
      final stored = await storage.read(key);
      if (stored == null) return null;
      persistedDate = stored.lastModified;
      kdbxData = stored.bytes;
    } catch (e) {
      return null;
    }
    if (kdbxData.isEmpty) return null;
    return LockedVaultFile(kdbxData, persistedDate, null, null, null);
  }

  Future<LocalVaultFile?> _loadLocalFile(
    Future<CredentialLookupResult> Function() getCredentials,
    String key, [
    DateTime? ifNewerThan,
  ]) async {
    final file = await _loadFile(key, ifNewerThan);
    if (file == null) {
      return null;
    }
    final credsLookupResult = await getCredentials();
    if (credsLookupResult.credentials == null) {
      throw KeeLoginRequiredException(quStatus: credsLookupResult.quStatus);
    }
    return await LocalVaultFile.unlock(file.copyWith(credentials: credsLookupResult.credentials));
  }

  Future<RemoteVaultFile?> _loadRemoteFile(
    Future<CredentialLookupResult> Function() getCredentials,
    String key, [
    DateTime? ifNewerThan,
  ]) async {
    final file = await _loadFile(key, ifNewerThan);
    if (file == null) {
      return null;
    }
    final credsLookupResult = await getCredentials();
    if (credsLookupResult.credentials == null) {
      throw KeeLoginRequiredException(quStatus: credsLookupResult.quStatus);
    }
    return await RemoteVaultFile.unlock(file.copyWith(credentials: credsLookupResult.credentials));
  }

  Future<LocalVaultFile?> loadFreeUser(Future<CredentialLookupResult> Function() getCredentials) async {
    final file = await _loadLocalFile(getCredentials, _currentKey(null));
    return file;
  }

  Future<LockedVaultFile?> loadFreeUserLocked() async {
    final file = await _loadFile(_currentKey(null));
    return file;
  }

  Future<LocalVaultFile?> load(User user, Future<CredentialLookupResult> Function() getCredentials) async {
    final file = await _loadLocalFile(getCredentials, _currentKey(user));
    return file;
  }

  Future<LocalVaultFile> createNewKdbxOnStorage(StrengthAssessedCredentials credentialsWithStrength) async {
    final credentials = credentialsWithStrength.credentials;
    final kdbx = kdbxFormat().create(
      credentials,
      'My Kee Vault',
      generator: 'Kee Vault 2',
      header: credentialsWithStrength.createNewKdbxHeader(),
    );
    final saved = await kdbx.save();

    final persistedDate = await storage.write(_currentKey(null), saved);

    final requireFullPasswordPeriod =
        int.tryParse(Settings.getValue<String>('requireFullPasswordPeriod') ?? '60') ?? 60;
    l.d('Will require a full password to be entered every $requireFullPasswordPeriod days');
    // this fails every time cos we don't know the currentuser yet. Remove in 2024 if no unexpected issues crop up.
    // await qu.saveQuickUnlockFileCredentials(credentials,
    //     DateTime.now().add(Duration(days: requireFullPasswordPeriod)).millisecondsSinceEpoch, await kdbx.kdfCacheKey);

    final lockedKdbx = LockedVaultFile(saved, persistedDate, credentials, null, null);
    // Potentially could use the output of create() above instead of unlocking again but
    // this extra work does also act as a sanity check to fail early if something has
    // gone wrong with the credentials or initial KDBX storage so the one-off performance
    // gain is probably not worth even thinking about in any more detail.
    final loadedKdbx = await kdbxFormat().read(saved, credentials);
    return LocalVaultFile(
      VaultFileVersions(current: loadedKdbx, remoteMergeTargetLocked: lockedKdbx),
      DateTime.now(),
      lockedKdbx.persistedAt,
      loadedKdbx.body.rootGroup.uuid.uuid,
      null,
      null,
    );
  }

  Future<bool> localFreeExists() async {
    return await storage.exists(_currentKey(null));
  }

  Future<void> create(User user, LockedVaultFile lockedKdbx) async {
    await storage.write(_currentKey(user), lockedKdbx.kdbxBytes);
  }

  Future<void> createQUCredentials(Credentials credentials, KdbxFile file) async {
    final requireFullPasswordPeriod =
        int.tryParse(Settings.getValue<String>('requireFullPasswordPeriod') ?? '60') ?? 60;
    l.d('Will require a full password to be entered every $requireFullPasswordPeriod days');
    await qu.saveQuickUnlockFileCredentials(
      credentials,
      DateTime.now().add(Duration(days: requireFullPasswordPeriod)).millisecondsSinceEpoch,
      await file.kdfCacheKey,
    );
  }

  /// Merges [remote] into the version of [local] that was last saved, stores the result and returns it as pending
  /// changes. Stage timings go to [trace] when one is given.
  Future<VaultFileVersions> merge(User user, LocalVaultFile local, RemoteVaultFile remote, {PerfTrace? trace}) async {
    final currentKey = _currentKey(user);
    final firstKdbx = await local.files.remoteMergeTarget;
    if (firstKdbx == null) {
      throw Exception("Missing remote merge target. Can't proceed with merge.");
    }
    final secondKdbx = remote.kdbx;
    trace?.mark('open merge target');
    Uint8List kdbxData;
    KdbxFile finalKdbx;
    try {
      final context = await firstKdbx.mergeInSlices(secondKdbx);
      trace?.mark('merge');
      // Says whether the other copy really had anything new. Nothing new after a remote version change that we did not
      // expect points at our own sync bookkeeping rather than another device.
      trace?.note('changed objects', context.changes.length);
      finalKdbx = firstKdbx;
      kdbxData = await kdbxFormat().save(firstKdbx);
      trace?.mark('serialise');
    } on KdbxUnsupportedException catch (e) {
      final backupKey = '${user.idB64url}/backup-${DateTime.now().millisecondsSinceEpoch}.kdbx';
      l.w(
        'Merge from remote failed! Most likely this is due to the user resetting their account on another device and then signing in to this device AND they reset their password to the same as it was before. We will create a backup file at $backupKey just in case manual recovery becomes critical. Detailed reason: ${e.hint}',
      );
      await storage.copy(currentKey, backupKey);
      await pruneBackups(user);
      finalKdbx = secondKdbx;
      kdbxData = await kdbxFormat().save(secondKdbx);
    }

    final persistedTime = await storage.write(currentKey, kdbxData);
    VaultRepairs.trackPersisted(finalKdbx);
    trace?.mark('store');
    trace?.note('bytes', kdbxData.length);

    // finalKdbx.credentials were updated by the KDBX library to match the set with the latest modifiedAt timestamp
    return local.files.copyWithMergeResult(
      finalKdbx,
      LockedVaultFile(kdbxData, persistedTime, finalKdbx.credentials, null, null),
      LockedVaultFile(kdbxData, persistedTime, finalKdbx.credentials, null, null),
    );
  }

  /// Keeps only the newest few merge-failure backups so they cannot accumulate indefinitely.
  @visibleForTesting
  Future<void> pruneBackups(User user) async {
    try {
      final keys = await storage.list('${user.idB64url}/backup-');
      // The names contain a millisecond timestamp, which is not fixed width in the very long term
      int stamp(String key) => int.tryParse(RegExp(r'backup-(\d+)\.kdbx$').firstMatch(key)?.group(1) ?? '') ?? 0;
      keys.sort((a, b) => stamp(b).compareTo(stamp(a)));
      for (final old in keys.skip(_backupsToKeep)) {
        await storage.delete(old);
      }
    } catch (e) {
      l.w('Failed to prune old vault backups', error: e);
    }
  }

  Future<void> stageUpdate<T>(User user, T vaultFile) async {
    Uint8List bytes;
    if (vaultFile is LockedVaultFile) {
      l.d('staging LockedVaultFile');
      bytes = vaultFile.kdbxBytes;
    } else if (vaultFile is RemoteVaultFile) {
      l.d('staging RemoteVaultFile');
      bytes = await kdbxFormat().save(vaultFile.kdbx);
    } else {
      throw Exception('Invalid object passed to stageUpdate');
    }

    // Repairs are not tracked here: a staged copy is read (and repaired) again and merged into the vault, and that save
    // or merge reports them, once
    await storage.write(_stagedKey(user), bytes);
    l.d('staging complete');
  }

  Future<RemoteVaultFile?> loadStagedUpdate(
    User user,
    Future<CredentialLookupResult> Function() getCredentials,
    DateTime ifNewerThan,
  ) async {
    return await _loadRemoteFile(getCredentials, _stagedKey(user), ifNewerThan);
  }

  Future<void> removeStagedUpdate(User user) async {
    try {
      await storage.delete(_stagedKey(user));
    } on Exception {
      // can fail if OS/hardware failure has caused the file to be already deleted but that's OK
    }
  }

  Future<bool> hasStagedUpdate(User user) async {
    try {
      final exists = await storage.exists(_stagedKey(user));
      return exists;
    } on Exception {
      // maybe can fail but that's OK, just assume does not exist since are unlikely to be able to do anything with it anyway
    }
    return false;
  }

  Future<void> remove(User user) async {
    try {
      await storage.delete(_currentKey(user));
    } on Exception {
      // can fail if OS/hardware failure has caused the file to be already deleted but that's OK
    }
    try {
      await storage.delete(_stagedKey(user));
    } on Exception {
      // can fail if OS/hardware failure has caused the file to be already deleted but that's OK
    }
  }

  Future<bool> removeFreeUser() async {
    try {
      await storage.delete(_currentKey(null));
      return true;
    } on Exception {
      // can fail if OS/hardware failure has caused the file to be already deleted but that's OK
    }
    return false;
  }

  Future<KdbxFile> beforeSave(
    KdbxFile file,
    Future<KdbxFile> Function(KdbxFile vaultFile) applyAndConsumePendingAutofillAssociations,
  ) async {
    // Nothing else is written to the vault as a side effect of saving it: settings stored in it are only changed when
    // the user changes them, so a save can never undo a settings change that another device has made.
    return await applyAndConsumePendingAutofillAssociations(file);
  }

  Future<LocalVaultFile> save(
    User? user,
    LocalVaultFile vault,
    Future<KdbxFile> Function(KdbxFile vaultFile) applyAndConsumePendingAutofillAssociations,
  ) async {
    final trace = PerfTrace('local save');
    final pending = await vault.files.pending;
    if (pending != null) {
      // In one piece: the result replaces the open vault, so a change made to it during a pause would be lost
      pending.merge(vault.files.current);
      trace.mark('merge into pending');
    }
    final kdbxToSave = await beforeSave(pending ?? vault.files.current, applyAndConsumePendingAutofillAssociations);
    trace.mark('prepare');
    final dirtyBeforeSave = Set.of(kdbxToSave.dirtyObjects);
    final Uint8List kdbxData;
    try {
      kdbxData = await kdbxFormat().save(kdbxToSave);
    } catch (_) {
      // kdbx.dart can clear the dirty marks before it fails, and nothing has been stored
      dirtyBeforeSave.forEach(kdbxToSave.dirtyObject);
      trace.finish('failed to serialise');
      rethrow;
    }
    trace.mark('serialise');
    final DateTime persistedTime;
    try {
      persistedTime = await storage.write(_currentKey(user), kdbxData);
    } catch (_) {
      // Serialising the file marked it as saved but nothing reached storage, so it must still count as having
      // unsaved changes or the app (and auto-lock in particular) would believe that there is nothing left to save.
      dirtyBeforeSave.forEach(kdbxToSave.dirtyObject);
      trace.finish('failed to store');
      rethrow;
    }
    trace.mark('store');
    trace.note('bytes', kdbxData.length);
    trace.finish();
    VaultRepairs.trackPersisted(kdbxToSave);
    final files = VaultFileVersions(
      current: kdbxToSave,
      remoteMergeTargetLocked: LockedVaultFile(kdbxData, persistedTime, kdbxToSave.credentials, null, null),
    );
    return LocalVaultFile(files, persistedTime, persistedTime, vault.uuid, null, null);
  }

  Future<LocalVaultFile?> tryAutofillMerge(User? user, Credentials creds, LocalVaultFile vault) async {
    final userFolder = user?.idB64url ?? _freeUserFolder;
    final keyAutofill = '$userFolder/autofill.kdbx';

    if (!(await storage.exists(keyAutofill))) {
      // normal happy path - nothing to merge from recent autofill activity
      return null;
    }
    l.d('merging current vault from autofill source');

    try {
      final autofillData = (await storage.read(keyAutofill))?.bytes;
      if (autofillData == null || autofillData.isEmpty) return null;
      final autofillLocked = LockedVaultFile(autofillData, DateTime.now(), creds, null, null);
      final autofill = await LocalVaultFile.unlock(autofillLocked);

      // pending may be valid and latest data if user has recently downloaded new
      // data from remote while they had dirty changes locally. If we ignore it,
      //user will lose that new remote data because we will have recorded that it
      //was already applied and ready for them to save once they have finished
      //their current edits. We can't preserve their current edits while
      //simultaneously accepting edits from their autofill activity. That's
      //something that a background service might be able to achieve if Apple
      //and Google are able to offer a suitable API.
      final kdbxToMergeInto = (await vault.files.pending) ?? vault.files.current;

      await kdbxToMergeInto.mergeInSlices(autofill.files.current);
      final kdbxData = await kdbxFormat().save(kdbxToMergeInto);

      final persistedTime = await storage.write(_currentKey(user), kdbxData);
      VaultRepairs.trackPersisted(kdbxToMergeInto);
      final files = VaultFileVersions(
        current: kdbxToMergeInto,
        remoteMergeTargetLocked: LockedVaultFile(kdbxData, persistedTime, kdbxToMergeInto.credentials, null, null),
      );
      return LocalVaultFile(files, persistedTime, persistedTime, vault.uuid, null, null);
    } finally {
      // delete the autofill data no matter what, otherwise we'll be stuck in
      // a loop if a bug in autofill creates an invalid state.
      await storage.delete(keyAutofill);
    }
  }
}
