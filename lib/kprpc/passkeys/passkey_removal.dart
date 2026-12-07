/// Removing a passkey: the removal marker (section 5.3a of the V2 server contract), the history scrub (5.3b) and the
/// one routine that both `RemovePasskey` and the app's own "Remove passkey" action run, so the two cannot drift apart.
///
/// The marker is entry custom data `KEE_PASSKEY_REMOVED`: a space-separated list of base64url(SHA-256(credential id)),
/// no duplicates, newest last, at most [kPasskeyRemovedMarkerMax] (the oldest is dropped). A KPEX passkey is removed
/// when its hash is in the marker of the entry or of any of its history items, so a KDBX merge that makes another copy
/// current cannot bring it back from the history. A removed passkey is treated as absent everywhere.
///
/// Nothing here saves, prompts or unlocks. Web-safe: no dart:io. Credential ids, hashes and key material are never
/// logged, and no function here returns a private key.
library;

import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:kdbx/kdbx.dart' as k;
import 'package:keevault/kprpc/dto/passkey_dtos.dart';
import 'package:keevault/kprpc/passkeys/base64url.dart';
import 'package:keevault/kprpc/passkeys/kpex_fields.dart';

/// The custom data key of the removal marker (section 5.3a).
const String kPasskeyRemovedMarkerKey = 'KEE_PASSKEY_REMOVED';

/// The most hashes the marker keeps. Adding one more drops the oldest.
const int kPasskeyRemovedMarkerMax = 32;

/// The entry string of the site-unknown marker (section 4 of the V2 contract, F6): an ISO 8601 UTC time, kept as a plain
/// string so that a KeePass user can see and delete it. It names no credential: it marks the entry's passkey.
const String kPasskeySiteUnknownKey = 'KEE_PASSKEY_SITE_UNKNOWN';

/// Whether [entry] carries the site-unknown marker. A marked passkey is left out of FindPasskeys and GetPasskeyAssertion,
/// still counts for the exclusion list, and is reported with `siteUnknown` in the summary.
bool isPasskeySiteUnknown(k.KdbxEntry entry) => entry.getString(k.KdbxKey(kPasskeySiteUnknownKey)) != null;

/// The tag KPEX passkeys carry (`Passkey`, spec 14.6). Removed with the passkey.
const String _passkeyTag = 'Passkey';

/// The authentication method a passkey entry has (spec 14.6).
const String _passkeyMethod = 'passkey';

/// The password method an entry falls back to when no other method is left.
const String _passwordMethod = 'password';

/// base64url(SHA-256([credentialId])), the form the marker stores.
String passkeyRemovalHash(Uint8List credentialId) {
  return Base64Url.encode(Uint8List.fromList(sha256.convert(credentialId).bytes));
}

/// The hashes in the marker of [object] (an entry or a history item), in stored order. Empty when there is none.
List<String> _markerHashes(k.KdbxObject object) {
  final raw = object.getCustomData(kPasskeyRemovedMarkerKey);
  if (raw == null) return const [];
  return raw.split(' ').where((h) => h.isNotEmpty).toList();
}

/// Whether the removal marker of [entry] or of one of its history items holds [hash].
bool _markedInEntryOrHistory(k.KdbxEntry entry, String hash) {
  if (_markerHashes(entry).contains(hash)) return true;
  return entry.history.any((item) => _markerHashes(item).contains(hash));
}

/// Whether the passkey with [credentialId] has been removed from [entry]: its hash is in the marker of the entry or of
/// any history item.
bool isPasskeyRemoved(k.KdbxEntry entry, Uint8List credentialId) {
  return _markedInEntryOrHistory(entry, passkeyRemovalHash(credentialId));
}

/// The credential id of the entry's passkey when that passkey is present (not removed), or null. Null also when the
/// entry has no KPEX passkey or its credential id cannot be read. Use this wherever a removed passkey must count as
/// absent.
Uint8List? livePasskeyCredentialId(k.KdbxEntry entry) {
  if (!KpexFields.hasPasskey(entry)) return null;
  final id = KpexFields.readCredentialId(entry);
  if (id == null || id.isEmpty) return null;
  return isPasskeyRemoved(entry, id) ? null : id;
}

/// Adds [credentialId] to the removal marker of [entry]: the hash is moved to the end of the list (newest last), no
/// hash appears twice, and the list keeps at most [kPasskeyRemovedMarkerMax] hashes.
void markPasskeyRemoved(k.KdbxEntry entry, Uint8List credentialId) {
  final hash = passkeyRemovalHash(credentialId);
  final seen = <String>{};
  final kept = [
    for (final h in _markerHashes(entry))
      if (h != hash && seen.add(h)) h,
  ];
  kept.add(hash);
  while (kept.length > kPasskeyRemovedMarkerMax) {
    kept.removeAt(0);
  }
  entry.setCustomData(kPasskeyRemovedMarkerKey, kept.join(' '));
}

/// Whether [name] is a passkey string that removal deletes: `KPEX_PASSKEY*` or `KPXC_PASSKEY*`, any case.
bool isPasskeyOwnedStringName(String name) {
  final upper = name.toUpperCase();
  return upper.startsWith(KpexFields.prefix) || upper.startsWith('KPXC_PASSKEY');
}

/// Whether [name] starts with `KPEX_PASSKEY_PRIVATE`, any case. Every such string is a secret (V2-C6).
bool isPasskeyPrivateStringName(String name) => name.toUpperCase().startsWith(KpexFields.privatePrefix);

/// Removes every `KPEX_PASSKEY_PRIVATE*` string from every history item of [entry] (section 5.3b). Other history
/// strings, and the current entry, are left as they are.
void scrubPasskeyPrivateFromHistory(k.KdbxEntry entry) {
  for (final item in entry.history) {
    final names = [
      for (final kv in item.stringEntries)
        if (isPasskeyPrivateStringName(kv.key.key)) kv.key,
    ];
    if (names.isEmpty) continue;
    for (final key in names) {
      item.removeString(key);
    }
    // Changing a history item records a history item of its own (kdbx's first-modify backup). That copy is not part of
    // the history, so it is dropped again.
    item.history.clear();
  }
}

/// What "Remove passkey" does to [entry] (mode `passkey` of `RemovePasskey`, and the app's own action): marks the
/// passkey removed, deletes every KPEX/KPXC passkey string, removes the `Passkey` tag and the "passkey" authentication
/// method (["password"] when nothing else is left), and scrubs the private key from the history.
///
/// The caller must have checked that the entry has a passkey. The first change makes kdbx's history backup, so the
/// backup is taken before anything here changes the entry. Title, user name, password, URLs and other strings are not
/// touched.
void removePasskeyFromEntry(k.KdbxEntry entry) {
  final id = KpexFields.readCredentialId(entry);
  if (id != null && id.isNotEmpty) markPasskeyRemoved(entry, id);

  // The site-unknown marker named this passkey, so it goes with it (section 4): a stale marker would hide the next passkey.
  entry.removeString(k.KdbxKey(kPasskeySiteUnknownKey));

  final passkeyStrings = [
    for (final kv in entry.stringEntries)
      if (isPasskeyOwnedStringName(kv.key.key)) kv.key,
  ];
  for (final key in passkeyStrings) {
    entry.removeString(key);
  }

  final tags = entry.tags.get() ?? const <String>[];
  if (tags.any((t) => t.toLowerCase() == _passkeyTag.toLowerCase())) {
    entry.tags.set([
      for (final t in tags)
        if (t.toLowerCase() != _passkeyTag.toLowerCase()) t,
    ]);
  }

  final settings = entry.browserSettings;
  final methods = settings.authenticationMethods ?? const <String>[];
  if (methods.contains(_passkeyMethod)) {
    var remaining = [
      for (final m in methods)
        if (m != _passkeyMethod) m,
    ];
    if (remaining.isEmpty) remaining = [_passwordMethod];
    entry.browserSettings = settings.copyWith(authenticationMethods: remaining);
  }

  scrubPasskeyPrivateFromHistory(entry);
}

/// The state of an entry before a passkey change, kept so that a failed save can put it back exactly (plan 14.7).
///
/// It holds values only (strings, custom data, tags, times, the browser settings, the history contents and the parent
/// group's uuid), so [restore] can apply it to the current copy of the vault and to the pending copy, which is a
/// different object. Restoring an entry that already has the snapshot's state changes nothing.
class PasskeyEntrySnapshot {
  PasskeyEntrySnapshot._({
    required this.uuid,
    required this.parentUuid,
    required this.strings,
    required this.customData,
    required this.tags,
    required this.browserSettings,
    required this.times,
    required this.historyStrings,
    required this.recycleBinUuid,
  });

  /// Captures [entry] as it is now. [recycleBinUuid] is the vault's recycle bin uuid before the change, or null.
  factory PasskeyEntrySnapshot.of(k.KdbxFile file, k.KdbxEntry entry) {
    final bin = file.body.meta.recycleBinUUID.get();
    return PasskeyEntrySnapshot._(
      uuid: entry.uuid.uuid,
      parentUuid: entry.parent.uuid.uuid,
      strings: {
        for (final kv in entry.stringEntries)
          if (kv.value != null) kv.key: kv.value!,
      },
      customData: {for (final key in _changedCustomDataKeys) key: entry.getCustomData(key)},
      tags: List.of(entry.tags.get() ?? const <String>[]),
      browserSettings: entry.browserSettings,
      times: EntryTimesSnapshot.of(entry),
      historyStrings: [
        for (final item in entry.history)
          {
            for (final kv in item.stringEntries)
              if (kv.value != null) kv.key: kv.value!,
          },
      ],
      recycleBinUuid: bin == null || bin.isNil ? null : bin.uuid,
    );
  }

  /// The entry's uuid (`KdbxUuid.uuid`, the form kdbx compares with).
  final String uuid;

  /// The uuid of the group the entry was in.
  final String parentUuid;

  final Map<k.KdbxKey, k.StringValue> strings;

  /// The custom data keys a passkey change writes, with their values before the change (null when absent).
  final Map<String, String?> customData;
  final List<String> tags;
  final k.BrowserEntrySettings browserSettings;
  final EntryTimesSnapshot times;

  /// The strings of each history item, by position, as they were before the change. Only the scrub changes them.
  final List<Map<k.KdbxKey, k.StringValue>> historyStrings;

  /// The recycle bin's uuid before the change, or null when there was none.
  final String? recycleBinUuid;

  /// The number of history items before the change. A change may add items; a rollback removes them.
  int get historyCount => historyStrings.length;

  /// Puts [file]'s copy of the entry back to this state. Does nothing when the entry is not in [file].
  void restore(k.KdbxFile file) {
    final entry = _findEntry(file, uuid);
    if (entry == null) return;

    // The browser settings are written with their own setter, which also refreshes the cached copy. The raw strings are
    // then restored exactly, so the stored form is the one the entry had.
    entry.browserSettings = browserSettings;
    _setExact(entry, strings);
    customData.forEach(entry.setCustomData);
    entry.tags.set(tags);

    final group = _findGroup(file, parentUuid);
    if (group != null && entry.parent.uuid.uuid != group.uuid.uuid) {
      file.move(entry, group);
    }
    times.apply(entry);

    final history = entry.history;
    if (history.length > historyCount) history.removeRange(historyCount, history.length);
    for (var i = 0; i < history.length && i < historyCount; i++) {
      _setExact(history[i], historyStrings[i]);
      history[i].history.clear();
    }

    _restoreRecycleBin(file);
  }

  /// Removes the recycle bin that a change created (the entry was moved into a bin that did not exist before). The bin
  /// is removed only when it is empty and was not there before. No `DeletedObject` tombstone is written.
  void _restoreRecycleBin(k.KdbxFile file) {
    if (recycleBinUuid != null) return;
    final bin = file.recycleBin;
    if (bin == null || bin.entries.isNotEmpty || bin.groups.isNotEmpty) return;
    file.delete(bin, alreadyTracked: true);
    file.body.meta.recycleBinUUID.remove();
    file.invalidateCachedValues();
  }
}

/// The three times a passkey change touches (the modification, access and location times).
class EntryTimesSnapshot {
  EntryTimesSnapshot(this.modified, this.accessed, this.location);

  factory EntryTimesSnapshot.of(k.KdbxEntry entry) => EntryTimesSnapshot(
    entry.times.lastModificationTime.get(),
    entry.times.lastAccessTime.get(),
    entry.times.locationChanged.get(),
  );

  final DateTime? modified;
  final DateTime? accessed;
  final DateTime? location;

  void apply(k.KdbxEntry entry) {
    entry.modify(() {
      if (modified != null) entry.times.lastModificationTime.set(modified!);
      if (accessed != null) entry.times.lastAccessTime.set(accessed!);
      if (location != null) entry.times.locationChanged.set(location!);
    }, preserveModificationTime: true);
  }
}

/// The custom data keys a passkey change can write: the removal marker and the browser settings (`KPRPC JSON`).
const List<String> _changedCustomDataKeys = [kPasskeyRemovedMarkerKey, 'KPRPC JSON'];

/// Makes [entry]'s strings exactly [want]. A history item that is changed records a backup of itself, which the caller
/// drops.
void _setExact(k.KdbxEntry entry, Map<k.KdbxKey, k.StringValue> want) {
  final current = [for (final kv in entry.stringEntries) kv.key];
  for (final key in current) {
    if (!want.containsKey(key)) entry.removeString(key);
  }
  want.forEach(entry.setString);
}

k.KdbxEntry? _findEntry(k.KdbxFile file, String uuid) {
  for (final entry in file.body.rootGroup.getAllEntries(enterRecycleBin: true).values) {
    if (entry.uuid.uuid == uuid) return entry;
  }
  return null;
}

k.KdbxGroup? _findGroup(k.KdbxFile file, String uuid) {
  for (final group in file.body.rootGroup.getAllGroups().values) {
    if (group.uuid.uuid == uuid) return group;
  }
  return null;
}

/// The passkey summary of an Entry2 (`passkey`, section 2a of the V2 contract), or null. It is present only for an
/// entry with a KPEX passkey that has a relying party and a credential id and is not removed. It holds the RP ID, the
/// user name (the reader FindPasskeys uses), the canonical credential id and `siteUnknown` (the site-unknown marker).
/// It never holds anything from a `KPEX_PASSKEY_PRIVATE*` string.
EntryPasskeySummary? passkeySummaryOf(k.KdbxEntry entry) {
  final id = livePasskeyCredentialId(entry);
  if (id == null) return null;
  final rpId = KpexFields.readRelyingParty(entry);
  if (rpId == null || rpId.isEmpty) return null;
  return EntryPasskeySummary(
    rpId: rpId,
    userName: KpexFields.readUserName(entry),
    credentialId: Base64Url.encode(id),
    siteUnknown: isPasskeySiteUnknown(entry),
  );
}
