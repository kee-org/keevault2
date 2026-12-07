/// The boundary between the KeePassRPC service and the app (plan §6.1).
///
/// The service reads the open vault through [KprpcVaultPort], reads the app settings it needs, and asks the app for
/// UI actions through the same port. It never touches cubits or widgets. Tests use `FakeKprpcVaultPort`
/// (test/kprpc/service).
library;

import 'package:kdbx/kdbx.dart';

/// The version reported when the app's version cannot be read, or cannot be read on this platform (the web build has no
/// version to read offline).
const String kprpcUnknownAppVersion = 'unknown';

/// How long a durable write waits for a busy vault before it fails (plan D6). It leaves margin inside the extension's
/// 30 s RPC timeout.
const Duration kprpcDurableBusyTimeout = Duration(seconds: 20);

/// Identifies the vault to the extension, as KeePassRPC's `fileName` and `name` identify a database (plan §7.3).
class KprpcDatabaseIdentity {
  const KprpcDatabaseIdentity({required this.fileName, required this.name});

  /// `keevault:` followed by `KeeVault.Config.randomId`. It is stored in the vault, so it is the same on every device.
  final String fileName;

  /// The vault's database name, or "Kee Vault" when it has none.
  final String name;
}

/// A problem with one entry that the app shows once (plan §8.2). The port must not show the same problem twice for
/// the same entry in one session. The service already reports each problem once per service instance.
enum KprpcEntryProblem {
  /// A regular expression in the entry's URL matchers cannot be compiled. The pattern is skipped.
  invalidRegex,

  /// The entry's Kee configuration cannot be read. The entry is matched with the default configuration.
  invalidConfiguration,
}

/// What the service needs from the app. Every member is synchronous and cheap; the app adapter answers from its
/// current state.
abstract interface class KprpcVaultPort {
  // ---- Reads -------------------------------------------------------------------------------------------------------

  /// The open vault, or null when the vault is locked or closed. Every request reads this again.
  KdbxFile? get openFile;

  /// The identity of the vault. Known even when the vault is locked.
  KprpcDatabaseIdentity get identity;

  /// The `addon` map of `KeeVault.Config` (`{prefs: {...}, version: n}`), or null when the vault has none, or when it
  /// is locked. The service sends Kee Vault 1's defaults in that case, unless [addonSettingsKnown] is false.
  Map<String, dynamic>? get addonSettings;

  /// True when [addonSettings] tells what the vault holds: the vault is open, or it has been open since the app started
  /// (or since it was last signed out) and is now locked. False before that, when [addonSettings] is null only because
  /// the settings have not been read, so the service must not report "no settings stored".
  bool get addonSettingsKnown;

  /// The names of the enabled password generator profiles, in display order.
  List<String> get passwordProfileNames;

  /// A password from the profile called [profileName]. An empty name means the default profile. Returns null when no
  /// profile has that name. The password must never be logged.
  String? generatePassword(String profileName);

  /// The Kee Vault version, for `GetApplicationMetadata`. For example `1.2.3`. It is read only when a client asks for
  /// it, so it may take time (the package information is read from the platform on first use). It may throw; the
  /// service then answers with [kprpcUnknownAppVersion].
  Future<String> get appVersion;

  /// The platform name, for `GetApplicationMetadata`. For example `android`, `linux` or `web`.
  String get platform;

  // ---- UI actions (the service calls them, the app shows them) ------------------------------------------------------

  /// Brings the app forward and shows the "Kee wants to fill, unlock" banner (plan §7.3). Called when the vault is
  /// locked and the extension asks for an entry.
  void requestUnlock();

  /// Brings the app forward.
  void focusApp();

  /// Opens the entry with the uuid (32 upper-case hex characters) in the editor.
  void openEntry(String uuid);

  /// Opens the group with the uuid (32 upper-case hex characters) in the group editor or filter.
  void openGroup(String uuid);

  /// A problem with one entry, to show once (plan §8.2). The argument is the entry's uuid in hex. It is not a secret.
  void notifyEntryProblem(String entryUuid, KprpcEntryProblem problem);

  // ---- Writes ------------------------------------------------------------------------------------------------------

  /// Runs [change] on the open vault and saves it as a user edit does (plan P1-D5). The app adapter sends it through the
  /// write queue (`KprpcWriteQueue`), which waits until the vault is idle and until an unsaved edit of [entryUuid] is
  /// over, then calls `VaultCubit.applyExternalChange`.
  ///
  /// [entryUuid] is the entry the change is about (32 upper-case hex), or null when the change is to no entry in
  /// particular (AddEntry, UpdateAddonSettings). If [change] throws, nothing is saved and the exception is passed on.
  ///
  /// [needsSave], when given, is asked about the result of [change]. When it answers false and the vault has no unsaved
  /// changes, nothing is saved, so no DATABASE_SAVED signal is sent. Without it the vault is always saved.
  ///
  /// Throws `KprpcMethodException` when no vault is open, the vault stays busy, or an edit of the entry stays unsaved.
  Future<T> applyChange<T>(T Function(KdbxFile file) change, {String? entryUuid, bool Function(T result)? needsSave});

  /// Runs [change] on the open vault and returns its result once the **local** save has completed (plan P4.2, D6), for
  /// the passkey writes. The upload goes on in the background with the normal retries. A busy vault is waited for at most
  /// [kprpcDurableBusyTimeout] (20 s), then the write fails. If the local save fails, [rollback] runs with the result and
  /// removes what [change] added, and the write fails. Both failures are a `PasskeyError` with code `PASSKEY_STORAGE_FAILED`
  /// (`PASSKEY_DB_LOCKED` when no vault is open). If [change] throws, nothing is saved and its exception is passed on.
  Future<T> applyChangeDurably<T>(
    T Function(KdbxFile file) change,
    void Function(KdbxFile file, T result) rollback, {
    String? entryUuid,
  });

  /// Whether a passkey may be created in the open vault now (`passkeyCanCreate`): a vault is loaded, it is not the demo
  /// vault, it is writable and the app is not in autofill mode. False while the vault is locked.
  bool get canCreatePasskeys;
}
