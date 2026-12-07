/// The app side of the KeePassRPC service: [VaultCubitKprpcPort] answers the service's reads from the cubits, sends its
/// writes through one [KprpcWriteQueue], and passes its UI calls to the [KprpcUiDelegate] (plan section 9, K1 step 5).
library;

import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/generator_profiles_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/kprpc/jsonrpc/dispatcher.dart';
import 'package:keevault/kprpc/kprpc_ui_delegate.dart';
import 'package:keevault/kprpc/service/kdbx_to_dto.dart';
import 'package:keevault/kprpc/passkeys/passkey_errors.dart';
import 'package:keevault/kprpc/passkeys/passkey_store.dart';
import 'package:keevault/kprpc/service/vault_port.dart';
import 'package:keevault/kprpc/service/write_queue.dart';
import 'package:keevault/logging/logger.dart';
import 'package:keevault/model/password_generator_profile.dart';
import 'package:keevault/password_generation.dart';
import 'package:keevault/vault_backend/user.dart';
import 'package:keevault/vault_settings/vault_display_name.dart';

/// The name the extension shows for a vault that has no name (plan section 7.3).
const String kprpcDefaultDatabaseName = 'Kee Vault';

/// The prefix of the database identity (`fileName`), followed by `KeeVault.Config.randomId`.
const String kprpcDatabaseFileNamePrefix = 'keevault:';

/// The KeePassRPC port over the app's cubits. Every member is synchronous and cheap, as the port requires.
///
/// Identity. The vault's `KeeVault.Config.randomId` is the database identity. Until it is stored in the vault,
/// kdbx.dart invents a new id on every read, so the id handed out in this run is kept in memory, and it is stored
/// once through the write queue the first time the extension reads it while it is connected
/// ([extensionConnected]). The stored write goes through [applyChange] like any other change, so the vault is never
/// marked dirty outside the queue.
///
/// Addon settings. `KeeVault.Config.addon` is cached while the vault is open, and the cache is returned while the
/// vault is locked, so the extension's settings sync does not see defaults after a lock. The cache is cleared when
/// the vault is closed for good (signed out or removed) and when the account changes. Until the vault has been open
/// again after that, the settings are unknown ([addonSettingsKnown] is false).
class VaultCubitKprpcPort implements KprpcVaultPort {
  VaultCubitKprpcPort({
    required this.vaultCubit,
    required this.accountCubit,
    required this.entryCubit,
    required this.generatorProfilesCubit,
    required this.delegate,
    required this.loadAppVersion,
    required this.platform,
    this.extensionConnected,
    this.onFocusRequired,
  }) {
    _queue = KprpcWriteQueue(_QueueSignals(this), onEntryChanged: _reloadEditor);
    _subscriptions = [
      vaultCubit.stream.listen(_onVaultState),
      accountCubit.stream.listen(_onAccountState),
      entryCubit.stream.listen((_) => _changes.add(null)),
    ];
    _onAccountState(accountCubit.state);
  }

  final VaultCubit vaultCubit;
  final AccountCubit accountCubit;
  final EntryCubit entryCubit;
  final GeneratorProfilesCubit generatorProfilesCubit;
  final KprpcUiDelegate delegate;

  /// Reads the app's version. Called on the first `GetApplicationMetadata`, never at start-up.
  final Future<String> Function() loadAppVersion;

  @override
  final String platform;

  Future<String>? _appVersion;

  /// The app's version. It is read once, on first use, and kept. A failed read is not kept, so the next call tries
  /// again.
  @override
  Future<String> get appVersion => _appVersion ??= loadAppVersion().catchError((Object error) {
    _appVersion = null;
    throw error;
  });

  /// True while an extension is connected (the event session is live, or a WebSocket client is authorised). Identity
  /// is stored in the vault only then.
  final bool Function()? extensionConnected;

  /// Called when the extension asks for something that needs the user to see the app. The web controller sends the
  /// extension a focus request here.
  final void Function()? onFocusRequired;

  late final KprpcWriteQueue _queue;
  final StreamController<void> _changes = StreamController<void>.broadcast();
  late final List<StreamSubscription<dynamic>> _subscriptions;

  // Identity state, kept for this run. The root uuid tells which vault the id belongs to.
  String? _sessionRoot;
  String? _sessionRandomId;
  String? _sessionName;
  bool _persistScheduled = false;

  // The addon settings last seen while the vault was open.
  Map<String, dynamic>? _cachedAddon;

  // True once [_cachedAddon] was read from an open vault (it may be null because the vault has no addon settings).
  bool _addonKnown = false;

  // The account the cache belongs to. A different user object means a sign-out or an account change.
  User? _lastUser;

  // ---- Reads -------------------------------------------------------------------------------------------------------

  @override
  KdbxFile? get openFile {
    final state = vaultCubit.state;
    return state is VaultLoaded ? state.vault.files.current : null;
  }

  @override
  KprpcDatabaseIdentity get identity {
    final file = openFile;
    if (file != null) _rememberIdentity(file);
    return KprpcDatabaseIdentity(
      fileName: '$kprpcDatabaseFileNamePrefix${_sessionRandomId ?? ''}',
      name: _sessionName ?? kprpcDefaultDatabaseName,
    );
  }

  @override
  Map<String, dynamic>? get addonSettings {
    _readAddon();
    return _cachedAddon;
  }

  @override
  bool get addonSettingsKnown {
    _readAddon();
    return _addonKnown;
  }

  /// Caches the addon settings of the open vault, if one is open.
  void _readAddon() {
    final file = openFile;
    if (file == null) return;
    _cachedAddon = file.body.meta.keeVaultSettings.addon;
    _addonKnown = true;
  }

  /// The string shown to the user in the extension, which the extension sends back to [generatePassword]. It is the
  /// profile's display title, unless that is empty or would be ambiguous among the enabled profiles (including a title
  /// equal to another profile's name), when the stable name is used instead.
  static String _displayNameFor(PasswordGeneratorProfile profile, List<PasswordGeneratorProfile> enabled) {
    final title = profile.title.trim();
    if (title.isEmpty) return profile.name;
    final ambiguous = enabled.any(
      (other) => !identical(other, profile) && (other.title.trim() == title || other.name == title),
    );
    return ambiguous ? profile.name : title;
  }

  @override
  List<String> get passwordProfileNames {
    final state = generatorProfilesCubit.state;
    if (state is! GeneratorProfilesEnabled) return const [];
    final enabled = state.enabled;
    return [for (final profile in enabled) _displayNameFor(profile, enabled)];
  }

  @override
  String? generatePassword(String profileName) {
    final state = generatorProfilesCubit.state;
    if (state is! GeneratorProfilesEnabled) return null;
    final enabled = state.enabled;
    // Stable name first so anything the extension stored from before titles were sent keeps working. Then the exact
    // string we advertised, which also covers a title that differs from every name.
    final profile = profileName.isEmpty
        ? _defaultProfile(state)
        : enabled.firstWhereOrNull((p) => p.name == profileName) ??
              enabled.firstWhereOrNull((p) => _displayNameFor(p, enabled) == profileName);
    if (profile == null) return null;
    return generatePasswordForProfile(profile);
  }

  /// The profile the settings name as default when it is enabled, otherwise the first enabled profile.
  PasswordGeneratorProfile _defaultProfile(GeneratorProfilesEnabled state) {
    final preferred = state.all.firstWhereOrNull((p) => p.name == state.profileSettings.defaultProfileName);
    if (preferred != null && state.enabled.any((p) => p.name == preferred.name)) return preferred;
    return state.enabled.first;
  }

  // ---- UI actions --------------------------------------------------------------------------------------------------

  @override
  void requestUnlock() {
    onFocusRequired?.call();
    delegate.requestUnlock();
  }

  @override
  void focusApp() {
    onFocusRequired?.call();
    delegate.focusApp();
  }

  @override
  void openEntry(String uuid) {
    final file = openFile;
    if (file == null) return;
    final entry = _findEntry(file, uuid);
    if (entry == null) {
      l.w('kprpc: an entry to open is not in the vault');
      return;
    }
    delegate.openEntry(entry);
  }

  @override
  void openGroup(String uuid) {
    final file = openFile;
    if (file == null) return;
    final group = file.body.rootGroup.getAllGroups().values.firstWhereOrNull((g) => kprpcUuidHex(g.uuid) == uuid);
    if (group == null) {
      l.w('kprpc: a group to open is not in the vault');
      return;
    }
    delegate.openGroup(group);
  }

  @override
  void notifyEntryProblem(String entryUuid, KprpcEntryProblem problem) =>
      delegate.notifyEntryProblem(entryUuid, problem);

  // ---- Writes ------------------------------------------------------------------------------------------------------

  @override
  Future<T> applyChange<T>(T Function(KdbxFile file) change, {String? entryUuid, bool Function(T result)? needsSave}) {
    return _queue.run<T>(
      entryUuid: entryUuid,
      apply: () async {
        try {
          return await vaultCubit.applyExternalChange<T>(change, needsSave: needsSave);
        } on VaultExternalChangeRefused catch (e) {
          throw KprpcMethodException(e.busy ? kprpcVaultBusyMessage : kprpcNoDatabaseOpenMessage);
        }
      },
    );
  }

  @override
  Future<T> applyChangeDurably<T>(
    T Function(KdbxFile file) change,
    void Function(KdbxFile file, T result) rollback, {
    String? entryUuid,
  }) async {
    try {
      return await _queue.run<T>(
        entryUuid: entryUuid,
        busyWait: kprpcDurableBusyTimeout,
        apply: () => vaultCubit.applyChangeDurably<T>(change, rollback, busyTimeout: kprpcDurableBusyTimeout),
      );
    } on VaultExternalChangeRefused catch (e) {
      // A busy vault and a closed one are different answers, so the extension can tell the user which
      throw e.busy
          ? const PasskeyError(PasskeyErrorCodes.storageFailed, 'Kee Vault is busy. Nothing was changed.')
          : const PasskeyError(PasskeyErrorCodes.dbLocked, 'No database is open.');
    } on KprpcMethodException catch (e) {
      // The write queue's own refusals: a locked vault, a busy vault, or an entry that stays in an unsaved edit
      if (e.message == kprpcNoDatabaseOpenMessage) {
        throw const PasskeyError(PasskeyErrorCodes.dbLocked, 'No database is open.');
      }
      throw const PasskeyError(
        PasskeyErrorCodes.storageFailed,
        'Kee Vault could not save the change. Nothing was changed.',
      );
    }
  }

  @override
  bool get canCreatePasskeys => passkeyCanCreate(
    vaultLoaded: vaultCubit.state is VaultLoaded,
    // The demo vault is never loaded into VaultCubit (DemoVaultFile is not a LocalVaultFile), so this is always false
    isDemo: false,
    // The app has no read-only vault state today: a loaded vault is writable. The parameter is kept for when one exists
    readOnly: false,
    autofilling: vaultCubit.isAutofilling(),
  );

  /// Called by the queue after a change to an entry that was open and clean in the editor. Reloads the editor so that
  /// it does not later save stale values over the change.
  void _reloadEditor(String entryUuid) {
    final state = entryCubit.state;
    if (state is! EntryLoaded || state.entry.isDirty) return;
    final uuid = state.entry.uuid;
    if (uuid == null || kprpcUuidHex(uuid) != entryUuid) return;
    final file = openFile;
    if (file == null) return;
    final entry = _findEntry(file, entryUuid);
    if (entry != null) entryCubit.startEditing(entry);
  }

  // ---- Identity ----------------------------------------------------------------------------------------------------

  void _rememberIdentity(KdbxFile file) {
    final root = kprpcUuidHex(file.body.rootGroup.uuid);
    if (root != _sessionRoot) {
      _sessionRoot = root;
      _sessionRandomId = null;
      _persistScheduled = false;
    }
    final stored = _storedRandomId(file);
    // kdbx.dart generates the id when the vault has none. It is only kept for this run until it is stored.
    _sessionRandomId = stored ?? _sessionRandomId ?? file.body.meta.keeVaultSettings.randomId;
    _sessionName = _nameOf(file);
    if (stored == null && (extensionConnected?.call() ?? false)) _schedulePersist();
  }

  void _schedulePersist() {
    if (_persistScheduled) return;
    _persistScheduled = true;
    final id = _sessionRandomId;
    if (id == null) return;
    unawaited(
      applyChange<void>((file) {
        final meta = file.body.meta;
        // Writes the id this run has already handed out, so that the stored id matches what the extension has.
        if (_storedRandomId(file) == null) meta.keeVaultSettings = meta.keeVaultSettings.copyWith(randomId: id);
      }).catchError((Object error) {
        // Allow a later read to try again. The error type only: nothing about the vault goes to the log.
        _persistScheduled = false;
        l.w('kprpc: could not store the vault identity (${error.runtimeType})');
      }),
    );
  }

  /// The `randomId` stored in `KeeVault.Config`, or null when there is none (or it cannot be read).
  static String? _storedRandomId(KdbxFile file) {
    final raw = file.body.meta.customData['KeeVault.Config']?.value;
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final id = decoded['randomId'];
      return id is String && id.isNotEmpty ? id : null;
    } on FormatException {
      return null;
    }
  }

  /// Same name the app shows for the vault: the database name, else the root group's name, else the app default
  static String _nameOf(KdbxFile file) => vaultDisplayName(file);

  // ---- State handlers ----------------------------------------------------------------------------------------------

  void _onVaultState(VaultState state) {
    if (state is VaultInitial) {
      // Signed out or removed: the next vault may be a different one.
      _cachedAddon = null;
      _addonKnown = false;
      _sessionRoot = null;
      _sessionRandomId = null;
      _sessionName = null;
      _persistScheduled = false;
    }
    // Read the settings while the vault is open, so that they are known after a lock even if no client asked meanwhile.
    _readAddon();
    _changes.add(null);
  }

  void _onAccountState(AccountState state) {
    if (state is AccountUnknown || state is AccountInitial) {
      _cachedAddon = null;
      _addonKnown = false;
      _lastUser = null;
      return;
    }
    if (state is! AccountChosen) return;
    final user = state.user;
    final previous = _lastUser;
    if (previous != null && !identical(previous, user)) {
      _cachedAddon = null;
      _addonKnown = false;
    }
    _lastUser = user;
  }

  void dispose() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_changes.close());
  }

  KdbxEntry? _findEntry(KdbxFile file, String uuid) {
    return file.body.rootGroup
        .getAllEntries(enterRecycleBin: true)
        .values
        .firstWhereOrNull((e) => kprpcUuidHex(e.uuid) == uuid);
  }
}

/// The write queue's view of the app: the vault's busy state, the locked state and the entry open in the editor.
class _QueueSignals implements KprpcWriteSignals {
  _QueueSignals(this._port);

  final VaultCubitKprpcPort _port;

  @override
  bool get isBusy => VaultCubit.isBusyState(_port.vaultCubit.state);

  @override
  bool get isLocked => _port.vaultCubit.state is! VaultLoaded;

  @override
  KprpcEditedEntry? get editedEntry {
    final state = _port.entryCubit.state;
    if (state is! EntryLoaded) return null;
    final uuid = state.entry.uuid;
    if (uuid == null) return null;
    return KprpcEditedEntry(uuid: kprpcUuidHex(uuid), dirty: state.entry.isDirty);
  }

  @override
  Stream<void> get changes => _port._changes.stream;
}
