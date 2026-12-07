/// The passkey store over one open KDBX file: find the stored passkeys for an RP, create one as a new entry, and roll a
/// new entry back (plan P4.2; port of KeePassRPC `Passkeys/PasskeyStore.cs` and `PasskeyWriteJob.cs`, without the UI
/// thread, which the vault port's durable write replaces, D6).
///
/// Nothing here prompts, unlocks, opens or focuses anything (F-02). A locked vault is not passed in at all, so the
/// lookups see only an open, unlocked file. Nothing here saves: the caller saves through the vault port.
///
/// Web-safe: no dart:io. Keys, ids, handles and challenges are never logged, and never leave this library except as
/// the bytes the caller asked for.
library;

import 'dart:typed_data';

import 'package:kdbx/kdbx.dart' as k;
import 'package:keevault/kprpc/dto/enums.dart' as dto_enums;
import 'package:keevault/kprpc/dto/entry_matcher.dart' as dto;
import 'package:keevault/kprpc/dto/kdbx_conversions.dart';
import 'package:keevault/kprpc/matching/kprpc_entry_config.dart';
import 'package:keevault/kprpc/matching/kprpc_matcher.dart' show KprpcMatchException;
import 'package:keevault/kprpc/matching/match_accuracy.dart' show KprpcUrlMatchMethod;
import 'package:keevault/kprpc/passkeys/base64url.dart';
import 'package:keevault/kprpc/passkeys/kpex_fields.dart';
import 'package:keevault/kprpc/passkeys/passkey_crypto.dart';
import 'package:keevault/kprpc/passkeys/passkey_errors.dart';
import 'package:keevault/kprpc/passkeys/passkey_removal.dart';
import 'package:keevault/kprpc/service/kdbx_to_dto.dart';
import 'package:keevault/kprpc/service/kprpc_entry_configuration.dart';

/// The title suffix of a passkey entry (spec 14.6).
const String kprpcPasskeyTitleSuffix = ' (Passkey)';

/// The tag of a passkey entry (spec 14.6).
const String kprpcPasskeyTag = 'Passkey';

final RegExp _uuidText = RegExp(r'^[0-9a-fA-F]{32}$');

/// A stored passkey that matched a lookup. Holds the entry, so it is for this process only: it is never sent to a
/// client as is. Only [credentialId], [rpId], [userName] and [title] are copied out of the entry.
class PasskeyCandidate {
  const PasskeyCandidate({
    required this.entry,
    required this.credentialId,
    required this.rpId,
    required this.userName,
    required this.title,
  });

  final k.KdbxEntry entry;
  final Uint8List credentialId;
  final String rpId;
  final String userName;
  final String title;

  /// The entry's uuid, as 32 upper-case hex characters.
  String get entryUuid => kprpcUuidHex(entry.uuid);
}

/// What to store for a new passkey. The key pair and the credential id are made by the caller before the write, as
/// KeePassRPC does; the write checks them again against the vault as it is then.
class PasskeyCredentialDraft {
  const PasskeyCredentialDraft({
    required this.rpId,
    this.rpName = '',
    this.userName = '',
    required this.userHandle,
    required this.credentialId,
    required this.privateKeyPem,
    this.excludeCredentialIds = const [],
    this.parentGroupUuid,
  });

  /// The RP ID, lower case, already validated by the caller (`RpIdValidator`).
  final String rpId;
  final String rpName;
  final String userName;
  final Uint8List userHandle;
  final Uint8List credentialId;

  /// The PKCS#8 PEM of the new key. Never logged.
  final String privateKeyPem;

  /// The credential ids the request excludes. A stored passkey for this RP with one of them refuses the create.
  final List<Uint8List> excludeCredentialIds;

  /// The group the extension asked for, as 32 hex characters, or null. Used when it resolves to a group outside the
  /// recycle bin; otherwise the Kee home group is used, as AddEntry does.
  final String? parentGroupUuid;
}

/// Whether a database may receive a new passkey now. [vaultLoaded] is false for a locked or closed vault. [isDemo] is
/// the demo vault. [readOnly] is a vault the app will not write. [autofilling] is the app running in autofill mode.
bool passkeyCanCreate({
  required bool vaultLoaded,
  required bool isDemo,
  required bool readOnly,
  required bool autofilling,
}) {
  return vaultLoaded && !isDemo && !readOnly && !autofilling;
}

/// The passkeys in [file] for [rpId] (lower case). With [credentialIds] empty every passkey for the RP is returned,
/// otherwise only those whose decoded credential id equals one of them (byte comparison).
///
/// Skipped: entries in the recycle bin (at any depth), expired entries, entries hidden from Kee (a Hide matcher, or a
/// configuration that cannot be read, as KeePassRPC's `IsHidden`), entries with no credential id, passkeys removed with
/// the removal marker (section 5.3a), passkeys the site said are unknown (the site-unknown marker, section 4 F6, unless
/// [includeSiteUnknown] is set), and entries whose key does not parse as P-256. Each entry's key is parsed at most once
/// per call. [now] is for tests.
///
/// The exclusion check passes [includeSiteUnknown]: a passkey the site no longer knows still counts as stored for it.
///
/// The file must be open and unlocked. This never unlocks or asks for anything.
List<PasskeyCandidate> findPasskeys(
  k.KdbxFile file,
  String rpId, {
  List<Uint8List> credentialIds = const [],
  DateTime? now,
  bool includeSiteUnknown = false,
}) {
  if (rpId.isEmpty) return const [];
  final utcNow = (now ?? DateTime.now()).toUtc();
  final defaultMethod = KprpcDatabaseSettings.fromFile(file).defaultMethod;
  final found = <PasskeyCandidate>[];
  for (final entry in file.body.rootGroup.getAllEntries(enterRecycleBin: true).values) {
    if (!KpexFields.hasPasskey(entry)) continue;
    if (KpexFields.readRelyingParty(entry) != rpId) continue;

    final credentialId = KpexFields.readCredentialId(entry);
    if (credentialId == null || credentialId.isEmpty) continue;
    if (isPasskeyRemoved(entry, credentialId)) continue;
    if (!includeSiteUnknown && isPasskeySiteUnknown(entry)) continue;
    if (!_isRequested(credentialId, credentialIds)) continue;
    if (_inRecycleBin(file, entry.parent) || _isExpired(entry, utcNow)) continue;
    if (_isHiddenFromKee(file, entry, defaultMethod)) continue;

    final pem = KpexFields.readPrivateKeyPemForSigning(entry);
    if (pem == null || !PasskeyCrypto.isP256PrivateKey(pem)) continue;

    found.add(
      PasskeyCandidate(
        entry: entry,
        credentialId: credentialId,
        rpId: rpId,
        userName: KpexFields.readUserName(entry),
        title: entry.getString(k.KdbxKeyCommon.TITLE)?.getText() ?? '',
      ),
    );
  }
  return found;
}

/// Adds [draft] to [file] as a new entry and returns the new entry's uuid (32 upper-case hex). Throws [PasskeyError]
/// and changes nothing when the request is refused.
///
/// The exclusion check and the credential-id uniqueness check run here, against the vault as it is now (plan 14.7
/// rule 2), so a concurrent create that stored the same passkey first is seen. Exclusion is `PASSKEY_EXCLUDED`;
/// a credential id already in use is `PASSKEY_INTERNAL`, as in C#.
///
/// Spec 14.6 conventions: title `"<rpName> (Passkey)"` (the RP ID when the name is empty), URL `https://<rpId>`, tag
/// `Passkey`, the Kee configuration with the `passkey` authentication method and the never-autofill behaviour, and the
/// KPEX strings through [KpexFields]. The title, user name and URL are plain, as in C#.
///
/// The caller saves the file. To undo a failed save, pass the returned uuid to [removeUnsavedPasskeyEntry].
String createPasskeyEntry(k.KdbxFile file, PasskeyCredentialDraft draft, {DateTime? now}) {
  _checkNewCredential(file, draft, now: now);

  final parent = _parentGroupFor(file, draft.parentGroupUuid);
  final name = draft.rpName.isEmpty ? draft.rpId : draft.rpName;

  final entry = k.KdbxEntry.create(file, parent);
  entry.setString(k.KdbxKeyCommon.TITLE, k.PlainValue('$name$kprpcPasskeyTitleSuffix'));
  entry.setString(k.KdbxKeyCommon.USER_NAME, k.PlainValue(draft.userName));
  entry.setString(k.KdbxKeyCommon.URL, k.PlainValue('https://${draft.rpId}'));
  entry.browserSettings = _newBrowserSettings(file);
  KpexFields.writeCredential(
    entry,
    credentialId: draft.credentialId,
    rpId: draft.rpId,
    userName: draft.userName,
    userHandle: draft.userHandle,
    privateKeyPem: draft.privateKeyPem,
  );
  entry.tags.set([kprpcPasskeyTag]);
  parent.addEntry(entry);
  return kprpcUuidHex(entry.uuid);
}

/// The checks a new passkey needs before it is stored, against the vault as it is now: the request's own shape, the
/// exclusion list (`PASSKEY_EXCLUDED`) and the credential id's uniqueness (`PASSKEY_INTERNAL`, as in C#). A removed
/// passkey does not count for the exclusion, but its credential id still counts for uniqueness, so an id that a removal
/// marker names is never issued again.
void _checkNewCredential(k.KdbxFile file, PasskeyCredentialDraft draft, {DateTime? now}) {
  if (draft.rpId.isEmpty) throw const PasskeyError(PasskeyErrorCodes.invalidArgument, 'The RP ID is required.');
  if (draft.credentialId.isEmpty) {
    throw const PasskeyError(PasskeyErrorCodes.invalidArgument, 'The credential id is required.');
  }
  if (!PasskeyCrypto.isP256PrivateKey(draft.privateKeyPem)) {
    throw const PasskeyError(PasskeyErrorCodes.keyFormat, 'The new key is not a P-256 private key.');
  }

  if (draft.excludeCredentialIds.isNotEmpty &&
      findPasskeys(
        file,
        draft.rpId,
        credentialIds: draft.excludeCredentialIds,
        now: now,
        includeSiteUnknown: true,
      ).isNotEmpty) {
    throw const PasskeyError(PasskeyErrorCodes.excluded, 'a passkey for this site is already stored');
  }
  if (_credentialIdInUse(file, draft.credentialId)) {
    throw const PasskeyError(PasskeyErrorCodes.internal, 'the credential id is already in use');
  }
}

/// What [addPasskeyToExistingEntry] changed: the entry's uuid, and its state before the change for a rollback.
class PasskeyExistingWrite {
  const PasskeyExistingWrite(this.uuid, this.before);

  /// The entry's uuid (32 upper-case hex).
  final String uuid;

  /// The entry as it was before the change. [PasskeyEntrySnapshot.restore] puts it back after a failed save.
  final PasskeyEntrySnapshot before;
}

/// Adds [draft] to the existing entry [entryUuid] in [file] (plan 14.6, spec section 3 of the V2 contract). The entry
/// must be in the vault and outside the recycle bin, or the refusal is `PASSKEY_NOT_FOUND`. It must have no passkey
/// that is not removed, or the refusal is `PASSKEY_INVALID_ARGUMENT`. A removed passkey is replaced: its KPEX and KPXC
/// strings are taken out (they stay in the history backup) and the removal marker stays. Its private key is then scrubbed
/// from every history item, the backup included (section 5.3b), and the site-unknown marker, which named the old passkey,
/// is taken out.
///
/// The `Passkey` tag is added, and "passkey" joins the authentication methods (the others, "password" included, are
/// kept). Title, user name, password, URLs and other strings are unchanged. Throws [PasskeyError] and changes nothing
/// when the request is refused. The caller saves the file, and rolls back with [PasskeyExistingWrite.before] when the
/// save fails.
PasskeyExistingWrite addPasskeyToExistingEntry(
  k.KdbxFile file,
  String entryUuid,
  PasskeyCredentialDraft draft, {
  DateTime? now,
}) {
  _checkNewCredential(file, draft, now: now);

  final entry = liveEntryWithUuidHex(file, entryUuid);
  if (entry == null) {
    throw const PasskeyError(PasskeyErrorCodes.notFound, 'the entry to add the passkey to was not found');
  }
  if (KpexFields.hasPasskey(entry) && !_removedOnly(entry)) {
    throw const PasskeyError(PasskeyErrorCodes.invalidArgument, 'the entry already has a passkey');
  }

  // Taken before the first change, so the history backup and the snapshot describe the same state.
  final before = PasskeyEntrySnapshot.of(file, entry);
  // Any passkey string left here is a removed one (the check above refused a live passkey).
  final replacingRemoved = KpexFields.hasPasskey(entry);

  for (final kv in entry.stringEntries.toList()) {
    if (isPasskeyOwnedStringName(kv.key.key)) entry.removeString(kv.key);
  }
  if (replacingRemoved) entry.removeString(k.KdbxKey(kPasskeySiteUnknownKey));
  KpexFields.writeCredential(
    entry,
    credentialId: draft.credentialId,
    rpId: draft.rpId,
    userName: draft.userName,
    userHandle: draft.userHandle,
    privateKeyPem: draft.privateKeyPem,
  );
  // The removed passkey's private key is in the history backup just taken, and in any older history item. Scrub it there
  // (section 5.3b). The new passkey is in the entry itself, so the scrub does not touch it.
  if (replacingRemoved) scrubPasskeyPrivateFromHistory(entry);

  final tags = entry.tags.get() ?? const <String>[];
  if (!tags.any((t) => t.toLowerCase() == kprpcPasskeyTag.toLowerCase())) {
    entry.tags.set([...tags, kprpcPasskeyTag]);
    file.clearTagsCache();
  }

  final settings = entry.browserSettings;
  // An entry with no stored methods (kdbx.dart reads a missing member as []) uses KeePassRPC's default, ["password"].
  // Starting from an empty list would make the entry exactly ["passkey"], which is passkey-only, so its password would
  // no longer be filled.
  final stored = settings.authenticationMethods ?? const <String>[];
  final methods = stored.isEmpty ? const <String>['password'] : stored;
  if (!methods.contains('passkey')) {
    entry.browserSettings = settings.copyWith(authenticationMethods: [...methods, 'passkey']);
  }
  return PasskeyExistingWrite(kprpcUuidHex(entry.uuid), before);
}

/// Removes the entry [entryUuid] that [createPasskeyEntry] added in this change, because the save that should have
/// stored it failed. The entry was never saved, so no `DeletedObject` tombstone may be left behind: a tombstone would
/// sync to other devices and delete an entry that was never there.
///
/// kdbx.dart's `KdbxDao.delete` records a tombstone unless `alreadyTracked` is true (kdbx.dart
/// `lib/src/kdbx_dao.dart:65-76`). The flag is the only way the current fork removes an entry without one, so it is
/// passed here, and the test `passkey_store_test` checks that no tombstone is recorded. Does nothing when the entry
/// is not in [file], so it is safe to call on both the current and the pending copy of the vault.
void removeUnsavedPasskeyEntry(k.KdbxFile file, String entryUuid) {
  final entry = _entryWithUuid(file.body.rootGroup, entryUuid);
  if (entry == null) return;
  file.delete(entry, alreadyTracked: true);
}

/// The entry [uuid] (32 hex characters, any case) when it is in [file] and outside the recycle bin, or null. A removed
/// passkey is not checked here; the callers check it.
k.KdbxEntry? liveEntryWithUuidHex(k.KdbxFile file, String uuid) {
  final entry = entryWithUuidHex(file, uuid);
  if (entry == null || _inRecycleBin(file, entry.parent)) return null;
  return entry;
}

/// The entry with [entryUuid] (32 hex characters, any case), in any group including the recycle bin, or null.
k.KdbxEntry? entryWithUuidHex(k.KdbxFile file, String entryUuid) {
  if (!_uuidText.hasMatch(entryUuid)) return null;
  return _entryWithUuid(file.body.rootGroup, entryUuid.toUpperCase());
}

/// The passkey entry [entryUuid] when a passkey may be used from it (plan 10.2 step 3): it is in [file], is not in the
/// recycle bin, is not expired, is not hidden from Kee, and its passkey is neither removed (5.3a) nor marked as unknown
/// to the site (F6). Returns null otherwise. It does not check the RP ID or the credential id; the caller does, and
/// refuses both with the same code.
k.KdbxEntry? usablePasskeyEntry(k.KdbxFile file, String entryUuid, {DateTime? now}) {
  final entry = entryWithUuidHex(file, entryUuid);
  if (entry == null) return null;
  final utcNow = (now ?? DateTime.now()).toUtc();
  if (_inRecycleBin(file, entry.parent) || _isExpired(entry, utcNow)) return null;
  if (_isHiddenFromKee(file, entry, KprpcDatabaseSettings.fromFile(file).defaultMethod)) return null;
  // A removed passkey is absent (section 5.3a). An entry with a passkey that cannot be read is left to the caller's
  // checks.
  if (_removedOnly(entry)) return null;
  if (isPasskeySiteUnknown(entry)) return null;
  return entry;
}

/// Whether the entry's passkey is one that was removed (section 5.3a).
bool _removedOnly(k.KdbxEntry entry) {
  final id = KpexFields.readCredentialId(entry);
  return id != null && id.isNotEmpty && isPasskeyRemoved(entry, id);
}

// ---- Helpers -----------------------------------------------------------------------------------------------------

bool _isRequested(Uint8List credentialId, List<Uint8List> requested) {
  if (requested.isEmpty) return true;
  for (final id in requested) {
    if (Base64Url.bytesEqual(credentialId, id)) return true;
  }
  return false;
}

/// Expiry as KeePass reads it: an entry that expires with no expiry time is expired (as the mapper's `_expiryOf`).
bool _isExpired(k.KdbxEntry entry, DateTime utcNow) {
  if (entry.times.expires.get() != true) return false;
  final at = entry.times.expiryTime.get() ?? DateTime.utc(1);
  return at.toUtc().isBefore(utcNow);
}

/// `IsHidden` of KeePassRPC: a Hide matcher, or a configuration that cannot be read, hides the entry from Kee.
bool _isHiddenFromKee(k.KdbxFile file, k.KdbxEntry entry, KprpcUrlMatchMethod defaultMethod) {
  var unreadable = false;
  final config = readKprpcEntryConfiguration(
    entry,
    defaultMethod: defaultMethod,
    uuid: () => '',
    onReadError: () => unreadable = true,
  );
  return unreadable || config.isHidden;
}

/// `PasskeyStore.IsInRecycleBin`: [group] or a group above it is the recycle bin.
bool _inRecycleBin(k.KdbxFile file, k.KdbxGroup? group) {
  final bin = file.recycleBin;
  if (bin == null) return false;
  for (k.KdbxGroup? current = group; current != null; current = current.parent) {
    if (current.uuid == bin.uuid) return true;
  }
  return false;
}

/// Whether any entry in the file, including the recycle bin and expired entries, stores [id] (C# `CredentialIdInUse`).
bool _credentialIdInUse(k.KdbxFile file, Uint8List id) {
  for (final entry in file.body.rootGroup.getAllEntries(enterRecycleBin: true).values) {
    if (Base64Url.bytesEqual(KpexFields.readCredentialId(entry), id)) return true;
  }
  return false;
}

/// The group a new passkey goes in: the requested group when it exists and is outside the recycle bin, otherwise the
/// Kee home group (or the root), as AddEntry chooses it. A broken home group is refused, as AddEntry refuses it.
k.KdbxGroup _parentGroupFor(k.KdbxFile file, String? requested) {
  if (requested != null && _uuidText.hasMatch(requested)) {
    final group = _groupWithUuid(file.body.rootGroup, requested.toUpperCase());
    if (group != null && !_inRecycleBin(file, group)) return group;
  }
  try {
    return KprpcVaultMapper.keeHomeGroupOf(file);
  } on KprpcMatchException catch (e) {
    throw PasskeyError(PasskeyErrorCodes.invalidArgument, e.message);
  }
}

k.KdbxGroup? _groupWithUuid(k.KdbxGroup group, String hex) {
  if (kprpcUuidHex(group.uuid) == hex) return group;
  for (final sub in group.groups.values) {
    final found = _groupWithUuid(sub, hex);
    if (found != null) return found;
  }
  return null;
}

k.KdbxEntry? _entryWithUuid(k.KdbxGroup root, String hex) {
  for (final entry in root.getAllEntries(enterRecycleBin: true).values) {
    if (kprpcUuidHex(entry.uuid) == hex) return entry;
  }
  return null;
}

/// The Kee entry configuration of a new passkey entry (spec 14.6): the AddEntry default configuration, with the
/// `passkey` authentication method and the never-autofill behaviour, so form filling never acts on it.
k.BrowserEntrySettings _newBrowserSettings(k.KdbxFile file) {
  final base = kprpcDefaultEntryConfiguration(defaultMethod: KprpcDatabaseSettings.fromFile(file).defaultMethod);
  return k.BrowserEntrySettings(
    version: 2,
    authenticationMethods: const ['passkey'],
    behaviour:
        kdbxBehaviourFromDto(dto_enums.EntryAutomationBehaviour.neverAutoFillNeverAutoSubmit) ??
        k.BrowserAutoFillBehaviour.NeverAutoFillNeverAutoSubmit,
    matcherConfigs: [
      for (final matcher in base.matcherConfigs ?? const <dto.EntryMatcherConfig>[])
        kdbxEntryMatcherConfigFromDto(matcher),
    ],
  );
}
