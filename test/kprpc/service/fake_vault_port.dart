import 'package:kdbx/kdbx.dart';
import 'package:keevault/kprpc/jsonrpc/dispatcher.dart';
import 'package:keevault/kprpc/passkeys/passkey_errors.dart';
import 'package:keevault/kprpc/service/vault_port.dart';

/// A [KprpcVaultPort] for the tests. It holds a vault (or none, when locked) and records every UI call, so a test can
/// check what the service asked the app to do.
class FakeKprpcVaultPort implements KprpcVaultPort {
  FakeKprpcVaultPort({
    this.openFile,
    KprpcDatabaseIdentity? identity,
    this.addonSettings,
    this.knownAddonSettings,
    List<String>? passwordProfileNames,
    this.generator,
    Future<String> Function()? loadAppVersion,
    this.platform = 'testos',
  }) : loadAppVersion = loadAppVersion ?? (() async => '9.9.9-test'),
       identity = identity ?? const KprpcDatabaseIdentity(fileName: 'keevault:test', name: 'Kee Vault'),
       passwordProfileNames = passwordProfileNames ?? const ['High', 'Pin4'];

  /// The open vault. Set to null to lock it.
  @override
  KdbxFile? openFile;

  @override
  final KprpcDatabaseIdentity identity;

  @override
  Map<String, dynamic>? addonSettings;

  /// What [addonSettingsKnown] answers. When null, it answers true while a vault is open.
  bool? knownAddonSettings;

  @override
  bool get addonSettingsKnown => knownAddonSettings ?? openFile != null;

  @override
  final List<String> passwordProfileNames;

  /// Produces a password for a profile name. The default answers `pw:NAME` for a known profile, and null otherwise.
  final String? Function(String profileName)? generator;

  /// Reads the version. Tests pass a loader that throws to check the service's fallback.
  final Future<String> Function() loadAppVersion;

  /// How many times the version was read.
  int appVersionReads = 0;

  @override
  Future<String> get appVersion {
    appVersionReads++;
    return loadAppVersion();
  }

  @override
  final String platform;

  /// Every profile name passed to [generatePassword], in order.
  final List<String> generatedProfiles = [];

  int unlockRequests = 0;
  int focusRequests = 0;
  final List<String> openedEntries = [];
  final List<String> openedGroups = [];
  final List<(String, KprpcEntryProblem)> problems = [];

  @override
  String? generatePassword(String profileName) {
    generatedProfiles.add(profileName);
    final custom = generator;
    if (custom != null) return custom(profileName);
    final name = profileName.isEmpty ? passwordProfileNames.first : profileName;
    return passwordProfileNames.contains(name) ? 'pw:$name' : null;
  }

  @override
  void requestUnlock() => unlockRequests++;

  @override
  void focusApp() => focusRequests++;

  @override
  void openEntry(String uuid) => openedEntries.add(uuid);

  @override
  void openGroup(String uuid) => openedGroups.add(uuid);

  @override
  void notifyEntryProblem(String entryUuid, KprpcEntryProblem problem) => problems.add((entryUuid, problem));

  /// The entry uuid given with each [applyChange], in order (null for a change to no entry in particular).
  final List<String?> appliedEntryUuids = [];

  /// When true, the next [applyChange] runs its change and then fails as a save does when it cannot write the file (the
  /// real port passes the save error on). The flag is then cleared. Nothing is rolled back, as for the app's own save.
  bool failNextChange = false;

  /// Applies [change] at once to the open vault. The real port waits in the write queue first, and nothing is saved
  /// here. A locked vault gives the queue's "no database" error.
  @override
  Future<T> applyChange<T>(
    T Function(KdbxFile file) change, {
    String? entryUuid,
    bool Function(T result)? needsSave,
  }) async {
    final file = openFile;
    if (file == null) throw const KprpcMethodException('No database is open.');
    appliedEntryUuids.add(entryUuid);
    final result = change(file);
    if (failNextChange) {
      failNextChange = false;
      throw StateError('the database could not be saved');
    }
    return result;
  }

  // ---- Durable writes (passkeys, D6) -------------------------------------------------------------------------------

  /// Whether a passkey may be created. Tests set it to false for the refusal.
  @override
  bool canCreatePasskeys = true;

  /// When true, a durable write fails at once as a busy vault does after its 20 s wait. Nothing is changed.
  bool vaultBusy = false;

  /// When true, the next durable write's local save "fails": [rollback] runs and the write fails with
  /// `PASSKEY_STORAGE_FAILED`. The flag is then cleared.
  bool failNextLocalSave = false;

  /// The number of durable writes whose local save completed.
  int durableSaves = 0;

  /// The number of durable writes that were refused or failed (busy, or a failed local save).
  int durableFailures = 0;

  /// Mirrors the app's durable write: [change] runs at once, and a failed local save runs [rollback] with the result
  /// before the write fails. A closed vault gives `PASSKEY_DB_LOCKED`.
  @override
  Future<T> applyChangeDurably<T>(
    T Function(KdbxFile file) change,
    void Function(KdbxFile file, T result) rollback, {
    String? entryUuid,
  }) async {
    final file = openFile;
    if (file == null) throw const PasskeyError(PasskeyErrorCodes.dbLocked, 'No database is open.');
    if (vaultBusy) {
      durableFailures++;
      throw const PasskeyError(PasskeyErrorCodes.storageFailed, 'Kee Vault is busy. Nothing was changed.');
    }
    appliedEntryUuids.add(entryUuid);
    final result = change(file);
    if (failNextLocalSave) {
      failNextLocalSave = false;
      durableFailures++;
      rollback(file, result);
      throw const PasskeyError(
        PasskeyErrorCodes.storageFailed,
        'The database could not be saved. Nothing was changed.',
      );
    }
    durableSaves++;
    return result;
  }
}
