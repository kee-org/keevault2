import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

import 'package:bloc/bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_persistent_queue/flutter_persistent_queue.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/config/platform.dart';
import 'package:keevault/config/synced_app_settings.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/generator_profiles_cubit.dart';
import 'package:keevault/extension_methods.dart';
import 'package:keevault/generated_password_backups.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/locked_vault_file.dart';
import 'package:keevault/password_mismatch_recovery_situation.dart';
import 'package:keevault/password_strength.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/credentials/quick_unlock/quick_unlock_backend.dart';
import 'package:keevault/vault_backend/exceptions.dart';
import 'package:keevault/vault_backend/user.dart';
import 'package:keevault/model/password_generator_profile.dart';
import 'package:keevault/vault_settings/vault_generator_presets.dart';
import 'package:keevault/vault_settings/vault_settings.dart';
import 'package:keevault/web/kv1_recovery.dart';
import 'package:matomo_tracker/matomo_tracker.dart';

import '../async_helpers.dart';
import '../credentials/credential_lookup_result.dart';
import '../remote_vault_repository.dart';
import '../user_repository.dart';
import '../vault_file.dart';
import '../device_approval/device_approval_payload.dart';
import '../kdf_cache.dart';
import '../kee_clipboard.dart';
import '../logging/logger.dart';
import '../logging/perf_trace.dart';
import '../sync_record.dart';
import '../vault_work/vault_work.dart';
import 'vault_sync_queue.dart';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/model/entry.dart';

import 'account_cubit.dart';
import 'autocomplete_cubit.dart';

part 'vault_state.dart';

class VaultCubit extends Cubit<VaultState> implements Kv1RecoveryVault {
  final RemoteVaultRepository _remoteVaultRepo;
  final LocalVaultRepository _localVaultRepo;
  final UserRepository _userRepo;
  final QuickUnlocker _qu;
  final EntryCubit _entryCubit;
  final GeneratorProfilesCubit _generatorProfilesCubit;
  final AutocompleteCubit _autocompleteCubit;
  PersistentQueue? _persistentQueueAfAssociations;
  final bool Function() isAutofilling;
  bool autoFillMergeAttemptDue = true;
  final AccountCubit _accountCubit;

  VaultCubit(
    this._userRepo,
    this._qu,
    this._remoteVaultRepo,
    this._localVaultRepo,
    this._entryCubit,
    this.isAutofilling,
    this._generatorProfilesCubit,
    this._accountCubit,
    this._autocompleteCubit, {
    this.onFreeVaultSaved,
    this.onVaultSaved,
  }) : super(const VaultInitial());

  /// Save, upload, refresh and the merges run one at a time (see [VaultSyncQueue])
  final VaultSyncQueue _sync = VaultSyncQueue();

  /// Counts the times the open vault has been closed (locked, signed out or removed). Each operation run in turn
  /// remembers the session it started in (see [_runInSession]), so that one that is still running when the vault is
  /// closed cannot change what the user sees afterwards: a sync error would otherwise replace the unlock screen.
  int _session = 0;
  static final Object _sessionZoneKey = Object();

  /// Called whenever the open vault is closed. The entry open in the editor belongs to that vault and holds its
  /// secrets, so it is forgotten too, with any changes to it (callers that must keep them, like [autoLock], commit them
  /// first). Otherwise the wide layout would show it over the next vault that is opened, even another account's.
  void _endSession() {
    _session++;
    _entryCubit.clear();
  }

  /// Whether the caller runs inside an operation that started before the vault was last closed
  bool get _inEndedSession {
    final started = Zone.current[_sessionZoneKey];
    return started != null && started != _session;
  }

  /// Whether the vault has been closed since the operation that calls this started, even if it has been opened again
  bool get _closedSinceStarted => state is! VaultLoaded || _inEndedSession;

  /// [VaultSyncQueue.run], in the session that is current when [task] starts, or in [session] when given: the session
  /// of an earlier operation that [task] continues, so it counts as closed if the vault was closed in between. One run
  /// from inside another operation is part of that one, so it stays in the session that operation started in.
  Future<T> _runInSession<T>(String name, Future<T> Function() task, {int? session}) {
    if (_sync.isInsideActiveTask) return _sync.run(name, task);
    return _sync.run(name, () => runZoned(task, zoneValues: {_sessionZoneKey: session ?? _session}));
  }

  /// Ignores the states that an operation reports after the vault it worked on was closed (see [_session])
  @override
  void emit(VaultState state) {
    if (_inEndedSession) {
      l.w('Ignored ${state.runtimeType} from an operation that started before the vault was closed');
      return;
    }
    super.emit(state);
    // A save can continue with a new copy of the vault, which the entry being edited must then belong to
    if (state is VaultLoaded) _entryCubit.followVault(state.vault.files.current);
  }

  /// Whether a save, upload, refresh or merge is running or waiting to run
  bool get isSyncing => _sync.isBusy;

  /// States that only exist while an operation is running. One of these left behind after the operation has finished
  /// would refuse every later save (see [_leaveTransientState]). The states that wait for the user's password
  /// ([VaultSyncCredentialsRequired]) are not transient: they stay until the password is entered.
  static bool _isTransientState(VaultState s) => s is VaultSaving || s is VaultRefreshing;

  /// Runs [task] in turn (see [VaultSyncQueue]). Whatever happens, the vault is not left in a transient state
  /// afterwards: an unexpected error is shown as a [VaultBackgroundError] that offers to retry, and is passed on only
  /// when [rethrowErrors] is true (a save, whose callers need to know that it failed). [session] is as for
  /// [_runInSession].
  Future<void> _runSync(String name, Future<void> Function() task, {bool rethrowErrors = false, int? session}) {
    return _runInSession(name, session: session, () async {
      try {
        await task();
      } on KeeLoginFailedMITMException {
        // The zone error handler explains this one itself
        rethrow;
      } catch (e, st) {
        l.e('Vault $name failed unexpectedly: ${e.runtimeType}', error: e, stackTrace: st);
        // Keep a more specific message that the operation has already shown
        if (state is! VaultBackgroundError) _emitRetryableError(CurrentStrings.current.vaultSyncFailed);
        if (rethrowErrors) rethrow;
      } finally {
        _leaveTransientState(name);
      }
    });
  }

  /// See [_isTransientState]
  void _leaveTransientState(String operation) {
    final s = state;
    if (!_isTransientState(s)) return;
    l.w('Vault $operation finished without leaving the ${s.runtimeType} state');
    emit(VaultLoaded((s as VaultLoaded).vault));
  }

  /// Shows an error that [retrySync] can recover from, if the vault is still open
  void _emitRetryableError(String message) {
    final s = state;
    if (s is! VaultLoaded) return;
    emit(VaultBackgroundError(s.vault, message, true, retryable: true));
  }

  /// Tries again after an error: saves when there is anything to save, otherwise synchronises with the server, which
  /// also uploads anything that was saved here but not uploaded yet. The error's Retry action calls this.
  Future<void> retrySync(User? user) async {
    final s = state;
    if (s is! VaultLoaded) return;
    if (user == null || s.vault.files.current.isDirty || s.vault.hasPendingChanges) {
      await saveFromUser(user);
      return;
    }
    await _runSync('retry', () => _refresh(user));
  }

  /// [save] for the Save buttons. A failure is shown only as the error state, which says what happened and offers to try
  /// again: passing it on would also reach the app's handler for unexpected errors, whose dialog tells the user to
  /// restart the app.
  Future<void> saveFromUser(User? user) async {
    try {
      await save(user);
    } on KeeLoginFailedMITMException {
      // The unexpected error handler explains this one itself
      rethrow;
    } catch (_) {
      // Already logged and shown by save
    }
  }

  Future<void> _generatorPresetsWrites = Future<void>.value();

  /// Stores the device's password generator presets in the open vault and saves it as a user edit does
  /// ([applyExternalChange]), after any earlier store has finished, and waits for a busy vault for up to 30 seconds.
  /// Returns false when they were not stored: no vault is open, the app is in autofill mode, the vault stayed busy, or
  /// the save failed (the change stays in the open vault and goes with the next save). The app sets this as
  /// [GeneratorProfilesCubit.vaultWriter], as the vault is the source of truth for the presets.
  Future<bool> storeGeneratorPresets() {
    final result = _generatorPresetsWrites.then((_) => _storeGeneratorPresetsNow());
    _generatorPresetsWrites = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<bool> _storeGeneratorPresetsNow() async {
    if (isAutofilling()) return false;
    final deadline = DateTime.now().add(const Duration(seconds: 30));
    while (true) {
      final current = state;
      if (current is! VaultLoaded) return false;
      if (!isBusyState(current)) break;
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero || !await _waitUntilNotBusy(remaining)) return false;
    }
    final presets = PasswordGeneratorProfileSettings.fromStorage();
    if (VaultGeneratorPresets.effective((state as VaultLoaded).vault.files.current)?.settings == presets) return true;
    try {
      await applyExternalChange<void>((file) => VaultGeneratorPresets.write(file, presets));
      return true;
    } on VaultExternalChangeRefused {
      return false;
    } catch (e) {
      l.w('The password generator presets could not be saved in the vault: ${e.runtimeType}');
      return false;
    }
  }

  /// Called after every local save that is not the auto-lock's own, whatever caused it: the save button, a save
  /// shortcut, an autofill association, or a change from the browser extension (including anything it writes, such as
  /// a record of a generated password). The app uses it to restart the idle auto-lock timer, because a vault that is
  /// being written to is in use even when nobody is touching the app's own UI.
  final void Function()? onVaultSaved;

  /// Called after a free (no account) vault has been saved on this device, so that the web build can track whether the
  /// vault has changed since it was last exported.
  final void Function()? onFreeVaultSaved;

  LocalVaultFile? get currentVaultFile {
    final VaultState currentState = state;
    if (currentState is VaultLoaded) {
      return currentState.vault;
    } else {
      return null;
    }
  }

  void initAutofillPersistentQueue(String uuid) {
    if (KeeVaultPlatform.isAndroid) {
      _persistentQueueAfAssociations = PersistentQueue(
        'keevaultpendingautofillassociations-$uuid',
        flushAt: 1000000,
        flushTimeout: const Duration(days: 10000),
      );
    }
  }

  void _updateAutocompleteUsernames(KdbxFile kdbxFile) {
    _autocompleteCubit.setUsernames(kdbxFile.allUsernames);
  }

  Future<void> _applyAutofillPersistentQueueItems(List<dynamic> list, LinkedHashMap<String, KdbxEntry> entries) async {
    for (var item in list) {
      final entryUuid = item['entry'];
      final domain = item['domain'];
      final scheme = item['scheme'];
      final appId = item['appId'];
      final entry = entries['$entryUuid'];
      if (entry == null) continue;

      if (domain?.isNotEmpty ?? false) {
        entry.addAutofillUrl(domain, scheme);
      }
      if (appId?.isNotEmpty ?? false) {
        entry.addAndroidPackageName(appId);
      }
    }
  }

  Future<void> addAutofillPersistentQueueItem(dynamic item) async {
    if (_persistentQueueAfAssociations != null) {
      await _persistentQueueAfAssociations!.ready;
      await _persistentQueueAfAssociations!.push(item);
    }
  }

  Future<KdbxFile> applyAndConsumePendingAutofillAssociations(KdbxFile kdbxFile) async {
    if (_persistentQueueAfAssociations != null) {
      // We need to reinitialise the queue because changes may have been made by the autofill
      // operation in another thread.
      await _persistentQueueAfAssociations!.reinitialise();
      await _persistentQueueAfAssociations!.ready;
      await _persistentQueueAfAssociations!.flush((List<dynamic> list) async {
        l.i('${list.length} pending autofill associations found');
        await _applyAutofillPersistentQueueItems(list, kdbxFile.body.rootGroup.getAllEntries());
      });
    }
    return kdbxFile;
  }

  // We may have no password, etc. but must at least know which user we are working with
  Future<void> startupFreeMode(String? overridePassword) async {
    if (state is! VaultInitial) return;

    l.d('starting vault cubit (free mode)');
    Credentials? creds;

    Future<CredentialLookupResult> credentialProvider() async {
      return await loadLocalUserQuickUnlockFileCredentialsIfNotSupplied(creds);
    }

    if (overridePassword != null) {
      l.d('we have a password explicitly supplied');
      final protectedValue = ProtectedValue.fromString(overridePassword);
      creds = Credentials(protectedValue);
    }

    LocalVaultFile? localFile;

    try {
      l.d('attempting to open a local vault');
      emit(const VaultOpening());
      localFile = await _localVaultRepo.loadFreeUser(credentialProvider);
    } on KeeLoginRequiredException {
      // User supplied no password and none was found in QU (or QU failed for some reason)
      emit(const VaultLocalFileCredentialsRequired('no message', false));
      return;
    } on KdbxInvalidKeyException {
      // User entered incorrect password, possibly because local KDBX file was changed without QU data being changed (maybe due to a system crash recently)
      emit(VaultLocalFileCredentialsRequired('no message', overridePassword != null));
      return;
    } on Exception {
      emitError('Kee Vault startup failed. Could not load your local vault from your device.', forceNotLoaded: true);
      return;
    }
    if (localFile == null) {
      emitError('Kee Vault startup failed. Could not load your local vault from your device.', forceNotLoaded: true);
      return;
    } else {
      await emitVaultLoaded(localFile, null, safe: false);
    }
    l.d('vault cubit (free mode) started');
  }

  // We may have no password, etc. but must at least know which user we are working with
  Future<void> startup(User user, String? overridePassword) async {
    if (state is! VaultInitial) return;

    l.d('starting vault cubit');
    Credentials? creds;

    Future<CredentialLookupResult> credentialProvider() async {
      return await loadQuickUnlockFileCredentialsIfNotSupplied(creds, user);
    }

    if (overridePassword != null) {
      l.d('we have a password explicitly supplied');
      final protectedValue = ProtectedValue.fromString(overridePassword);
      final key = protectedValue.hash;
      await user.attachKey(key);
      creds = Credentials(protectedValue);
    }

    LocalVaultFile? localFile;
    bool importRequired = false;

    try {
      l.d('attempting to open a local vault');
      emit(const VaultOpening());

      final storageIoResult = await waitConcurrently<LocalVaultFile?, bool>(
        _localVaultRepo.load(user, credentialProvider),
        _localVaultRepo.localFreeExists(),
      );
      localFile = storageIoResult.item1;
      importRequired = await manageLocalFreeFileImport(storageIoResult.item2);
    } on KeeLoginRequiredException {
      // User supplied no password and none was found in QU (or QU failed for some reason)
      emit(const VaultLocalFileCredentialsRequired('no message', false));
      return;
    } on KdbxInvalidKeyException {
      // User entered incorrect password, possibly because local KDBX file was changed without QU data being changed (maybe due to a system crash recently)
      emit(VaultLocalFileCredentialsRequired('no message', overridePassword != null));
      return;
    } on Exception {
      emitError('Kee Vault startup failed. Could not load your local vault from your device.', forceNotLoaded: true);
      return;
    }
    if (localFile == null) {
      // This should only happen when we have been supplied a new signin password by the user but
      // rarely might happen if app crashed or network failed during initial download (for example)
      l.d('local vault not found');

      // If we have no supplied credentials, we can try from QU
      if (creds == null) {
        await _userRepo.setQuickUnlockUser(user);
        creds = await _qu.loadQuickUnlockFileCredentials();
      }

      // If we still have no known credentials, we can't unlock the remote database so must ask user for a remote password
      if (creds == null) {
        emit(const VaultDownloadCredentialsRequired('no message', false));
        return;
      }
      // We end up testing for local free vault on disk a 2nd time but not a high
      // priority to improve this performance because this branch executes very rarely.
      await download(user, kdbxCredentials: creds);
      // Exceptions are handled within download() or so serious that we can't do anything meaningful with them.
    } else {
      try {
        l.d('local vault found; looking for any update pending from the last time we were running');
        LocalVaultFile? loadedFile;
        final pendingUpdateFile = await _localVaultRepo.loadStagedUpdate(
          user,
          credentialProvider,
          localFile.persistedAt,
        );
        if (pendingUpdateFile != null) {
          l.d('found a pending update from remote for local file');
          final newFile = await update(user, localFile, pendingUpdateFile);
          if (newFile != null) {
            loadedFile = newFile;
          }
        } else {
          l.d('no update for local file is pending');
          loadedFile = localFile;
        }
        if (loadedFile == null) {
          return;
        }
        if (importRequired) {
          l.i('opened; import is required');
          final localFreeFile = await _localVaultRepo.loadFreeUserLocked();
          if (localFreeFile == null) {
            emitError(
              'Import of existing data failed. We found some but then it went away while we were processing it. Please check for storage failures on your device and restore from a backup if necessary. Restart this app when you have checked this.',
              forceNotLoaded: true,
            );
            return;
          }
          await importKdbx(loadedFile, localFreeFile, loadedFile.files.current.credentials, false, false);
          return;
        } else {
          await emitVaultLoaded(loadedFile, user, safe: false);
        }
      } on KdbxInvalidKeyException {
        // This can happen if the remote file has new credentials. We'll have to try again with different user supplied passwords for the local and remote files.
        emit(VaultRemoteFileCredentialsRequired(localFile, false));
        return;
      } on Exception catch (e, stack) {
        l.e("Kee Vault startup failed. Couldn't apply a pending change to your local vault: $e \n\n stack: $stack");
        emitError(
          "Kee Vault startup failed. Sorry, we couldn't apply a pending change to your local vault for some unexpected reason. Please navigate to the Help menu item and then Share your application logs with us so that we can discuss and advise what to do next. If you have your Kee Vault on other devices, we recommend disconnecting them from the internet and exporting your vault to a KDBX file now, especially if you do not have a recent backup. We are likely to be able to restore all or most of your data but this may take a significant amount of time so the sooner you contact us to explain the details of what may have triggered the problem and share the error logs with us, the sooner we'll get you back up and running.",
          forceNotLoaded: true,
        );
        return;
      }
    }
    l.d('vault cubit started');
  }

  Future<bool> hasPendingUpdateFile(User user) async {
    return await _localVaultRepo.hasStagedUpdate(user);
  }

  Future<void> deletePendingUpdateFile(User user) async {
    return await _localVaultRepo.removeStagedUpdate(user);
  }

  Future<void> emitVaultLoaded(
    LocalVaultFile vault,
    User? user, {
    bool immediateRemoteRefresh = true,
    required bool safe,
  }) async {
    _updateAutocompleteUsernames(vault.files.current);
    if (user?.subscriptionStatus == AccountSubscriptionStatus.expired ||
        user?.subscriptionStatus == AccountSubscriptionStatus.freeTrialAvailable) {
      return;
    }
    final rootGroup = vault.files.current.body.rootGroup;
    initAutofillPersistentQueue(rootGroup.uuid.uuidUrlSafe);
    if (isAutofilling()) {
      // Make sure that any previous autofill operations have their adjustments
      // applied before we present the entry list or entry saving interface to the user.
      await _persistentQueueAfAssociations?.ready;
      final pendingItems = (await _persistentQueueAfAssociations?.toList());
      if (pendingItems != null) {
        l.i('${pendingItems.length} pending autofill associations found');
        // It's OK that we only apply these to the current vault file (and not the remoteMergeTarget)
        // because we don't perform any remote update operations while in autofill mode.
        await _applyAutofillPersistentQueueItems(pendingItems, rootGroup.getAllEntries());
      }
    }
    if (safe) {
      final emitted = safeEmitLoaded(vault);
      if (!emitted) return;
    } else {
      emit(VaultLoaded(vault));
    }
    await _adoptGeneratorPresets(vault.files.current, mayWrite: !isAutofilling());
    if (user != null && !isAutofilling() && immediateRemoteRefresh) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await refresh(user);
      });
    }
  }

  /// Makes the device's copy of the password generator presets match the vault's ([SyncedAppSettings]). Never fails.
  Future<void> _adoptGeneratorPresets(KdbxFile file, {required bool mayWrite}) async {
    try {
      // A change that it makes to [file] (see there) is stored by the next save
      await SyncedAppSettings.adoptGeneratorPresets(_generatorProfilesCubit, file, mayWrite: mayWrite);
    } catch (e, st) {
      l.w('Could not update the password generator presets from the vault', error: e, stackTrace: st);
    }
  }

  void emitError(String message, {bool toast = false, bool forceNotLoaded = false}) {
    if (!forceNotLoaded && state is VaultLoaded) {
      emit(VaultBackgroundError((state as VaultLoaded).vault, message, toast));
    } else {
      emit(VaultError(message));
    }
  }

  void emitKeeMissingPrimaryDBExceptionError() {
    const message =
        "Couldn't find your Kee Vault. Probably there is an incomplete account reset in progress. Please close this app and sign in to Kee Vault using a different device or your web browser. Once you can see your vault there, save it, sign out and then open this app again and everything should be working.";
    l.e(message);
    emitError(message, forceNotLoaded: true);
  }

  Future<void> changeLocalPasswordFromRemote(User user, String pass) async {
    if (state is! VaultRemoteFileCredentialsRequired) return;
    final vState = state as VaultRemoteFileCredentialsRequired;
    l.d('trying user-supplied new master password to access updated remote KDBX file');
    Credentials? creds;

    final protectedValue = ProtectedValue.fromString(pass);
    creds = Credentials(protectedValue);
    LocalVaultFile? newFile;

    try {
      l.d('loading the pending update locked with new master password');
      final pendingUpdateFile = await _localVaultRepo.loadStagedUpdate(user, () async {
        return CredentialLookupResult(credentials: creds, quStatus: QUStatus.unknown);
      }, vState.vaultLocal.persistedAt);
      if (pendingUpdateFile != null) {
        l.d('applying pending update from remote to local file');
        newFile = await update(user, vState.vaultLocal, pendingUpdateFile);
      } else {
        l.w(
          'pending update disappeared while user was entering password. No idea how this can happen but nothing we can do now except move on.',
        );
        newFile = vState.vaultLocal;
      }
    } on KdbxInvalidKeyException {
      // User must have got the new password wrong
      emit(VaultRemoteFileCredentialsRequired(vState.vaultLocal, true));
      return;
    } on Exception {
      emitError('Failed to update password from remote KDBX file', forceNotLoaded: true);
      return;
    }

    if (newFile == null) {
      l.e(
        'Unexpected error applying new password from remote. This app instance may now be broken but we'
        'll try just sticking with the current version just in case that works.',
      );
      newFile = vState.vaultLocal;
    }
    l.d('applying user-supplied new master password to account User');
    final key = protectedValue.hash;
    await user.attachKey(key);
    l.d('Updating QU with newly successful password');
    final requireFullPasswordPeriod =
        int.tryParse(Settings.getValue<String>('requireFullPasswordPeriod') ?? '60') ?? 60;
    l.d('Will require a full password to be entered every $requireFullPasswordPeriod days');
    await _qu.saveQuickUnlockUserPassKey(user.passKey);
    await _qu.saveQuickUnlockFileCredentials(
      creds,
      DateTime.now().add(Duration(days: requireFullPasswordPeriod)).millisecondsSinceEpoch,
      await newFile.files.current.kdfCacheKey,
    );

    await emitVaultLoaded(newFile, user, safe: false);
  }

  Future<void> download(
    User user, {
    StrengthAssessedCredentials? credentialsWithStrength,
    Credentials? kdbxCredentials,
  }) async {
    try {
      l.d('downloading remote file');
      emit(const VaultDownloading());
      LockedVaultFile downloadedFile;
      kdbxCredentials ??= credentialsWithStrength?.credentials;
      try {
        downloadedFile = await _remoteVaultRepo.downloadWithoutEtagCheck(user, kdbxCredentials);
      } on KeeMissingPrimaryDBException {
        // auto-recover by creating a new Kdbx file
        // We can't do this if we didn't have a copy of the user's master password
        // for strength calculation so we would have to ask them to type it again
        if (credentialsWithStrength == null) {
          emit(const VaultDownloadCredentialsRequired('no message', false));
          return;
        }
        try {
          downloadedFile = await _remoteVaultRepo.create(user, credentialsWithStrength);
        } on Exception {
          emit(
            const VaultError(
              'We were unable to complete the setup of your Kee Vault. Please close the app and try again later.',
            ),
          );
          return;
        }
      }
      final prefs = await SharedPreferences.getInstance();
      // The etag and version can be null if the auto-recovery from a missing primary vault file path was followed
      // above but normally they will be set
      await SyncRecord.remember(
        prefs,
        user,
        etag: downloadedFile.etag,
        versionId: downloadedFile.versionId,
        bytes: downloadedFile.kdbxBytes,
      );
      l.d('creating new local file from downloaded file');
      final storageIoResult = await waitConcurrently<void, bool>(
        _localVaultRepo.create(user, downloadedFile),
        _localVaultRepo.localFreeExists(),
      );
      final importRequired = await manageLocalFreeFileImport(storageIoResult.item2);
      l.d('opening (unlocking) the new local file');
      emit(const VaultOpening());
      final vaultFile = await LocalVaultFile.unlock(downloadedFile);
      await _localVaultRepo.createQUCredentials(downloadedFile.credentials!, vaultFile.files.current);

      if (importRequired) {
        l.i('opened; import is required');
        final localFreeFile = await _localVaultRepo.loadFreeUserLocked();
        if (localFreeFile == null) {
          emitError(
            'Import of existing data failed. We found some but then it went away while we were processing it. Please check for storage failures on your device and restore from a backup if necessary. Restart this app when you have checked this.',
            forceNotLoaded: true,
          );
          return;
        }
        await importKdbx(vaultFile, localFreeFile, kdbxCredentials, false, false);
      } else {
        l.d('opened');
        await emitVaultLoaded(vaultFile, user, immediateRemoteRefresh: false, safe: false);
      }
    } on KeeLoginRequiredException {
      emit(const VaultDownloadCredentialsRequired('no message', false));
    } on KdbxInvalidKeyException catch (e, s) {
      throw KeeException(
        'Remote KDBX not in sync with account password. Please report this to Kee Vault support. While waiting for help, you may be able to resolve the problem by using a different device to change your Kee Vault password again.',
        e,
        s,
      );
    } on KeeLoginFailedMITMException {
      rethrow;
    } on KeeServiceTransportException catch (e) {
      final message = e.handle('Download error');
      emitError(message, forceNotLoaded: true);
    } on KeeMissingPrimaryDBException {
      emitKeeMissingPrimaryDBExceptionError();
      return;
    } on KeeSubscriptionExpiredException {
      emitError(CurrentStrings.current.expiredWhileSignedIn, forceNotLoaded: true);
      return;
    } on KeeAccountUnverifiedException {
      handleEmailVerificationError();
      return;
    } on Exception catch (e) {
      final message = 'Download error.There may be more information in this message: $e';
      l.e(message);
      emitError(message, forceNotLoaded: true);
    }
  }

  /// The "Unlock with ..." button. Where reading the stored credentials needs a user action (web, Windows, Linux) this
  /// is that action; then opens the local vault as before. Returns false if the vault did not open.
  Future<bool> openLocalWithQuickUnlock(User? user) async {
    if (_qu.readNeedsUserAction) {
      await _qu.unlockWithUserAction(user?.id ?? _qu.localUserMagicString);
    }
    return openLocal(user, null);
  }

  /// Approver side ("Approve from your phone"): the credentials of the open vault, packed for an approved sign-in on
  /// another device. Null when no vault is open, the account is incomplete, or the open vault's key derivation result
  /// is not in the cache (which only a successful open puts there).
  Future<DeviceApprovalPayload?> deviceApprovalPayload(User user) async {
    final userId = user.id;
    final emailHashed = user.emailHashed;
    final userPassKey = user.passKey;
    if (userId == null || userId.isEmpty || emailHashed == null || emailHashed.isEmpty) return null;
    if (userPassKey == null || userPassKey.isEmpty) return null;
    final vault = currentVaultFile;
    if (vault == null) return null;
    final kdbx = vault.files.current;
    final String kdfCacheKey;
    try {
      kdfCacheKey = await kdbx.kdfCacheKey;
    } on Exception {
      // A file whose key derivation is not Argon2 has no cache key (see KdbxFileKDF.kdfCacheKey).
      return null;
    }
    final kdfResult = KeeVaultKdfCache().getItemByKey(kdfCacheKey);
    if (kdfResult == null) return null;
    return DeviceApprovalPayload(
      userId: userId,
      emailHashed: emailHashed,
      kdbxBase64Hash: base64.encode(kdbx.credentials.getHash()),
      kdbxKdfCacheKey: kdfCacheKey,
      kdbxKdfResultBase64: base64.encode(kdfResult),
      userPassKey: userPassKey,
    );
  }

  /// Requester side ("Approve from your phone"): opens the local vault with the credentials an approver sent, whatever
  /// the quick unlock setting. The key derivation result goes into the cache first, so the open does not run the KDF
  /// again. Returns false if the vault did not open; a wrong credential ends in [VaultLocalFileCredentialsRequired].
  Future<bool> openLocalWithApprovedCredentials(User user, DeviceApprovalPayload payload) async {
    final Uint8List credentialHash;
    final Uint8List kdfResult;
    try {
      credentialHash = Uint8List.fromList(base64.decode(payload.kdbxBase64Hash));
      kdfResult = Uint8List.fromList(base64.decode(payload.kdbxKdfResultBase64));
    } on FormatException {
      l.w('Approved sign-in carried credentials that are not valid base64. Nothing was opened.');
      return false;
    }
    KeeVaultKdfCache().putItemByKey(payload.kdbxKdfCacheKey, kdfResult);
    if (user.passKey?.isNotEmpty != true) {
      user.passKey = payload.userPassKey;
    }
    return openLocal(user, null, suppliedCredentials: HashCredentials(credentialHash));
  }

  /// Opens the local vault with a typed password ([suppliedPassword]) or with credentials already in hand
  /// ([suppliedCredentials], from an approved sign-in on another device). Either is used the same way from here on.
  Future<bool> openLocal(User? user, ProtectedValue? suppliedPassword, {Credentials? suppliedCredentials}) async {
    final suppliedCreds = suppliedCredentials ?? (suppliedPassword != null ? Credentials(suppliedPassword) : null);
    try {
      l.d('opening local vault');
      emit(const VaultOpening());

      Future<CredentialLookupResult> credentialProvider() async {
        if (user == null) {
          return await loadLocalUserQuickUnlockFileCredentialsIfNotSupplied(suppliedCreds);
        }
        return await loadQuickUnlockFileCredentialsIfNotSupplied(suppliedCreds, user);
      }

      LocalVaultFile? file;
      bool importRequired = false;

      if (user == null) {
        file = await _localVaultRepo.loadFreeUser(credentialProvider);
      } else {
        final storageIoResult = await waitConcurrently<LocalVaultFile?, bool>(
          _localVaultRepo.load(user, credentialProvider),
          _localVaultRepo.localFreeExists(),
        );
        file = storageIoResult.item1;
        importRequired = await manageLocalFreeFileImport(storageIoResult.item2);
      }
      if (file == null) {
        throw Exception(
          'Probably the file has been locally deleted due to local storage capacity or reliability problems.',
        );
      }
      if (importRequired) {
        l.i('opened; import is required');
        final localFreeFile = await _localVaultRepo.loadFreeUserLocked();
        if (localFreeFile == null) {
          emitError(
            'Import of existing data failed. We found some but then it went away while we were processing it. Please check for storage failures on your device and restore from a backup if necessary. Restart this app when you have checked this.',
            forceNotLoaded: true,
          );
          return false;
        }
        await importKdbx(file, localFreeFile, file.files.current.credentials, false, false);
        return false;
      }
      final requireFullPasswordPeriod =
          int.tryParse(Settings.getValue<String>('requireFullPasswordPeriod') ?? '60') ?? 60;
      l.d('Will require a full password to be entered every $requireFullPasswordPeriod days');
      if (user != null && suppliedPassword != null) {
        await user.attachKey(suppliedPassword.hash);
        await _qu.saveQuickUnlockUserPassKey(user.passKey);
        await _qu.saveQuickUnlockFileCredentials(
          suppliedCreds,
          DateTime.now().add(Duration(days: requireFullPasswordPeriod)).millisecondsSinceEpoch,
          await file.files.current.kdfCacheKey,
        );
      } else if (user != null && suppliedCredentials != null) {
        // The passKey came with the approved sign-in (see openLocalWithApprovedCredentials), so there is no password
        // to attach it from.
        await _qu.saveQuickUnlockUserPassKey(user.passKey);
        await _qu.saveQuickUnlockFileCredentials(
          suppliedCreds,
          DateTime.now().add(Duration(days: requireFullPasswordPeriod)).millisecondsSinceEpoch,
          await file.files.current.kdfCacheKey,
        );
      } else if (suppliedPassword != null) {
        await _qu.saveQuickUnlockFileCredentials(
          suppliedCreds,
          DateTime.now().add(Duration(days: requireFullPasswordPeriod)).millisecondsSinceEpoch,
          await file.files.current.kdfCacheKey,
        );
      }
      l.d('local vault opened');
      await emitVaultLoaded(file, user, safe: false);
      return true;
    } on KeeLoginRequiredException catch (e) {
      emit(
        VaultLocalFileCredentialsRequired(
          'no message',
          suppliedCreds != null,
          quStatus: e.quStatus ?? QUStatus.unknown,
        ),
      );
    } on KdbxInvalidKeyException {
      emit(VaultLocalFileCredentialsRequired('KDBX key incorrect', suppliedCreds != null));
    } on Exception catch (e) {
      emitError('Failed to open local vault. There may be more information in this message: $e', forceNotLoaded: true);
    }
    return false;
  }

  Future<CredentialLookupResult> loadQuickUnlockFileCredentialsIfNotSupplied(
    Credentials? suppliedCreds,
    User user,
  ) async {
    if (suppliedCreds != null) {
      return CredentialLookupResult(credentials: suppliedCreds, quStatus: QUStatus.unknown);
    } else {
      final quStatus = await _userRepo.setQuickUnlockUser(user);
      final creds = await _qu
          .loadQuickUnlockFileCredentials(); //TODO:f: gate on credsAvailable as per local user to reduce log noise?
      return CredentialLookupResult(credentials: creds, quStatus: quStatus);
    }
  }

  Future<CredentialLookupResult> loadLocalUserQuickUnlockFileCredentialsIfNotSupplied(
    Credentials? suppliedCreds,
  ) async {
    if (suppliedCreds != null) {
      return CredentialLookupResult(credentials: suppliedCreds, quStatus: QUStatus.unknown);
    }
    final quStatus = await _qu.initialiseForUser(_qu.localUserMagicString, false);
    final creds = quStatus == QUStatus.credsAvailable ? await _qu.loadQuickUnlockFileCredentials() : null;
    return CredentialLookupResult(credentials: creds, quStatus: quStatus);
  }

  /// We can't know in advance if the recovery should be for situation 4 since we can only try to unlock the remote file once the user has supplied a valid password for authentication.
  /// Our understanding of which situation we need to recover from can change as we proceed through the various attempts to recover.
  /// Fetches and merges changes from the server, and uploads anything saved here that has not been uploaded yet.
  ///
  /// A routine refresh (the timer, a reconnection, opening the vault) is skipped while another sync operation is
  /// running or waiting: that one reconciles with the server itself, and the next refresh is never far away. One that
  /// carries a password for [recovery] waits for its turn instead, because the user is waiting for it.
  Future<void> refresh(
    User user, {
    String? overridePasswordRemote,
    PasswordMismatchRecoverySituation recovery = PasswordMismatchRecoverySituation.none,
  }) async {
    if (recovery == PasswordMismatchRecoverySituation.none && _sync.isBusy) {
      l.d('Refresh skipped because "${_sync.activeName ?? 'another operation'}" is running or waiting');
      return;
    }
    await _runSync('refresh', () => _refresh(user, overridePasswordRemote: overridePasswordRemote, recovery: recovery));
  }

  Future<void> _refresh(
    User user, {
    String? overridePasswordRemote,
    PasswordMismatchRecoverySituation recovery = PasswordMismatchRecoverySituation.none,
  }) async {
    VaultState s = state;

    if (s is VaultLoaded) {
      // Sync operations run one at a time, so these states are not normally seen here
      if (s is VaultSaving) {
        l.i('refresh called during an ongoing save or upload. Will not refresh now.');
        return;
      }
      if (s is VaultRefreshing) {
        l.i('refresh called during an ongoing refresh operation. Will not start a new refresh now.');
        return;
      }
      if (s is VaultRefreshCredentialsRequired && recovery == PasswordMismatchRecoverySituation.none) {
        l.i('refresh called during an ongoing refresh credentials repair operation. Will not refresh now.');
        return;
      }
      if (s is VaultUploadCredentialsRequired && recovery == PasswordMismatchRecoverySituation.none) {
        l.i('refresh called during an ongoing upload credentials repair operation. Will not refresh now.');
        return;
      }
      if (s is VaultChangingPassword) {
        l.i('refresh called during a password change. Will not refresh now.');
        return;
      }

      Credentials credsLocal = s.vault.files.current.credentials;
      Credentials credsRemote = credsLocal;
      StrengthAssessedCredentials? credentialsOverrideWithStrength;

      if (recovery != PasswordMismatchRecoverySituation.none && overridePasswordRemote != null) {
        l.d('we will attempt a recovery from a mismatched password');
        final protectedValue = ProtectedValue.fromString(overridePasswordRemote);
        credentialsOverrideWithStrength = StrengthAssessedCredentials(protectedValue, user.emailParts);
        if (recovery == PasswordMismatchRecoverySituation.remoteUserDiffers) {
          l.d('we have a service password explicitly supplied');

          final key = protectedValue.hash;
          await user.attachKey(key);
        }
        if (recovery == PasswordMismatchRecoverySituation.remoteFileDiffers) {
          l.d('we have a KDBX password explicitly supplied');
          credsRemote = credentialsOverrideWithStrength.credentials;
        }
      }

      final prefs = await SharedPreferences.getInstance();
      bool uploadPending = false;
      try {
        uploadPending = prefs.getBool('user.${user.email}.uploadPending') ?? false;
      } on Exception {
        // no action required
      }

      if (uploadPending) {
        l.i(
          'Found pending upload marker. Previous upload attempt must have been aborted by network or platform (e.g. app was closed)',
        );
        // We'll upload the latest local changes instead. Since that will merge in any recent remote
        // changes, the end result will be consistent and thus there's no need to continue with this refresh function.
        // Pending merge from autofill will thus be deferred until the next vault load or device task switch restoration
        await _upload(user, s.vault, overridePasswordRemote: overridePasswordRemote, recovery: recovery);
        return;
      }

      late LockedVaultFile lockedFile;
      LocalVaultFile? updatedLocalFile;

      try {
        // This can fail if the remote file has new credentials (or the account,
        // even if no new file version is available). We would then emit a
        // state to trigger user being notified that they must save ASAP (this will then trigger
        // an upload, potentially deferred if network then drops out, which will in turn detect
        //that a new remote version is available and download it for merging when the user supplies
        // the new password); unless file is not dirty at the moment, in which case user
        // can enter new password immediately
        l.d('refreshing current vault from its remote source');
        emit(VaultRefreshing(s.vault));
        String? lastRemoteEtag;
        try {
          lastRemoteEtag = prefs.getString('user.${user.email}.lastRemoteEtag');
        } on Exception {
          // no action required
        }

        l.d('lastRemoteEtag: $lastRemoteEtag');
        final downloadTrace = PerfTrace('refresh check');
        final tempLockedFile = await _remoteVaultRepo.download(user, credsRemote, lastRemoteEtag);
        downloadTrace.finish(
          tempLockedFile == null ? 'unchanged' : 'downloaded ${tempLockedFile.kdbxBytes.length} bytes',
        );
        if (tempLockedFile != null &&
            recovery == PasswordMismatchRecoverySituation.none &&
            SyncRecord.isLastSynchronised(prefs, user, tempLockedFile.kdbxBytes)) {
          // Not a change: the very copy that this device last uploaded or downloaded, whose ETag compared differently.
          // Merging it would only waste time, and with changes open, show "Save needed" for changes that do not exist.
          l.i(
            '[sync] refresh found the copy this device last synchronised, under etag ${tempLockedFile.etag}; nothing to merge',
          );
          await SyncRecord.remember(
            prefs,
            user,
            etag: tempLockedFile.etag,
            versionId: tempLockedFile.versionId,
            bytes: tempLockedFile.kdbxBytes,
          );
          safeEmitLoaded(s.vault);
          if (KeeVaultPlatform.isIOS) {
            await _autofillMerge(user, onlyIfAttemptAlreadyDue: true);
          }
          return;
        }
        if (tempLockedFile != null) {
          _logRemoteVersionChange(
            prefs,
            user,
            'refresh',
            remoteEtag: tempLockedFile.etag,
            remoteVersionId: tempLockedFile.versionId,
          );
        }

        if (recovery == PasswordMismatchRecoverySituation.remoteUserDiffers) {
          // If we're in state 3 (or 4) this should get us into 2; User may need to
          // enter the other password again when the next refresh operation happens
          // (assuming we found no change to the kdbx to download this time) but
          // they'll get the problem resolved eventually.

          l.d('Updating QU with newly successful service password');
          await _qu.saveQuickUnlockUserPassKey(user.passKey);

          // If we're in state 2,3 or 4 we need to update the local file password.
          // In state 1, we don't, but I don't think we can definitively know if
          // we are in that situation so we do it anyway, even if it is essentially a NOOP

          l.d('Updating local kdbx with same password that just worked for remote user authentication.');
          // typically this is the right thing to do. Maybe rare bugs would mean we should
          // be treating the local KDBX file password as the user's chosen password but we
          // have to pick one and the impact of getting it wrong is only that the user
          // would have to use what they consider to be their old password, at least until
          // they change it to their new password successfully after this recovery is complete.

          updatedLocalFile = LocalVaultFile(
            await s.vault.files.copyWithNewCredentials(credentialsOverrideWithStrength!),
            s.vault.lastOpenedAt,
            s.vault.persistedAt,
            s.vault.uuid,
            s.vault.etag,
            s.vault.versionId,
          );

          // May be some cases where this is not necessary. Probably all are edge cases
          // but maybe could try harder to identify times we can safely skip this step
          // without disabling biometrics for the user.
          l.d('Updating QU with newly modified local KDBX password');
          final requireFullPasswordPeriod =
              int.tryParse(Settings.getValue<String>('requireFullPasswordPeriod') ?? '60') ?? 60;
          l.d('Will require a full password to be entered every $requireFullPasswordPeriod days');
          await _qu.saveQuickUnlockFileCredentials(
            credentialsOverrideWithStrength.credentials,
            DateTime.now().add(Duration(days: requireFullPasswordPeriod)).millisecondsSinceEpoch,
            await updatedLocalFile.files.current.kdfCacheKey,
          );

          if (tempLockedFile == null) {
            l.d("Latest remote file not changed so didn't download it");
            safeEmitLoaded(updatedLocalFile);

            // save and upload LK to become the RK.
            await _save(user);
            if (KeeVaultPlatform.isIOS) {
              await _autofillMerge(user, onlyIfAttemptAlreadyDue: true);
            }
            return;
          }
          // If there was a change that we downloaded, we will try later to merge it with
          // the newly edited local KDBX file that has the user's new password.
        } else if (tempLockedFile == null) {
          // We're not in a recovery mode that requires us to take account of a new user
          // account password and we have found no changes to the remote file. This is
          // the case almost all of the times that we execute this refresh function.
          l.d("Latest remote file not changed so didn't download it");
          safeEmitLoaded(s.vault);
          if (KeeVaultPlatform.isIOS) {
            await _autofillMerge(user, onlyIfAttemptAlreadyDue: true);
          }
          return;
        }
        lockedFile = tempLockedFile;
      } on KdbxInvalidKeyException {
        // Pretty sure this can't happen - download doesn't actually attempt to unlock
        // the downloaded file and autofillMerge handles the exception itself.
        handleRefreshAuthError(s.vault, recovery: PasswordMismatchRecoverySituation.remoteFileDiffers);
        return;
      } on KeeLoginRequiredException {
        handleRefreshAuthError(s.vault, recovery: PasswordMismatchRecoverySituation.remoteUserDiffers);
        return;
      } on KeeSubscriptionExpiredException {
        emitError(
          '${CurrentStrings.current.expiredWhileSignedIn} Unfortunately if you were in the middle of making a change, you will have to make it again when your subscription has been re-activated so we recommend doing so quickly while it is still fresh in your mind.',
          forceNotLoaded: true,
        );
        return;
      } on KeeAccountUnverifiedException {
        handleEmailVerificationError();
        return;
      } on KeeLoginFailedMITMException {
        rethrow;
      } on KeeServiceTransportException catch (e) {
        final message = e.handle('Background refresh error');
        emitError(message);
        if (KeeVaultPlatform.isIOS) {
          await _autofillMerge(user, onlyIfAttemptAlreadyDue: true);
        }
        return;
      } on KeeMissingPrimaryDBException {
        emitKeeMissingPrimaryDBExceptionError();
        return;
      } on Exception catch (e) {
        final message =
            'Background refresh error. Check your internet connection. There may be more information in this message: $e';
        l.e(message);
        emitError(message);
        if (KeeVaultPlatform.isIOS) {
          await _autofillMerge(user, onlyIfAttemptAlreadyDue: true);
        }
        return;
      }
      try {
        await _localVaultRepo.stageUpdate(user, lockedFile);
        RemoteVaultFile file;
        Credentials? successfulCredentials;
        try {
          file = await RemoteVaultFile.unlock(lockedFile);
          successfulCredentials = lockedFile.credentials;
          // It is typical to reach this point successfully. Situations where we fail to
          // reach here would include recovery cases 1 (where we have used the remote
          // user account password to try to unlock the remote KDBX file, since we
          // first assume that we are in situation 3) and 2 (where only the remote
          // file password is different from the one the user has supplied to get this far)
        } on KdbxInvalidKeyException {
          // Try again with the other password or let the higher catch statement handle this

          // Usually the remote and local creds will match and the reason we got here
          // is that the user entered an incorrect password as part of the mismatched
          // password recovery process.

          // We know we tried the remote creds first so if they are different to local, we should try those too.
          if (credsRemote != credsLocal) {
            final lockedFileWithLocalCreds = lockedFile.copyWith(credentials: credsLocal);
            file = await RemoteVaultFile.unlock(lockedFileWithLocalCreds);
            successfulCredentials = lockedFileWithLocalCreds.credentials;
          } else {
            rethrow;
          }
        }

        // updatedLocalFile must be null if we are in remotefilediffers mode
        if (recovery == PasswordMismatchRecoverySituation.remoteFileDiffers && successfulCredentials != null) {
          l.d('Updating QU with newly successful KDBX password');
          final requireFullPasswordPeriod =
              int.tryParse(Settings.getValue<String>('requireFullPasswordPeriod') ?? '60') ?? 60;
          l.d('Will require a full password to be entered every $requireFullPasswordPeriod days');
          await _qu.saveQuickUnlockFileCredentials(
            successfulCredentials,
            DateTime.now().add(Duration(days: requireFullPasswordPeriod)).millisecondsSinceEpoch,
            await (updatedLocalFile ?? s.vault).files.current.kdfCacheKey,
          );
        }

        // The server's version is only recorded as synchronised once it has been merged into the vault that is open.
        // Recorded and then dropped because the vault was closed meanwhile, the next refresh would take it for the
        // version already here and the change would be missing until the server copy changed again.
        if (_closedSinceStarted) {
          l.w('Refresh stopped because the vault was locked while the update was being downloaded');
          return;
        }
        emit(VaultUpdatingLocalFromRemote(updatedLocalFile ?? s.vault));
        final newFile = await update(user, updatedLocalFile ?? s.vault, file);
        if (_closedSinceStarted) {
          l.w('Refresh stopped because the vault was locked while the update was being merged');
          return;
        }
        await SyncRecord.remember(prefs, user, etag: file.etag, versionId: file.versionId, bytes: lockedFile.kdbxBytes);
        if (newFile != null) {
          await emitVaultLoaded(newFile, user, immediateRemoteRefresh: false, safe: true);
        }
      } on KdbxInvalidKeyException {
        // This is the first point we might be trying to unlock the remote file. If we reach
        // this point we have tried both the user's local and remote passwords (if they have
        // been prompted for a 2nd password for recovery purposes). They may have just entered
        // the 2nd password incorrectly. Or this may be the first time we are discovering that
        // their 1st password (local) can no longer open their remote file. We do know that it
        // can authenticate them though.
        // So we know we are in situation 2 if we tried the same password everywhere, or
        // situation 2, 3 or 4 if we tried a separate remote file password already (2 if the
        // user just put in the wrong password).

        l.w('Remote file failed to unlock using supplied password(s).');
        // We've staged the update so startup can handle trying to fix the problem later.
        // etags and version ids are lost when staging an update. Thus, when comparing for latest
        // etag during the next refresh or upload operation, we will re-download the update
        // and perform a merge. This should be a NOOP but is inefficient.
        handleRefreshAuthError(
          updatedLocalFile ?? s.vault,
          recovery: PasswordMismatchRecoverySituation.remoteFileDiffers,
        );
      } on Exception catch (e, stack) {
        l.e(
          "Kee Vault failed to apply a change to your local vault for some unexpected reason or hardware fault. Please Share these application logs with us so that we can discuss and advise what to do next. If you have your Kee Vault on other devices, we recommend disconnecting them from the internet and exporting your vault to a KDBX file now, especially if you do not have a recent backup. We are likely to be able to restore all or most of your data but this may take a significant amount of time so the sooner you contact us to explain the details of what may have triggered the problem and share the error logs with us, the sooner we'll get you back up and running. Background refresh error: $e \n\n stack: $stack",
        );
        emitError(
          'Background refresh error. Check your device has enough storage space. Otherwise, this may indicate a faulty operating system or hardware. Export your Vault now just in case. Then inspect extra error information in the Menu > Help > Logs.',
          toast: true,
        );
        return;
      }
    } else {
      if (s is VaultImported || s is VaultImportingCredentialsRequired) {
        l.d('refresh called during an import. Will not refresh now.');
        return;
      }
      l.w('Vault not loaded when refresh called');
    }
  }

  /// Whether the user has work that signing out (for an unverified email address) must not interrupt: unsaved changes
  /// in the vault or in the entry being edited. An entry that is open but unchanged (the wide layout always shows one)
  /// does not count, and is closed.
  bool _hasWorkThatBlocksPasswordPrompt() {
    if (hasUnsavedChanges) return true;
    if (_entryCubit.state is EntryLoaded) _entryCubit.endEditing(null);
    return false;
  }

  /// The vault stays open and usable: only synchronising waits for the password, which the user is asked for by a
  /// banner rather than a screen in place of the vault, so nothing they are doing is interrupted.
  void handleRefreshAuthError(LocalVaultFile v, {required PasswordMismatchRecoverySituation recovery}) {
    if (state is! VaultLoaded) return;
    l.w('Synchronising needs the password again (refresh, $recovery)');
    emit(VaultRefreshCredentialsRequired(v, 'no message', false, recovery));
  }

  /// The server no longer lets this account synchronise because its email address has not been verified in time. The
  /// vault is closed and the account shows the email verification page, unless that would lose unsaved changes: then
  /// the user is asked to save, and the upload that follows the save brings them here again.
  void handleEmailVerificationError() {
    if (state is VaultLoaded && _hasWorkThatBlocksPasswordPrompt()) {
      emitError(
        'Your email address has not yet been verified. Please save your changes now; you will then be asked to verify your email address.',
        toast: true,
      );
      return;
    }
    _accountCubit.emailUnverified();
    signout();
  }

  /// What was to be uploaded has been saved on this device and is marked for upload. As for
  /// [handleRefreshAuthError], the vault stays open and usable.
  void handleUploadAuthError(LocalVaultFile v, PasswordMismatchRecoverySituation recovery) {
    if (state is! VaultLoaded) return;
    l.w('Synchronising needs the password again (upload, $recovery)');
    emit(VaultUploadCredentialsRequired(v, false, recovery));
  }

  /// Makes changes that were merged from another device while this one had unsaved changes (shown as "Save needed")
  /// the open vault, if there are still no unsaved changes. Does nothing while a sync operation is running, which
  /// will itself replace the open vault; saving also applies them.
  Future<void> applyPendingChangesIfSafe(User? user) async {
    if (_sync.isBusy) return;
    if (currentVaultFile != null &&
        currentVaultFile!.files.hasPendingChanges &&
        !currentVaultFile!.files.current.isDirty) {
      final newCurrent = await currentVaultFile!.files.pending;
      if (newCurrent != null) {
        await emitVaultLoaded(
          LocalVaultFile(
            currentVaultFile!.files.copyWithAppliedPendingUpdate(newCurrent),
            currentVaultFile!.lastOpenedAt,
            currentVaultFile!.persistedAt,
            currentVaultFile!.uuid,
            currentVaultFile!.etag,
            currentVaultFile!.versionId,
          ),
          user,
          immediateRemoteRefresh: false,
          safe: true,
        );
      }
    }
  }

  Future<void> ensureRemoteCreated(User user, String? password) async {
    if (password == null) {
      l.d(
        "skipping creation of new remote and local vault since we don't know the password. User needs to enter it as part of next sign-in instead.",
      );
      return;
    }
    l.d('creating new remote and local vault');
    final credentialsWithStrength = StrengthAssessedCredentials(ProtectedValue.fromString(password), user.emailParts);
    LockedVaultFile lockedFile;
    try {
      lockedFile = await _remoteVaultRepo.create(user, credentialsWithStrength);
      l.d('new remote vault created');
    } on PrimaryKdbxAlreadyExistsException {
      // We'll just stop here and user's next sign in will have to reconcile any
      // potential differences between the remote file and local file (which may
      // not exist, or may be an outdated copy)
      l.i('Remote file already existed. This must be a recent re-subscription.');
      return;
    }
    await _localVaultRepo.create(user, lockedFile);
    final unlockedFile = await LocalVaultFile.unlock(lockedFile);
    l.d('new local vault created');
    final requireFullPasswordPeriod =
        int.tryParse(Settings.getValue<String>('requireFullPasswordPeriod') ?? '60') ?? 60;
    l.d('Will require a full password to be entered every $requireFullPasswordPeriod days');

    final quStatus = await _qu.initialiseForUser(user.id!, false);
    if (quStatus != QUStatus.unavailable) {
      await _qu.saveBothSecrets(
        user.passKey!,
        credentialsWithStrength.credentials,
        DateTime.now().add(Duration(days: requireFullPasswordPeriod)).millisecondsSinceEpoch,
        await unlockedFile.files.current.kdfCacheKey,
      );
      l.d('New user password stored in Quick Unlock');
    }
  }

  Future<void> create(String password) async {
    try {
      l.d('creating new local vault');
      emit(VaultCreating());
      final credentialsWithStrength = StrengthAssessedCredentials(ProtectedValue.fromString(password), []);
      final file = await _localVaultRepo.createNewKdbxOnStorage(credentialsWithStrength);
      l.d('new local vault created');
      final requireFullPasswordPeriod =
          int.tryParse(Settings.getValue<String>('requireFullPasswordPeriod') ?? '60') ?? 60;
      l.d('Will require a full password to be entered every $requireFullPasswordPeriod days');

      final quStatus = await _qu.initialiseForUser(_qu.localUserMagicString, false);
      if (quStatus != QUStatus.unavailable) {
        await _qu.saveQuickUnlockFileCredentials(
          credentialsWithStrength.credentials,
          DateTime.now().add(Duration(days: requireFullPasswordPeriod)).millisecondsSinceEpoch,
          await file.files.current.kdfCacheKey,
        );
        l.d('New free user password stored in Quick Unlock');
      }
      await emitVaultLoaded(file, null, safe: false);
    } on Exception catch (e) {
      emitError(
        'Failed to create new local vault file. Check that you have allowed all permissions and that you have some available storage space. There may be more information in this message: $e',
      );
      l.d('new local vault creation failed');
    }
  }

  Future<LocalVaultFile?> update(User user, LocalVaultFile local, RemoteVaultFile remote) async {
    try {
      l.d('updating local vault with one from a remote location');
      final updatedFile = await _updateLocalVaultFile(user, local, remote);
      if (updatedFile == null) {
        l.w('local vault update failed.');
        return local;
      }
      l.d('local vault updated');
      return updatedFile;
    } on Exception catch (e) {
      emitError('Local update/merge error. There may be more information in this message: $e', toast: true);
    }
    return null;
  }

  // currentVaultFile is always present, even if we haven't yet issued our first VaultLoaded state.
  Future<LocalVaultFile?> _updateLocalVaultFile(User user, LocalVaultFile local, RemoteVaultFile remote) async {
    final mergeResult = await merge(user, local, remote);
    if (mergeResult == null) {
      return null;
    }

    // Do this before checking if user has begun editing the current vault so we know
    // that the editing state is up to date when we build the updated LocalVaultFile instance. Might
    // be premature if they have done so but it will need to be done before they can next save anyway so meh.
    final newCurrent = await mergeResult.pending;

    bool entryBeingEdited = false;
    try {
      if (_entryCubit.state is EntryLoaded) {
        entryBeingEdited = true;
      }
    } catch (e) {
      // no action required
    }
    if (local.files.current.body.rootGroup.uuid != newCurrent!.body.rootGroup.uuid) {
      // We must immediately apply the pending update to the active vault the user is viewing,
      // even it leads to data loss (which would be in the old, already remotely deleted file)
      return LocalVaultFile(
        mergeResult.copyWithAppliedPendingUpdate(newCurrent),
        DateTime.now(),
        remote.persistedAt,
        remote.uuid,
        null,
        null,
      );
    } else if (currentVaultFile == null || (!currentVaultFile!.files.current.isDirty && !entryBeingEdited)) {
      // We can immediately apply the pending update to the active vault the user is viewing
      final applied = mergeResult.copyWithAppliedPendingUpdate(newCurrent);
      // If another device changed the key derivation parameters (vault settings), the result stored for quick unlock
      // is out of date now. The merge has just derived and cached the new one.
      await _refreshQuickUnlockKdfResult(applied.current);
      return LocalVaultFile(applied, local.lastOpenedAt, local.persistedAt, local.uuid, local.etag, local.versionId);
    } else {
      // Keep the active vault the same but ensure we track that we have a pending merge
      // result ready for further merging once the user has finished their current task
      return LocalVaultFile(
        mergeResult,
        local.lastOpenedAt,
        local.persistedAt,
        local.uuid,
        local.etag,
        local.versionId,
      );
    }
  }

  @override
  Credentials? get currentCredentials => currentVaultFile?.files.current.credentials;

  @override
  bool get canAcceptRecoveredFile {
    final s = state;
    if (s is! VaultLoaded || isBusyState(s) || _sync.isBusy) return false;
    if (s.vault.files.current.isDirty) return false;
    return _entryCubit.state is! EntryLoaded;
  }

  /// Merges a file recovered from Kee Vault 1 (the browser's old cache of the vault, with changes that were never
  /// uploaded) into the open vault. It uses the same merge as a refresh from the server and then uploads in the same
  /// way as a save, so the result is also stored locally first and anything that cannot be uploaded now is uploaded on
  /// a later refresh (the upload pending marker).
  ///
  /// [credentials] open [bytes]. [credentialsDiffer] is true when they are not the open vault's own, because the user
  /// has changed their password since: the merge must then never adopt the old file's master key.
  @override
  Future<Kv1MergeResult> mergeRecoveredFile(
    User user,
    Uint8List bytes,
    Credentials credentials, {
    required bool credentialsDiffer,
  }) async {
    if (!canAcceptRecoveredFile) return Kv1MergeResult.busy;
    final s = state as VaultLoaded;
    final vault = s.vault;

    RemoteVaultFile recovered;
    try {
      recovered = await RemoteVaultFile.unlock(LockedVaultFile(bytes, DateTime.now(), credentials, null, null));
    } on KdbxInvalidKeyException {
      return Kv1MergeResult.wrongPassword;
    } catch (e) {
      // A damaged file can fail with an Error (a range error while reading its header) as well as an Exception
      l.w('A recovered Kee Vault 1 file could not be read: ${e.runtimeType}');
      return Kv1MergeResult.incompatible;
    }
    // Unlocking is slow (key derivation) so the vault may have changed meanwhile
    if (!canAcceptRecoveredFile || !identical(currentVaultFile, vault)) return Kv1MergeResult.busy;

    // The merge in LocalVaultRepository replaces the vault with the other file when the two are not versions of the same
    // vault (that is right for a vault reset on another device, but never for old browser data) and takes on the other
    // file's master key when that is newer. Neither is acceptable here, so check before merging.
    final current = vault.files.current;
    if (recovered.kdbx.body.rootGroup.uuid != current.body.rootGroup.uuid) {
      l.w('A recovered Kee Vault 1 file is not a copy of the current vault');
      return Kv1MergeResult.incompatible;
    }
    if (recovered.kdbx.header.version > current.header.version) {
      l.w('A recovered Kee Vault 1 file is a newer KDBX version than the current vault');
      return Kv1MergeResult.incompatible;
    }
    final recoveredKeyChanged = recovered.kdbx.body.meta.masterKeyChanged.get();
    final currentKeyChanged = current.body.meta.masterKeyChanged.get();
    if (credentialsDiffer &&
        recoveredKeyChanged != null &&
        (currentKeyChanged == null || recoveredKeyChanged.isAfter(currentKeyChanged))) {
      l.w('A recovered Kee Vault 1 file has a newer master key than the current vault');
      return Kv1MergeResult.incompatible;
    }

    return _runInSession('Kee Vault 1 merge', () async {
      // Something else may have run between the checks above and our turn
      if (!identical(currentVaultFile, vault) || isBusyState(state)) return Kv1MergeResult.busy;
      try {
        emit(VaultUpdatingLocalFromRemote(vault));
        final merged = await _updateLocalVaultFile(user, vault, recovered);
        if (merged == null) {
          // merge() has already reported the error
          return Kv1MergeResult.failed;
        }
        l.i('merged changes recovered from Kee Vault 1');
        await emitVaultLoaded(merged, user, immediateRemoteRefresh: false, safe: true);
        await _upload(user, merged);
        return Kv1MergeResult.merged;
      } catch (e, st) {
        l.e('Merging a recovered Kee Vault 1 file failed', error: e, stackTrace: st);
        return Kv1MergeResult.failed;
      } finally {
        _leaveTransientState('Kee Vault 1 merge');
      }
    });
  }

  Future<VaultFileVersions?> merge(User user, LocalVaultFile first, RemoteVaultFile second) async {
    try {
      l.d('merging');
      // We don't think we need to notify the UI/user that merge is underway. If we change that in future, beware that merging can occur during a VaultLoaded or VaultOpening state.
      final trace = PerfTrace('merge');
      final mergeResult = await _localVaultRepo.merge(user, first, second, trace: trace);
      trace.finish();
      l.d('merged');
      return mergeResult;
    } on Exception catch (e) {
      final message = 'Remote merge error. There may be more information in this message: $e';
      l.e(message);
      emitError(message, toast: true);
    }
    return null;
  }

  /// Locks the vault because the user has been away (idle timeout, OS lock, window hidden). Unlike [lock] this never
  /// discards unsaved changes: an entry being edited is committed and the vault saved locally first. Returns true once
  /// the vault is locked, or false if it had to stay open (a save or sync is under way, or the local save failed) in
  /// which case the caller should try again shortly.
  Future<bool> autoLock() async {
    final s = state;
    if (s is VaultLoaded) {
      // Waiting for the password to synchronise (VaultSyncCredentialsRequired) is not busy: that vault is locked like
      // any other, or it would stay open for as long as nobody entered the password. Anything not yet uploaded is saved
      // here and marked for upload, so the next refresh after unlocking sends it.
      if (_isTransientState(s) || _sync.isBusy) {
        l.d('Auto-lock deferred because the vault is busy');
        return false;
      }
      _commitOpenEntry(s.vault.files.current);
      final file = currentVaultFile!.files.current;
      if (file.isDirty) {
        try {
          // The upload is not waited for: it can take a long time or fail, and the vault must lock promptly. The
          // uploadPending flag that skipRemote sets makes the next refresh upload the saved changes.
          await save(_accountCubit.currentUserIfKnown, skipRemote: true, countsAsActivity: false);
        } catch (e, st) {
          l.e('Auto-lock save failed so the vault stays open', error: e, stackTrace: st);
          // Do not stay in the saving state, which would refuse every later save
          emit(VaultLoaded(currentVaultFile!));
          emitError(CurrentStrings.current.autoLockSaveFailed, toast: true);
          return false;
        }
        final after = state;
        if (after is! VaultLoaded || _isTransientState(after) || currentVaultFile!.files.current.isDirty) {
          l.e('Auto-lock save did not complete so the vault stays open');
          return false;
        }
      }
      lock();
    }
    // Make sure nothing derived from the master password outlives the unlocked session
    KeeVaultKdfCache().clear();
    _qu.lock();
    await KeeClipboard.clearIfOurs();
    return true;
  }

  /// Whether closing the app now would lose anything: unsaved vault changes or changes in an entry that is being edited.
  bool get hasUnsavedChanges {
    final vault = currentVaultFile;
    if (vault == null) return false;
    final entryState = _entryCubit.state;
    return vault.files.current.isDirty || (entryState is EntryLoaded && entryState.entry.isDirty);
  }

  /// Applies an entry that is open for editing, as closing the editor with the changes kept would.
  void _commitOpenEntry(KdbxFile file) {
    final entryState = _entryCubit.state;
    if (entryState is! EntryLoaded) return;
    final editing = entryState.entry;
    if (!editing.isDirty) {
      _entryCubit.endEditing(null);
      return;
    }
    // Only entries with unsaved edits get the label, so the user can find and check what was saved while locked
    final labelName = CurrentStrings.current.savedDuringLockLabel;
    if (!editing.tags.any((t) => t.lowercase == labelName.toLowerCase())) {
      _entryCubit.update(tags: [...editing.tags, Tag(labelName, true)]);
    }
    final uuid = editing.uuid;
    if (uuid == null) {
      _entryCubit.endCreating(file);
      return;
    }
    final entry = file.body.rootGroup.getAllEntries(enterRecycleBin: true)[uuid.uuid];
    _entryCubit.endEditing(entry);
  }

  /// Whether [state] is one in which the app knows the user's vault but is waiting for its password: the lock screen,
  /// and the other password prompts that stand between the user and their vault. The account can still be signed in
  /// (with live tokens) in these states, so anything private to the account must check this as well as the account.
  static bool isLockedState(VaultState state) =>
      state is VaultLocalFileCredentialsRequired ||
      state is VaultRemoteFileCredentialsRequired ||
      state is VaultDownloadCredentialsRequired ||
      state is VaultImportingCredentialsRequired;

  /// See [isLockedState]
  bool get isLocked => isLockedState(state);

  void lock() => _close(const VaultLocalFileCredentialsRequired('locked', false));

  void signout() => _close(const VaultInitial());

  /// Closes the open vault and shows [closed]. That state is shown even when an operation that is running asks for it
  /// (a refresh that finds the account's email address unverified signs out): [emit] would drop it, as it drops every
  /// state from an operation that started before the vault was closed, and the vault would stay open and busy.
  void _close(VaultState closed) {
    _endSession();
    unawaited(KeeClipboard.clearIfOurs());
    _qu.lock();
    _persistentQueueAfAssociations = null;
    autoFillMergeAttemptDue = true;
    super.emit(closed);
  }

  Future<void> removeVault(User user) async {
    l.d("removing user's local vault");
    await _localVaultRepo.remove(user);
    _endSession();
    _qu.lock();
    _persistentQueueAfAssociations = null;
    autoFillMergeAttemptDue = true;
    l.d('user vault removed');
    emit(const VaultInitial());
  }

  Future<void> disableQuickUnlock() async {
    l.d('Removing all quick unlock data. All users will now have to sign in with their master password.');
    if (!await _qu.delete()) {
      l.e('Failed to remove quick unlock data. Recent settings changes will not take affect in a predictable way');
    }
  }

  Future<void> enableQuickUnlock(User? user, KdbxFile? file) async {
    final credentials = file?.credentials;
    if (credentials == null) {
      l.w("No credentials available so can't save to quick unlock");
      return;
    }
    l.d(
      'Enabling quick unlock data for current user ($user). Other users will have to sign in with their master password next time.',
    );
    final requireFullPasswordPeriod =
        int.tryParse(Settings.getValue<String>('requireFullPasswordPeriod') ?? '60') ?? 60;
    l.d('Will require a full password to be entered every $requireFullPasswordPeriod days');
    final quStatus = await _qu.initialiseForUser(user?.id ?? _qu.localUserMagicString, true);
    if (quStatus != QUStatus.mapAvailable && quStatus != QUStatus.credsAvailable && quStatus != QUStatus.credsLocked) {
      l.w(
        "Quick unlock credential provider is unavailable or unknown. Can't proceed to save credentials in this state.",
      );
      return;
    }
    await _qu.saveBothSecrets(
      user?.passKey ?? 'notARealPassword',
      credentials,
      DateTime.now().add(Duration(days: requireFullPasswordPeriod)).millisecondsSinceEpoch,
      await file!.kdfCacheKey,
    );
  }

  /// Turns on quick unlock where it needs an enrolment (web, Windows, Linux): runs the platform ceremony (it prompts),
  /// then stores the open vault's credentials (no prompt). Throws QuickUnlockException (reason cancelled when the user
  /// cancelled). Needs an open vault.
  Future<void> enrolQuickUnlock(User? user) async {
    final file = currentVaultFile;
    if (file == null) {
      throw const QuickUnlockException(QuickUnlockReason.error, 'no open vault');
    }
    await _qu.enrol();
    await Settings.setValue<bool>('biometrics-enabled', true);
    await enableQuickUnlock(user, file.files.current);
  }

  /// The quick unlock facade, for the widgets (read-only use: probe, isEnrolled, kind, needsEnrolment).
  QuickUnlocker get quickUnlocker => _qu;

  /// Saves the vault locally and then uploads it (unless [skipRemote]). A successful local save restarts the idle
  /// auto-lock timer ([onVaultSaved]) unless [countsAsActivity] is false, which only the auto-lock itself uses.
  ///
  /// A save asked for while another sync operation is running waits for it and then saves whatever the vault holds by
  /// then, so it is never dropped. Completes with an error only when the local save fails (the changes are then still
  /// unsaved, and the error state offers to retry). A failed upload is shown as an error state but does not fail the
  /// save: the changes are safe on this device and the next refresh uploads them.
  Future<void> save(User? user, {bool skipRemote = false, bool countsAsActivity = true}) => _runSync(
    'save',
    () => _save(user, skipRemote: skipRemote, countsAsActivity: countsAsActivity),
    rethrowErrors: true,
  );

  Future<void> _save(User? user, {bool skipRemote = false, bool countsAsActivity = true}) async {
    final s = state;
    if (s is! VaultLoaded) {
      l.e('Save requested while vault is not loaded');
      return;
    }
    if (_isTransientState(s)) {
      // Sync operations run one at a time, so this is a state that an earlier one failed to leave
      l.w('Saving although the vault is still in the ${s.runtimeType} state');
    }
    l.d('saving vault');
    final mergedOrCurrentVaultFile = await _saveLocally(user, s.vault, countsAsActivity: countsAsActivity);
    await _finishSave(user, mergedOrCurrentVaultFile, s, skipRemote);
  }

  /// The local part of a save: the vault is written to this device's storage (the file on desktop, IndexedDB on web),
  /// and nothing is uploaded. Emits [VaultSaving] first and, when the local save fails, a retryable error, then passes the
  /// error on. [applyExternalChange] and [save] both use it, and [applyChangeDurably] returns once it has completed.
  Future<LocalVaultFile> _saveLocally(User? user, LocalVaultFile vault, {required bool countsAsActivity}) async {
    emit(VaultSaving(vault, true, false));
    // Show that saving has started before the work begins, rather than when it first pauses
    await VaultWork.showBusyState();
    final LocalVaultFile mergedOrCurrentVaultFile;
    try {
      mergedOrCurrentVaultFile = await _localVaultRepo.save(user, vault, applyAndConsumePendingAutofillAssociations);
    } catch (e) {
      l.e('The vault could not be saved on this device: ${e.runtimeType}');
      if (state is VaultLoaded) {
        emit(VaultBackgroundError(vault, CurrentStrings.current.vaultSaveFailedLocally, true, retryable: true));
      }
      rethrow;
    }
    // Update autocomplete usernames after save so we remove any stale ones
    _updateAutocompleteUsernames(mergedOrCurrentVaultFile.files.current);
    if (user == null) onFreeVaultSaved?.call();
    if (countsAsActivity) onVaultSaved?.call();
    //TODO:f: Sync with iOS shared credentials keychain (also in other places like merge from autofill and refresh)
    // if (KeeVaultPlatform.isIOS) {
    //   final entries = mergedOrCurrentVaultFile.files.current.body.rootGroup
    //       .getAllEntries(enterRecycleBin: false)
    //       .values;
    //   await _autoFillMethodChannel.invokeMethod('setAllEntries', <String, dynamic>{
    //     'entries': entries.toJSONStringTODO(),
    //   });
    // }
    return mergedOrCurrentVaultFile;
  }

  /// What a save does after its local part ([_saveLocally]): the upload, or the wait for the password. [s] is the state
  /// the save started from. Unchanged from the save that [_save] used to run in one piece.
  Future<void> _finishSave(User? user, LocalVaultFile mergedOrCurrentVaultFile, VaultLoaded s, bool skipRemote) async {
    if (_closedSinceStarted) {
      // Locked or signed out while saving. What was saved is uploaded by the next refresh after the vault is opened.
      l.i('The vault was closed while it was being saved, so it will be uploaded next time');
      if (user != null) await _markUploadPending(user);
      return;
    }
    if (s is VaultSyncCredentialsRequired && user != null) {
      // Still waiting for the password: keep asking for it, now with the vault that has just been saved, which is
      // uploaded once the password has been entered. No upload is tried meanwhile. Without the password it can only
      // fail, and when the server copy has a new password (remoteFileDiffers) the attempt would replace the request
      // for it with an error. Entering the password for a refresh then uploads, because the upload is pending
      // ([refresh] hands over to the upload, with the password).
      await _markUploadPending(user);
      emit(switch (s) {
        VaultRefreshCredentialsRequired() => VaultRefreshCredentialsRequired(
          mergedOrCurrentVaultFile,
          s.reason,
          s.causedByInteraction,
          s.recovery,
        ),
        VaultUploadCredentialsRequired() => VaultUploadCredentialsRequired(
          mergedOrCurrentVaultFile,
          s.causedByInteraction,
          s.recovery,
        ),
      });
      return;
    }
    await _uploadIfNeeded(user, mergedOrCurrentVaultFile, skipRemote);

    if (KeeVaultPlatform.isIOS) {
      await _autofillMerge(user, onlyIfAttemptAlreadyDue: true);
    }
  }

  Future<void> _markUploadPending(User user) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('user.${user.email}.uploadPending', true);
  }

  /// Logs why the server's copy differs from the one we last synchronised with. When no other device has saved, this
  /// points at our own bookkeeping instead: an upload whose result was never recorded, or a stale stored version. ETags
  /// and version ids identify ciphertext only, so they are safe to log.
  void _logRemoteVersionChange(
    SharedPreferences prefs,
    User user,
    String operation, {
    required String? remoteEtag,
    required String? remoteVersionId,
  }) {
    String? stored(String key) {
      try {
        return prefs.getString('user.${user.email}.$key');
      } on Exception {
        return null;
      }
    }

    l.i(
      '[sync] $operation found a different version on the server: last synchronised etag ${stored('lastRemoteEtag')}, '
      'version ${stored('lastRemoteVersionId')}; server etag $remoteEtag, version ${remoteVersionId ?? 'not known yet'}',
    );
  }

  /// Whether a change from outside the app (the browser extension's AddEntry, UpdateEntry and UpdateAddonSettings) has to
  /// wait in [state]. These states are busy:
  ///
  /// * [VaultSaving], which includes [VaultReconcilingUpload]: a save is writing the vault or uploading it, and a change
  ///   now would be lost or uploaded half done.
  /// * [VaultRefreshing], which includes the merges from remote and from autofill: the vault is being merged.
  /// * [VaultChangingPassword]: the vault is being re-encrypted.
  ///
  /// The other loaded states are idle, including [VaultBackgroundError] (an error shown as a message) and
  /// [VaultSyncCredentialsRequired]: while synchronising waits for the password the vault is used and changed as usual,
  /// and the changes are merged with the server's when it is uploaded. Not loaded
  /// states (locked, opening, creating, downloading) are not busy: they are not open at all, which the write queue
  /// reports separately. A pure function of [state], so the write queue can listen to the stream and call it.
  static bool isBusyState(VaultState state) {
    return state is VaultSaving || state is VaultRefreshing || state is VaultChangingPassword;
  }

  /// [isBusyState] for the current state.
  bool get isBusyForExternalChange => isBusyState(state);

  /// Applies [change] to the open vault and saves it as a user edit does: a local save, then an upload when online
  /// (`save(user)`, plan P1-D5). Returns what [change] returns.
  ///
  /// Throws [VaultExternalChangeRefused] when no vault is loaded, or when the vault is busy (see [isBusyState]). Nothing
  /// is changed then. If [change] throws, nothing is saved and the exception is passed on. The save restarts the idle
  /// auto-lock timer ([onVaultSaved]) but reads and lookups do not (plan P1-D7, as amended for writes).
  ///
  /// [needsSave], when given, is asked about the result of [change]. When it answers false the vault is not saved, so
  /// the state does not change and the auto-lock timer goes on. The vault is saved all the same when it has unsaved
  /// changes: after a save that failed, the same change made again finds nothing to do but is not stored yet.
  Future<T> applyExternalChange<T>(T Function(KdbxFile file) change, {bool Function(T result)? needsSave}) async {
    final current = state;
    if (current is! VaultLoaded) throw const VaultExternalChangeRefused(busy: false);
    if (isBusyState(current)) throw const VaultExternalChangeRefused(busy: true);

    final vault = current.vault;
    final result = change(vault.files.current);
    if (needsSave != null && !needsSave(result) && !vault.files.current.isDirty) return result;
    try {
      await save(_accountCubit.currentUserIfKnown);
    } catch (e, st) {
      l.e('A change from outside the app could not be saved', error: e, stackTrace: st);
      // Do not stay in the saving state, which would refuse every later save
      if (state is VaultSaving) emit(VaultLoaded(vault));
      rethrow;
    }
    return result;
  }

  /// The durable form of [applyExternalChange], for the passkey writes (plan P4.2, decision D6). It returns what [change]
  /// returns once the **local** save has completed. The upload that follows is queued after this returns and keeps the
  /// normal retries, so a slow or failed upload neither delays the result nor undoes it.
  ///
  /// A busy vault is waited for at most [busyTimeout] (20 s, inside the extension's 30 s RPC timeout), then
  /// [VaultExternalChangeRefused] is thrown with busy true. Nothing is changed then. If [change] throws, nothing is saved
  /// and the exception is passed on. If the local save fails, [rollback] runs on the current copy of the vault and on the
  /// pending copy (when there is one), so that the change does not go out with the next save, and the error is passed on.
  /// The save restarts the idle auto-lock timer, as any save does.
  Future<T> applyChangeDurably<T>(
    T Function(KdbxFile file) change,
    void Function(KdbxFile file, T result) rollback, {
    Duration busyTimeout = const Duration(seconds: 20),
  }) async {
    final deadline = DateTime.now().add(busyTimeout);
    while (true) {
      final current = state;
      if (current is! VaultLoaded) throw const VaultExternalChangeRefused(busy: false);
      if (!isBusyState(current)) break;
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero || !await _waitUntilNotBusy(remaining)) {
        throw const VaultExternalChangeRefused(busy: true);
      }
    }

    final user = _accountCubit.currentUserIfKnown;
    // The change and its local save are one turn of the sync queue, so no other save runs in between. The upload is
    // queued after that turn, when the queue is free again.
    final saved = await _runInSession<_DurableSave<T>>('durable save', () async {
      final session = _session;
      final s = state;
      if (s is! VaultLoaded) throw const VaultExternalChangeRefused(busy: false);
      if (isBusyState(s)) throw const VaultExternalChangeRefused(busy: true);
      final vault = s.vault;
      final result = change(vault.files.current);
      try {
        final merged = await _saveLocally(user, vault, countsAsActivity: true);
        return _DurableSave<T>(result, merged, s, session);
      } catch (e, st) {
        l.e('A change from outside the app could not be saved on this device', error: e, stackTrace: st);
        await _rollBackUnsaved(vault, (file) => rollback(file, result));
        rethrow;
      }
    });
    // The upload belongs to the session of the save: another operation can run before it, and if the vault is closed
    // meanwhile (even if it is opened again), the upload is left to the next refresh rather than showing [saved.from].
    unawaited(
      _runSync(
        'upload after a durable save',
        () => _finishSave(user, saved.file, saved.from, false),
        session: saved.session,
      ),
    );
    return saved.result;
  }

  /// Runs [undo] on the current copy of [vault] and on its pending copy, when one exists. A failure of [undo] is logged
  /// by type only, so that the error of the save that failed is the one that reaches the caller.
  Future<void> _rollBackUnsaved(LocalVaultFile vault, void Function(KdbxFile file) undo) async {
    try {
      undo(vault.files.current);
      KdbxFile? pending;
      try {
        pending = await vault.files.pending;
      } catch (e) {
        l.w('The pending copy could not be read to roll back an unsaved change (${e.runtimeType})');
      }
      if (pending != null && !identical(pending, vault.files.current)) undo(pending);
    } catch (e) {
      l.e('An unsaved change could not be rolled back (${e.runtimeType})');
    }
  }

  /// Stores a backup of [password], which the user has just copied from the app's own password generator, when the
  /// open vault's "Backup generated passwords" setting is on ([GeneratedPasswordBackups]), and saves it as a user edit
  /// does ([applyExternalChange]). A busy vault (for example one that is syncing) is waited for, for up to
  /// [busyTimeout].
  ///
  /// Returns true when the backup was stored and saved, and false when there was nothing to store: the password is
  /// empty, the setting is off, or no vault is open (also when it is locked while this waits). Throws
  /// [VaultExternalChangeRefused] when the vault stays busy, and passes on a failed save, after which the backup stays
  /// in the open vault and goes with the next save. The password is never logged.
  Future<bool> backupGeneratedPassword(String password, {Duration busyTimeout = const Duration(seconds: 120)}) async {
    if (password.isEmpty) return false;
    final deadline = DateTime.now().add(busyTimeout);
    while (true) {
      final current = state;
      if (current is! VaultLoaded || !GeneratedPasswordBackups.isEnabled(current.vault.files.current)) return false;
      if (!isBusyState(current)) {
        await applyExternalChange<void>(
          (file) => GeneratedPasswordBackups.add(file, password: password, source: GeneratedPasswordSource.generator),
        );
        return true;
      }
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero || !await _waitUntilNotBusy(remaining)) {
        throw const VaultExternalChangeRefused(busy: true);
      }
    }
  }

  /// Completes with true once the state is not a busy [VaultLoaded] (it may then be idle or not loaded at all), or with
  /// false when [timeout] passes first or the cubit closes.
  Future<bool> _waitUntilNotBusy(Duration timeout) {
    final completer = Completer<bool>();
    late final StreamSubscription<VaultState> subscription;
    late final Timer timer;
    void finish(bool value) {
      if (completer.isCompleted) return;
      completer.complete(value);
      timer.cancel();
      unawaited(subscription.cancel());
    }

    timer = Timer(timeout, () => finish(false));
    subscription = stream.listen((s) {
      if (s is! VaultLoaded || !isBusyState(s)) finish(true);
    }, onDone: () => finish(false));
    return completer.future;
  }

  /// Writes [next], the draft of the vault settings screen, into the open vault and saves it (a local save, then an
  /// upload when online, as for any user edit). Returns what changed, which is empty when nothing did, in which case
  /// nothing is saved.
  ///
  /// Pass [initial], the settings the draft was started from, so that only the fields the user edited are written (see
  /// [VaultSettings.editsAppliedTo]) and a change that reached the vault meanwhile, such as from a merge with another
  /// device, is not undone by the untouched fields.
  ///
  /// Throws [VaultSettingsRefused] when no vault is loaded or when it is busy (see [isBusyState]). Nothing is changed
  /// then. Unlike [accountChangeBlockedReason] this does not refuse because of unsaved edits: the settings live in the
  /// vault's metadata and a save writes whatever is current, as any other save does, while an entry that is open in the
  /// editor keeps its own draft and is not touched. Throws [ArgumentError] (before anything is written) if the draft is
  /// invalid (see [VaultSettings.invalidFields]) and passes on the error if the save fails. After a failed save the
  /// changes stay applied in memory and the file stays unsaved, so calling this again with the same draft saves them.
  ///
  /// A changed key derivation (password security boost) gets a new salt and is picked up by other devices when they
  /// merge (see [VaultSettings.apply]). The save derives and caches the new key, so the key derivation result stored for
  /// quick unlock on this device is refreshed afterwards ([QuickUnlocker.refreshKdfResult], which unlike a password
  /// change does not extend the quick unlock expiry). The account (SRP) credentials do not depend on the vault's key
  /// derivation, so they are not touched.
  Future<VaultSettingsChanges> applyVaultSettings(VaultSettings next, {VaultSettings? initial}) async {
    final current = state;
    if (current is! VaultLoaded) throw const VaultSettingsRefused(busy: false);
    if (isBusyState(current)) throw const VaultSettingsRefused(busy: true);

    final vault = current.vault;
    final file = vault.files.current;
    final draft = initial == null ? next : next.editsAppliedTo(initial: initial, latest: VaultSettings.read(file));
    final changes = VaultSettings.apply(file, draft);
    if (changes.isEmpty && !_vaultSettingsSaveFailed) return changes;

    try {
      await save(_accountCubit.currentUserIfKnown);
    } catch (e, st) {
      l.e('Vault settings could not be saved', error: e, stackTrace: st);
      _vaultSettingsSaveFailed = true;
      // Do not stay in the saving state, which would refuse every later save
      if (state is VaultSaving) emit(VaultLoaded(vault));
      rethrow;
    }
    _vaultSettingsSaveFailed = false;

    // The new key derivation result is in the cache now. Idempotent, so also repairs a failed refresh of an earlier
    // attempt, and it never fails the save that has already succeeded.
    final savedFile = currentVaultFile?.files.current;
    if (savedFile != null) await _refreshQuickUnlockKdfResult(savedFile);
    _trackVaultSettingsChanged(changes);
    return changes;
  }

  /// A save of vault settings failed after they were applied to the open file, so the next apply must save even if the
  /// settings are then already in the file
  bool _vaultSettingsSaveFailed = false;

  /// Makes the key derivation result that quick unlock stores match [file]'s key derivation parameters. Failures are
  /// logged only: the worst case is a slower quick unlock (the key is derived again) rather than a failed one.
  Future<void> _refreshQuickUnlockKdfResult(KdbxFile file) async {
    try {
      await _qu.refreshKdfResult(file.credentials, await file.kdfCacheKey);
    } catch (e, st) {
      l.w('Could not refresh the key derivation result stored for quick unlock', error: e, stackTrace: st);
    }
  }

  /// Field names only, never values
  void _trackVaultSettingsChanged(VaultSettingsChanges changes) {
    if (changes.isEmpty) return;
    try {
      MatomoTracker.instance.trackEvent(
        eventInfo: EventInfo(
          category: 'VaultSettings',
          action: 'saved',
          name: (changes.fields.map((f) => f.name).toList()..sort()).join(','),
        ),
      );
    } catch (e) {
      l.w('Failed to track vault settings event: ${e.runtimeType}');
    }
  }

  Future<void> _uploadIfNeeded(User? user, LocalVaultFile mergedOrCurrentVaultFile, bool skipRemote) async {
    if (user == null) {
      emit(VaultLoaded(mergedOrCurrentVaultFile));
      return;
    }
    if (skipRemote) {
      l.d('vault saved locally; skipping upload');
      await _markUploadPending(user);
      emit(VaultLoaded(mergedOrCurrentVaultFile));
      return;
    }
    await _upload(user, mergedOrCurrentVaultFile);
    return;
  }

  /// Uploads the open vault, after merging in anything newer on the server. The password prompt for an upload calls
  /// this with the password the user entered. Waits for any other sync operation and then uploads the vault that is
  /// open by then ([vault] is only used if none is).
  Future<void> upload(
    User user,
    LocalVaultFile vault, {
    String? overridePasswordRemote,
    PasswordMismatchRecoverySituation recovery = PasswordMismatchRecoverySituation.none,
  }) => _runSync(
    'upload',
    () => _upload(user, currentVaultFile ?? vault, overridePasswordRemote: overridePasswordRemote, recovery: recovery),
  );

  /// [_uploadUnguarded], with any unexpected error shown as a retryable error state rather than passed on: by the time
  /// we upload, the vault has been saved on this device, and the upload pending marker makes a later refresh upload
  /// it.
  Future<void> _upload(
    User user,
    LocalVaultFile vault, {
    String? overridePasswordRemote,
    PasswordMismatchRecoverySituation recovery = PasswordMismatchRecoverySituation.none,
  }) async {
    final trace = PerfTrace('upload');
    try {
      await _uploadUnguarded(user, vault, trace, overridePasswordRemote: overridePasswordRemote, recovery: recovery);
      trace.finish();
    } on KeeLoginFailedMITMException {
      trace.finish('failed');
      rethrow;
    } catch (e, st) {
      trace.finish('failed');
      l.e('Upload failed unexpectedly: ${e.runtimeType}', error: e, stackTrace: st);
      _emitRetryableError(CurrentStrings.current.vaultUploadFailed);
    }
  }

  /// After the server copy has opened with a password the user has just entered (remoteFileDiffers recovery during an
  /// upload), quick unlock keeps that password, as a refresh does. Not being able to does not stop the upload: quick
  /// unlock then asks for the full password next time.
  Future<void> _rememberRemoteFilePasswordForQuickUnlock(Credentials? credentials, RemoteVaultFile opened) async {
    try {
      l.d('Updating QU with newly successful KDBX password');
      final requireFullPasswordPeriod =
          int.tryParse(Settings.getValue<String>('requireFullPasswordPeriod') ?? '60') ?? 60;
      await _qu.saveQuickUnlockFileCredentials(
        credentials,
        DateTime.now().add(Duration(days: requireFullPasswordPeriod)).millisecondsSinceEpoch,
        await opened.kdbx.kdfCacheKey,
      );
    } catch (e) {
      l.w('Quick unlock could not keep the new password: ${e.runtimeType}');
    }
  }

  //TODO:f: check history after upload and warn user or attempt reconciliation in case that they uploaded a newer version from a different device in between our check for the latest version and the network upload completing.
  Future<void> _uploadUnguarded(
    User user,
    LocalVaultFile vault,
    PerfTrace trace, {
    String? overridePasswordRemote,
    PasswordMismatchRecoverySituation recovery = PasswordMismatchRecoverySituation.none,
  }) async {
    l.d('uploading vault with recovery mode $recovery');
    VaultState s = state;
    if (s is VaultLoaded) {
      if (s is VaultSaving && s.remotely) {
        // Sync operations run one at a time, so this means that an upload asked for another one
        l.w('Already uploading. Will not upload now.');
        return;
      }
      // At this point we can refresh the visible vault to include the results of the merge from
      //any previous update from remote that was deferred due to vault or entry being dirty
      emit(VaultSaving(vault, false, true));
      LocalVaultFile updatedLocalFile = vault;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('user.${user.email}.uploadPending', true);

      Credentials? credsLocal = vault.files.remoteMergeTargetLocked.credentials;
      Credentials? credsRemote = credsLocal;
      StrengthAssessedCredentials? credentialsOverrideWithStrength;

      if (credsLocal == null) {
        const message =
            'Cannot upload when we do not know the credentials required to perform merge operation or update KDBX password. Please tell us about this error so we can resolve it for you.';
        l.e(message);
        emitError(message, toast: true);
        return;
      }

      if (recovery != PasswordMismatchRecoverySituation.none && overridePasswordRemote != null) {
        l.d('we will attempt a recovery from a mismatched password');
        final protectedValue = ProtectedValue.fromString(overridePasswordRemote);
        credentialsOverrideWithStrength = StrengthAssessedCredentials(protectedValue, user.emailParts);
        if (recovery == PasswordMismatchRecoverySituation.remoteUserDiffers) {
          l.d('we have a service password explicitly supplied');

          final key = protectedValue.hash;
          await user.attachKey(key);
        }
        if (recovery == PasswordMismatchRecoverySituation.remoteFileDiffers) {
          l.d('we have a KDBX password explicitly supplied');
          credsRemote = credentialsOverrideWithStrength.credentials;
        }
      }

      //TODO:f: In what case do we need to change the local file during an upload? When password
      // was successfully changed on a remote machine - so circumstance 3. But we already handle
      // that during refresh. So perhaps we never need to do it here. Unless the user also made a
      // change to this local password file before signing in with the new password... probably
      // very rare though so will defer support for that for now.

      final lastRemoteEtag = SyncRecord.lastEtag(prefs, user);

      String remoteEtag;
      try {
        remoteEtag = await _remoteVaultRepo.latestEtag(user);
        trace.mark('check server version');
      } on KeeLoginRequiredException {
        l.w(
          'Unable to determine latest remote file etag due to authentication error. User recently changed password elsewhere?',
        );
        handleUploadAuthError(updatedLocalFile, PasswordMismatchRecoverySituation.remoteUserDiffers);
        return;
      } on KeeServiceTransportException catch (e) {
        final message = e.handle('Error establishing current remote file version');
        emitError(message);
        return;
      } on KeeMissingPrimaryDBException {
        emitKeeMissingPrimaryDBExceptionError();
        return;
      } on KeeSubscriptionExpiredException {
        emitError(CurrentStrings.current.expiredWhileSignedIn, forceNotLoaded: true);
        return;
      } on KeeAccountUnverifiedException {
        handleEmailVerificationError();
        return;
      } on Exception catch (e) {
        final message =
            'Error establishing current remote file version. There may be more information in this message: $e';
        l.e(message);
        emitError(message, toast: true);
        return;
      }
      if (_closedSinceStarted) {
        l.w(
          'Upload aborted because Vault is no longer loaded. User forcibly locked while waiting on network activity?',
        );
        return;
      }
      if (!SyncRecord.sameEtag(remoteEtag, lastRemoteEtag)) {
        // files.current and files.remoteMergeTarget start the same when this function begins but user may modify current at any time (e.g. if we wait for remote HEAD for a long time).
        _logRemoteVersionChange(prefs, user, 'upload', remoteEtag: remoteEtag, remoteVersionId: null);

        emit(
          VaultReconcilingUpload(updatedLocalFile, state is VaultSaving ? (state as VaultSaving).locally : false, true),
        );
        RemoteVaultFile latestRemoteFile;
        LockedVaultFile? latestLockedRemoteFile;
        try {
          latestLockedRemoteFile = await _remoteVaultRepo.download(user, credsRemote, null);
          trace.mark('download');
          trace.note('downloaded bytes', latestLockedRemoteFile?.kdbxBytes.length ?? 0);
          l.i('[sync] upload downloaded server version ${latestLockedRemoteFile?.versionId} to merge');
        } on KeeLoginRequiredException {
          // This should be rare because we've recently retrieved or checked our download auth token but can happen sometimes, maybe on very slow networks when the user is changing their master password elsewhere concurrently.
          l.w(
            'Unable to download latest remote file for local merging due to authentication error. User recently changed password elsewhere?',
          );
          handleUploadAuthError(updatedLocalFile, PasswordMismatchRecoverySituation.remoteUserDiffers);
          return;
        } on KeeServiceTransportException catch (e) {
          final message = e.handle('Error while downloading more recent changes from remote');
          emitError(message);
          return;
        } on KeeMissingPrimaryDBException {
          emitKeeMissingPrimaryDBExceptionError();
          return;
        } on KeeSubscriptionExpiredException {
          emitError(CurrentStrings.current.expiredWhileSignedIn, forceNotLoaded: true);
          return;
        } on KeeAccountUnverifiedException {
          handleEmailVerificationError();
          return;
        } on Exception catch (e) {
          final message =
              'Error while downloading more recent changes from remote. There may be more information in this message: $e';
          l.e(message);
          emitError(message, toast: true);
          return;
        }
        if (_closedSinceStarted) {
          l.w(
            'Upload aborted because Vault is no longer loaded. User forcibly locked while waiting on network activity?',
          );
          return;
        }
        if (latestLockedRemoteFile != null &&
            SyncRecord.isLastSynchronised(prefs, user, latestLockedRemoteFile.kdbxBytes)) {
          // Not a change: the very copy that this device last uploaded or downloaded, whose ETag compared differently
          l.i('[sync] upload found the copy this device last synchronised, under etag $remoteEtag; nothing to merge');
        } else {
          try {
            latestRemoteFile = await RemoteVaultFile.unlock(latestLockedRemoteFile!);
            trace.mark('open server copy');
            if (recovery == PasswordMismatchRecoverySituation.remoteFileDiffers) {
              await _rememberRemoteFilePasswordForQuickUnlock(credsRemote, latestRemoteFile);
            }
          } on KdbxInvalidKeyException {
            // The server copy does not open with this password: it was changed on another device while this one's
            // session still worked (or, with recovery, the password just entered is wrong). The user is asked for the
            // server copy's password, as a refresh does. Entering it retries this upload with that password, and the
            // merge then adopts it, being the newer master key.
            //
            // The update is also staged, so that opening the vault again can resolve it if the password is never
            // entered here. etags and version ids are lost when staging an update, so the next refresh or upload
            // downloads it again and merges it, which changes nothing but is inefficient.
            await _localVaultRepo.stageUpdate(user, latestLockedRemoteFile);
            l.w('The server copy did not open with the password being used for this upload (recovery: $recovery)');
            // The upload pending marker stays set, so nothing saved on this device is forgotten
            handleUploadAuthError(updatedLocalFile, PasswordMismatchRecoverySituation.remoteFileDiffers);
            return;
          } on Exception catch (e) {
            final message =
                'Error while unlocking more recent changes from remote. There may be more information in this message: $e';
            l.e(message);
            emitError(message, toast: true);
            return;
          }
          if (_closedSinceStarted) {
            l.w(
              'Upload aborted because Vault is no longer loaded. User forcibly locked while waiting on unlock activity?',
            );
            return;
          }
          try {
            final updatedVaultFile = await _updateLocalVaultFile(user, updatedLocalFile, latestRemoteFile);
            trace.mark('merge');
            if (updatedVaultFile == null) {
              throw Exception('Unexpected error while updating local vault file.');
            }
            updatedLocalFile = updatedVaultFile;
          } on Exception catch (e) {
            final message =
                'Error while merging more recent changes from remote. There may be more information in this message: $e';
            l.e(message);
            emitError(message, toast: true);
            return;
          }
          if (_closedSinceStarted) {
            l.w(
              'Upload aborted because Vault is no longer loaded. User forcibly locked while waiting on merge activity?',
            );
            return;
          }
          // At this point we can refresh the visible vault to include the results of the merge from remote, although if the user was editing again by now, the current vault shown to them won't yet be changed.
          emit(VaultSaving(updatedLocalFile, state is VaultSaving ? (state as VaultSaving).locally : false, true));

          l.d('finished merging in more recent remote contents');
        }
      } else {
        l.d('no merge with remote contents required');
      }

      // The server will enforce a maximum length but we don't want to waste bandwidth by sending
      // a file we know is too large. User could resolve in this app instance or on a
      // remote instance because the next upload attempt would find that a new smaller file
      // has been stored remotely. Of course, the merge operation from remote is broadly
      // conservative so they may not free up as much space as expected but it will
      // work in some situations.
      if (updatedLocalFile.files.remoteMergeTargetLocked.kdbxBytes.length > 10000000) {
        final message = CurrentStrings.current.vaultTooLarge;
        l.w('Maximum vault size of 10MB has been exceeded. $message');
        emitError(message, toast: true);
        return;
      }

      try {
        trace.note('bytes', updatedLocalFile.files.remoteMergeTargetLocked.kdbxBytes.length);
        final uploadedLockedFile = await _remoteVaultRepo.upload(user, updatedLocalFile.files.remoteMergeTargetLocked);
        trace.mark('upload');
        await SyncRecord.remember(
          prefs,
          user,
          etag: uploadedLockedFile.etag,
          versionId: uploadedLockedFile.versionId,
          bytes: updatedLocalFile.files.remoteMergeTargetLocked.kdbxBytes,
        );

        // A pending upload doesn't stop us from beginning a new upload attempt so it's OK that
        // we remain in that state until the process has completed successfully.
        await prefs.setBool('user.${user.email}.uploadPending', false);
        safeEmitLoaded(updatedLocalFile);

        // Perhaps could do this after a redownload/merge too, to cover the case where
        // that all works but the download fails and the user had made some remote changes
        // to synced app settings. Could be a little risky to change config during the
        // upload process though, if not now then when some future synced settings are
        // added to the system. Since things appear to work well at the moment, we
        // will defer this until a definitive real world benefit is confirmed.
        await _adoptGeneratorPresets(updatedLocalFile.files.current, mayWrite: false);
      } on KeeLoginRequiredException {
        handleUploadAuthError(updatedLocalFile, PasswordMismatchRecoverySituation.remoteUserDiffers);
        return;
      } on KeeMissingPrimaryDBException {
        emitKeeMissingPrimaryDBExceptionError();
        return;
      } on KeeServiceTransportException catch (e) {
        final message = e.handle('Error uploading');
        emitError(message);
        return;
      } on KeeSubscriptionExpiredException {
        emitError(CurrentStrings.current.expiredWhileSignedIn, forceNotLoaded: true);
        return;
      } on KeeAccountUnverifiedException {
        handleEmailVerificationError();
        return;
      } on Exception catch (e) {
        final message = 'Error uploading. There may be more information in this message: $e';
        l.e(message);
        emitError(message, toast: true);
        return;
      }
    } else {
      l.e('upload called while vault is not loaded');
    }
  }

  KdbxEntry? findEntryByUuid(String uuid) {
    //TODO:f: Create a cache of this and group map, ideally within kdbx.dart in order to simplify invalidation upon entry changes
    return currentVaultFile!.files.current.body.rootGroup.getAllEntries()[uuid];
  }

  KdbxGroup? findGroupByUuid(String uuid) {
    return currentVaultFile!.files.current.body.rootGroup.getAllGroups()[uuid];
  }

  KdbxGroup findGroupByUuidOrRoot(String uuid) {
    return currentVaultFile!.files.current.body.rootGroup.getAllGroups()[uuid] ??
        currentVaultFile!.files.current.body.rootGroup;
  }

  KdbxEntry createEntry({required KdbxGroup group}) {
    l.t('VaultCubit.createEntry');
    final destinationGroup = group;
    final entry = KdbxEntry.create(currentVaultFile!.files.current, destinationGroup);
    destinationGroup.addEntry(entry);
    return entry;
  }

  void createGroup({required String parent, required String name}) {
    final parentGroup = currentVaultFile!.files.current.findGroupByUuid(KdbxUuid(parent));
    currentVaultFile!.files.current.createGroup(parent: parentGroup, name: name);
    reemitLoadedState();
  }

  void reportPasswordChangeError(String? error) {
    if (state is VaultChangingPassword) {
      emit(VaultChangingPassword((state as VaultChangingPassword).vault, error));
    }
  }

  void reemitLoadedState() {
    if (state is VaultUpdatingLocalFromRemote) {
      final castState = state as VaultUpdatingLocalFromRemote;
      emit(VaultUpdatingLocalFromRemote(castState.vault));
    } else if (state is VaultUpdatingLocalFromAutofill) {
      final castState = state as VaultUpdatingLocalFromAutofill;
      emit(VaultUpdatingLocalFromAutofill(castState.vault));
    } else if (state is VaultRefreshCredentialsRequired) {
      final castState = state as VaultRefreshCredentialsRequired;
      emit(
        VaultRefreshCredentialsRequired(
          castState.vault,
          castState.reason,
          castState.causedByInteraction,
          castState.recovery,
        ),
      );
    } else if (state is VaultRefreshing) {
      final castState = state as VaultRefreshing;
      emit(VaultRefreshing(castState.vault));
    } else if (state is VaultBackgroundError) {
      final castState = state as VaultBackgroundError;
      emit(VaultBackgroundError(castState.vault, castState.message, castState.toast, retryable: castState.retryable));
    } else if (state is VaultUploadCredentialsRequired) {
      final castState = state as VaultUploadCredentialsRequired;
      emit(VaultUploadCredentialsRequired(castState.vault, castState.causedByInteraction, castState.recovery));
    } else if (state is VaultChangingPassword) {
      final castState = state as VaultChangingPassword;
      emit(VaultChangingPassword(castState.vault, castState.error));
    } else if (state is VaultReconcilingUpload) {
      final castState = state as VaultReconcilingUpload;
      emit(VaultReconcilingUpload(castState.vault, castState.locally, castState.remotely));
    } else if (state is VaultSaving) {
      final castState = state as VaultSaving;
      emit(VaultSaving(castState.vault, castState.locally, castState.remotely));
    } else if (state is VaultLoaded) {
      final castState = state as VaultLoaded;
      emit(VaultLoaded(castState.vault));
    }
  }

  bool safeEmitLoaded(LocalVaultFile v) {
    if (state.runtimeType == VaultRefreshing ||
        state.runtimeType == VaultUpdatingLocalFromRemote ||
        state.runtimeType == VaultUpdatingLocalFromAutofill ||
        state.runtimeType == VaultBackgroundError ||
        state.runtimeType == VaultLoaded ||
        state is VaultSaving) {
      emit(VaultLoaded(v));
      return true;
    }
    return false;
  }

  void renameGroup({required String groupUuid, required String name}) {
    final group = currentVaultFile!.files.current.findGroupByUuid(KdbxUuid(groupUuid));
    group.name.set(name);
    reemitLoadedState();
  }

  void deleteGroup({required String groupUuid}) {
    final group = currentVaultFile!.files.current.findGroupByUuid(KdbxUuid(groupUuid));
    currentVaultFile!.files.current.deleteGroup(group, group.isInRecycleBin);
    reemitLoadedState();
  }

  void moveGroup({required String groupUuid, required String newParentUuid}) {
    final group = currentVaultFile!.files.current.findGroupByUuid(KdbxUuid(groupUuid));
    final parent = currentVaultFile!.files.current.findGroupByUuid(KdbxUuid(newParentUuid));
    currentVaultFile!.files.current.move(group, parent);
    reemitLoadedState();
  }

  void emptyRecycleBin() {
    currentVaultFile!.files.current.emptyGroup(currentVaultFile!.files.current.recycleBin!, true);
    reemitLoadedState();
  }

  Future<void> importKdbx(
    LocalVaultFile destination,
    LockedVaultFile source,
    Credentials? sourceCredentials,
    bool causedByInteraction,
    bool manual,
  ) async {
    emit(VaultImporting());
    try {
      l.d('attempting to open source vault');
      final unlockedSourceFile = await LocalVaultFile.unlock(
        source.copyWith(credentials: sourceCredentials),
        importOnly: true,
      );
      l.d('source vault unlocked');
      await destination.files.current.importInSlices(unlockedSourceFile.files.current);
      l.d('source vault imported');
      if (!manual) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setInt('user.current.freeImportedAt', (DateTime.now().millisecondsSinceEpoch / 1000).floor());
      }
      emit(VaultImported(destination, manual));
    } on KdbxInvalidKeyException {
      emit(VaultImportingCredentialsRequired(destination, source, causedByInteraction, manual));
      return;
    } on Exception {
      await emitVaultLoaded(destination, null, safe: false);
      rethrow;
    }
  }

  /// Imports entries built from another app's export. [built] is an in-memory file that is never saved.
  /// Waits for any sync operation (which would otherwise be cut short by the import's states) and imports into the
  /// vault that is open by then, which is [destination] unless an operation has replaced it meanwhile.
  Future<void> importExternal(LocalVaultFile destination, KdbxFile built, {required String groupName}) {
    return _runInSession('import', () async {
      final target = currentVaultFile ?? destination;
      emit(VaultImporting());
      try {
        await target.files.current.importInSlices(built, groupName: groupName);
        l.d('external data imported');
        emit(VaultImported(target, true, fromPlaintext: true));
      } on Exception {
        await emitVaultLoaded(target, null, safe: false);
        rethrow;
      }
    });
  }

  Future<void> skipLocalFreeKdbxImport(LocalVaultFile destination) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('user.current.freeImportedAt', (DateTime.now().millisecondsSinceEpoch / 1000).floor());
    l.d('free vault import skipped. We faked the imported date.');
    await emitVaultLoaded(destination, null, safe: false);
  }

  Future<bool> localFreeKdbxExists() async {
    return await _localVaultRepo.localFreeExists();
  }

  Future<bool> manageLocalFreeFileImport(bool localFileExists) async {
    final prefs = await SharedPreferences.getInstance();
    int? importedAt;
    try {
      importedAt = prefs.getInt('user.current.freeImportedAt');
    } on Exception {
      // no action required
    }
    final importAlreadyPerformed = importedAt != null;
    final importedLocalFreeFileCanBeDeleted =
        localFileExists &&
        importAlreadyPerformed &&
        DateTime.fromMillisecondsSinceEpoch(importedAt * 1000).add(const Duration(days: 90)).isBefore(DateTime.now());
    if (importedLocalFreeFileCanBeDeleted) {
      final deleted = await _localVaultRepo.removeFreeUser();
      if (deleted) {
        await prefs.remove('user.current.freeImportedAt');
      }
      return false;
    }
    return localFileExists && !importAlreadyPerformed;
  }

  Future<bool> forceLocalFreeFileDelete() async {
    final prefs = await SharedPreferences.getInstance();

    final deleted = await _localVaultRepo.removeFreeUser();
    if (deleted) {
      await prefs.remove('user.current.freeImportedAt');
      return true;
    }
    return false;
  }

  Future<Uint8List?> loadFreeFileForExport() async {
    final localFreeFile = await _localVaultRepo.loadFreeUserLocked();
    return localFreeFile?.kdbxBytes;
  }

  Future<void> changeFreeUserPassword(String password) async {
    VaultState s = state;
    try {
      if (isPasswordChangingSuspended()) {
        const message =
            'User tried to change password while cubit prevented it. This is extremely unlikely to happen and retrying should resolve the issue.';
        l.w(message);
        throw VaultPasswordChangeException(message);
      }
      if (s is VaultSaving) {
        const message = 'Can\'t change password while vault is being saved. Try again later.';
        l.e(message);
        throw VaultPasswordChangeException(message);
      }
      if (s is VaultLoaded) {
        l.d('changing KDBX password');
        final protectedValue = ProtectedValue.fromString(password);
        final credentialsWithStrength = StrengthAssessedCredentials(protectedValue, []);
        s.vault.files.current
          ..changeCredentials(credentialsWithStrength.credentials)
          ..header.writeKdfParameters(credentialsWithStrength.createNewKdfParameters());
        await save(null);
        l.d('KDBX password changed');
      }
    } on VaultPasswordChangeException catch (e) {
      reportPasswordChangeError(e.cause);
    } on Exception catch (e) {
      reportPasswordChangeError(
        'There was a problem saving your new password. Please try again in a moment and then check that your device storage has free space and is not faulty. Further information may follow: ${e.toString()}',
      );
    }
  }

  Future<void> changeRemoteUserPassword(String password) async {
    VaultState s = state;
    if (isPasswordChangingSuspended()) {
      const message =
          'User tried to change password while cubit prevented it. This is extremely unlikely to happen and retrying should resolve the issue.';
      l.w(message);
      throw Exception(message);
    }
    if (s is VaultSaving) {
      const message = 'Can\'t change password while vault is being saved. Try again later.';
      l.e(message);
      throw Exception(message);
    }
    final user = _accountCubit.currentUserIfIdKnown;
    if (user == null) {
      const message = 'User not known. Cannot change remote user password if we don\'t know this.';
      l.e(message);
      throw Exception(message);
    }
    if (s is VaultChangingPassword) {
      final protectedValue = ProtectedValue.fromString(password);
      try {
        await _accountCubit.changePassword(protectedValue, (User user) async {
          l.d('changing KDBX password');
          final credentialsWithStrength = StrengthAssessedCredentials(protectedValue, user.emailParts);
          s.vault.files.current
            ..changeCredentials(credentialsWithStrength.credentials)
            ..header.writeKdfParameters(credentialsWithStrength.createNewKdfParameters());
          await save(user);
          l.d('KDBX password changed and uploaded');
          return true;
        });
      } on VaultPasswordChangeException catch (e) {
        reportPasswordChangeError(e.cause);
      }
    }
  }

  /// Why an account-level change (email address or password) cannot begin now, or null if it can. Nothing is emitted:
  /// the caller shows the message where the user asked, not via the sync error indicator. An entry that is open but
  /// unmodified (the wide layout always shows one) does not block, only unsaved changes do.
  String? accountChangeBlockedReason() {
    if (currentVaultFile == null) return null;
    final s = state;
    if (s is! VaultLoaded ||
        s is VaultRefreshing ||
        s is VaultSyncCredentialsRequired ||
        s is VaultBackgroundError ||
        s is VaultSaving) {
      return CurrentStrings.current.accountChangeWaitForSync;
    }
    if (hasUnsavedChanges) return CurrentStrings.current.accountChangeSaveFirst;
    return null;
  }

  /// Returns true if the email change has begun. Otherwise the reason is in [accountChangeBlockedReason].
  bool startEmailChange() {
    if (accountChangeBlockedReason() != null) return false;
    _accountCubit.startEmailChange();
    signout();
    return true;
  }

  bool beginChangePasswordIfPossible() {
    if (currentVaultFile == null || accountChangeBlockedReason() != null) {
      return false;
    }
    // An open but unmodified entry is simply closed
    if (_entryCubit.state is EntryLoaded) _entryCubit.endEditing(null);
    emit(VaultChangingPassword(currentVaultFile!, null));
    return true;
  }

  /// Merges in what the iOS AutoFill extension has changed. Skipped (and marked as due, so it happens later) while
  /// another sync operation is running or waiting.
  Future<void> autofillMerge(User? user, {bool onlyIfAttemptAlreadyDue = false}) async {
    if (onlyIfAttemptAlreadyDue && !autoFillMergeAttemptDue) {
      return;
    }
    if (_sync.isBusy) {
      autoFillMergeAttemptDue = true;
      return;
    }
    await _runSync('autofill merge', () => _autofillMerge(user, onlyIfAttemptAlreadyDue: onlyIfAttemptAlreadyDue));
  }

  Future<void> _autofillMerge(User? user, {bool onlyIfAttemptAlreadyDue = false}) async {
    if (onlyIfAttemptAlreadyDue && !autoFillMergeAttemptDue) {
      return;
    }

    VaultState s = state;
    if (s is! VaultLoaded || s is VaultRefreshing || s is VaultSaving) {
      autoFillMergeAttemptDue = true;
      return;
    }

    Credentials creds = s.vault.files.current.credentials;

    try {
      autoFillMergeAttemptDue = false;
      emit(VaultUpdatingLocalFromAutofill(s.vault));
      final newFile = await _localVaultRepo.tryAutofillMerge(user, creds, s.vault);

      if (newFile != null && user != null) {
        await _upload(user, newFile);
      } else {
        await emitVaultLoaded(newFile ?? s.vault, user, immediateRemoteRefresh: false, safe: true);
      }
    } on KdbxInvalidKeyException {
      // We ignore this until we have a background service to keep all 3 sources in sync. Until then, it could happen if user changes their password while there are outstanding changes available in the autofill kdbx file. We prevent that locally but not if user makes password change on a different device.
      const message =
          "Merge from Autofill service failed. Changes recently made via your device's Autofill feature (i.e. from a different app) may have been lost so please inspect your vault and correct this manually. The most likely explanation for this problem is that you changed your password on another device before this one was able to integrate your changes from Autofill.";
      l.e(message);
      emitError(message, toast: true);
      return;
    } on Exception catch (e) {
      final message =
          "Merge from Autofill service failed. Changes recently made via your device's Autofill feature (i.e. from a different app) may have been lost so please inspect your vault and correct this manually. Check your device has enough storage space. Otherwise, this error may indicate a faulty operating system or hardware. There may be more information in this message: $e";
      l.e(message);
      emitError(message, toast: true);
      return;
    }
  }

  bool isPasswordChangingSuspended() {
    // Maybe could inspect the filesystem to see if we really need to suspend
    // changing but, especially for local-only users, the suspension period should
    // be very brief. Perhaps even briefer than it would take to wait for the
    // device to check the filesystem.
    return KeeVaultPlatform.isIOS && (autoFillMergeAttemptDue || state is VaultUpdatingLocalFromAutofill);
  }
}

/// What [VaultCubit.applyChangeDurably] returns from its sync turn: the change's result, the saved file, the state the
/// save started from and the session it ran in (the upload after the save needs them).
class _DurableSave<T> {
  const _DurableSave(this.result, this.file, this.from, this.session);

  final T result;
  final LocalVaultFile file;
  final VaultLoaded from;
  final int session;
}

/// Thrown by [VaultCubit.applyExternalChange] when the vault cannot take a change from outside the app right now.
class VaultExternalChangeRefused implements Exception {
  const VaultExternalChangeRefused({required this.busy});

  /// True when a vault is loaded but busy (see [VaultCubit.isBusyState]). False when no vault is loaded.
  final bool busy;

  @override
  String toString() => busy ? 'VaultExternalChangeRefused: the vault is busy' : 'VaultExternalChangeRefused: not open';
}

/// Thrown by [VaultCubit.applyVaultSettings] when the vault cannot take a settings change right now.
class VaultSettingsRefused implements Exception {
  const VaultSettingsRefused({required this.busy});

  /// True when a vault is loaded but busy (see [VaultCubit.isBusyState]). False when no vault is loaded.
  final bool busy;

  @override
  String toString() => busy ? 'VaultSettingsRefused: the vault is busy' : 'VaultSettingsRefused: not open';
}
