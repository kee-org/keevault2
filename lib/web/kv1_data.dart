import 'dart:convert';
import 'dart:typed_data';

import 'kv1_data_platform_stub.dart' if (dart.library.js_interop) 'kv1_data_platform_web.dart' as impl;

// What Kee Vault 1 (KV1) left in this browser, for the web cut-over to Kee Vault 2 (KV2) on the same origin. All of it is
// READ ONLY except through Kv1LegacyCleanup (lib/web/kv1_cleanup.dart), which is switched off. KV1's storage must stay
// intact so that a rollback to KV1 (web_hosting/rollback/sw.js) finds it exactly as it was.
//
// Formats, verified against the KV1 source (app/scripts/comp/settings-store.js, collections/file-info-collection.js,
// models/file-info-model.js, models/app-settings-model.js, storage/io-browser-cache.js, storage/storage-cache.js and
// models/app-model.js):
//
// * localStorage `appSettings`: JSON object of the settings model's attributes. Of interest: `rememberedAccountEmail`
//   (string, null or '') and keys of the form `userEmailHashedIdLookup.<emailHashed>` whose value is the user's ID.
// * localStorage `fileInfo<userId>`: JSON array of file info objects, one per file the user has opened. The key is KV1's
//   camelCase() of 'file-info' + userId, which also removes any '-' that is in the user ID and capitalises the character
//   after it (see [kv1SettingsStorageKey]). Each object has `id` (a UUID, also the key of the cached file), `name`,
//   `storage` ('vault' for the account vault), `path`, `modified` (true when there are local changes that have not been
//   uploaded), `editState`, `rev`, `syncDate` and `openDate` (ISO 8601 strings or null).
// * IndexedDB database `FilesCache`, object store `files`, out-of-line keys: key = file info `id`, value = the KDBX
//   file's bytes as an ArrayBuffer. The database is created by KV1 with no version argument (so version 1).

/// localStorage key of KV1's settings (the app settings model).
const kv1AppSettingsKey = 'appSettings';

/// Prefix of the localStorage keys of the per-user file info lists. The rest of the key comes from the user ID.
const kv1FileInfoKeyPrefix = 'fileInfo';

/// Name of KV1's IndexedDB database of cached (encrypted) KDBX files.
const kv1FilesCacheDatabaseName = 'FilesCache';

/// Name of the one object store in [kv1FilesCacheDatabaseName].
const kv1FilesCacheStoreName = 'files';

/// The `storage` value that KV1 gives to the file of a Kee Vault account.
const kv1VaultStorageName = 'vault';

/// Prefix of the keys of the `userEmailHashedIdLookup.<emailHashed>` entries in the settings.
const kv1UserIdLookupPrefix = 'userEmailHashedIdLookup.';

/// KV1's `StringUtil.camelCase`, which `SettingsStore` applies to every key it reads or writes: a '-' and the character
/// after it become that character in upper case. A '-' at the very end stays.
String kv1SettingsStorageKey(String name) =>
    name.replaceAllMapped(RegExp(r'-.'), (match) => match[0]![1].toUpperCase());

/// The localStorage key under which KV1 keeps the file list of the user with this ID.
String kv1FileInfoStorageKey(String userId) => kv1SettingsStorageKey('file-info$userId');

/// One file KV1 knew about. Only what recovery and migration need is kept.
class Kv1FileInfo {
  const Kv1FileInfo({
    required this.id,
    required this.storageKey,
    required this.storage,
    required this.modified,
    this.name,
    this.syncDate,
    this.openDate,
  });

  /// The file's ID, which is also the key of its bytes in the files cache.
  final String id;

  /// The localStorage key of the list this was in.
  final String storageKey;

  /// Where KV1 synchronises the file to. [kv1VaultStorageName] for a Kee Vault account.
  final String? storage;

  /// There are local changes that KV1 never uploaded.
  final bool modified;

  final String? name;
  final String? syncDate;
  final String? openDate;

  bool get isAccountVault => storage == kv1VaultStorageName;

  /// Changes whenever KV1 opens, syncs or otherwise records the file, so a record of what was done about a file stops
  /// applying if KV1 touches it again (for instance after a rollback to KV1 and a later cut-over again).
  String get fingerprint => '$id|${syncDate ?? ''}|${openDate ?? ''}';
}

/// Parses the JSON of a `fileInfo<userId>` entry. Anything that is not understood is skipped: this must never throw
/// because of what an old version left behind.
List<Kv1FileInfo> parseKv1FileInfos(String? json, {required String storageKey}) {
  if (json == null || json.isEmpty) return const [];
  Object? decoded;
  try {
    decoded = jsonDecode(json);
  } catch (_) {
    return const [];
  }
  if (decoded is! List) return const [];
  final result = <Kv1FileInfo>[];
  for (final item in decoded) {
    if (item is! Map) continue;
    final id = item['id'];
    if (id is! String || id.isEmpty) continue;
    String? str(String key) {
      final value = item[key];
      return value is String && value.isNotEmpty ? value : null;
    }

    result.add(
      Kv1FileInfo(
        id: id,
        storageKey: storageKey,
        storage: str('storage'),
        modified: item['modified'] == true,
        name: str('name'),
        syncDate: str('syncDate'),
        openDate: str('openDate'),
      ),
    );
  }
  return result;
}

/// The parts of KV1's settings that KV2 uses.
class Kv1AppSettings {
  const Kv1AppSettings({this.rememberedAccountEmail, this.userIdByEmailHash = const {}});

  /// The email address of the account KV1 would have signed in again. Personal data: never log it.
  final String? rememberedAccountEmail;

  /// User ID for each hashed email address, from `userEmailHashedIdLookup.<emailHashed>`.
  final Map<String, String> userIdByEmailHash;
}

/// Parses the JSON of `appSettings`. Returns null when it is missing or not a JSON object.
Kv1AppSettings? parseKv1AppSettings(String? json) {
  if (json == null || json.isEmpty) return null;
  Object? decoded;
  try {
    decoded = jsonDecode(json);
  } catch (_) {
    return null;
  }
  if (decoded is! Map) return null;
  final email = decoded['rememberedAccountEmail'];
  final lookup = <String, String>{};
  for (final entry in decoded.entries) {
    final key = entry.key;
    final value = entry.value;
    if (key is String && key.startsWith(kv1UserIdLookupPrefix) && value is String && value.isNotEmpty) {
      lookup[key.substring(kv1UserIdLookupPrefix.length)] = value;
    }
  }
  return Kv1AppSettings(
    rememberedAccountEmail: email is String && email.isNotEmpty ? email : null,
    userIdByEmailHash: lookup,
  );
}

/// The browser's localStorage as far as KV1's data is concerned. [remove] is only used by Kv1LegacyCleanup.
abstract class Kv1LocalStorage {
  List<String> keys();
  String? read(String key);
  void remove(String key);
}

/// KV1's IndexedDB `FilesCache`. Never creates the database, and closes it again straight after each use so that a
/// version change in another tab (or KV1 itself after a rollback) is never blocked.
abstract class Kv1FilesCache {
  /// Whether the database exists.
  Future<bool> exists();

  /// The bytes cached for [fileId], or null when there are none (or the database does not exist).
  Future<Uint8List?> read(String fileId);

  /// Deletes the whole database. Only used by Kv1LegacyCleanup.
  Future<void> deleteDatabase();
}

/// Read access to what KV1 left behind. [Kv1Data.browser] is the real thing on the web; elsewhere it finds nothing.
class Kv1Data {
  const Kv1Data({required this.localStorage, required this.filesCache});

  /// Reads the browser's storage. Where there is no browser (not web) this never finds anything.
  factory Kv1Data.browser() => impl.createKv1Data();

  final Kv1LocalStorage localStorage;
  final Kv1FilesCache filesCache;

  /// KV1's settings, or null when there are none.
  Kv1AppSettings? appSettings() => parseKv1AppSettings(_safeRead(kv1AppSettingsKey));

  /// The email address of the account that KV1 was signed in to. Personal data: never log it.
  String? rememberedAccountEmail() => appSettings()?.rememberedAccountEmail;

  /// Every `fileInfo*` list's files, whichever user they belong to.
  List<Kv1FileInfo> allFileInfos() {
    final result = <Kv1FileInfo>[];
    for (final key in _safeKeys()) {
      if (!key.startsWith(kv1FileInfoKeyPrefix)) continue;
      result.addAll(parseKv1FileInfos(_safeRead(key), storageKey: key));
    }
    return result;
  }

  /// The files KV1 knew about for a user, whose ID may be any of [userIds] (see [userIdCandidates]).
  List<Kv1FileInfo> fileInfosForUser(Iterable<String> userIds) {
    final result = <Kv1FileInfo>[];
    final seenKeys = <String>{};
    for (final userId in userIds) {
      if (userId.isEmpty) continue;
      final key = kv1FileInfoStorageKey(userId);
      if (!seenKeys.add(key)) continue;
      result.addAll(parseKv1FileInfos(_safeRead(key), storageKey: key));
    }
    return result;
  }

  /// The IDs under which KV1 may have stored this user's files: the user ID that Kee Vault 2 knows, the hashed email
  /// address (which KV1 used as the ID until the service started issuing separate ones) and whatever KV1's own lookup
  /// from hashed email address to ID says.
  List<String> userIdCandidates({String? userId, String? emailHashed}) {
    final ids = <String>[];
    void add(String? id) {
      if (id != null && id.isNotEmpty && !ids.contains(id)) ids.add(id);
    }

    add(userId);
    if (emailHashed != null) add(appSettings()?.userIdByEmailHash[emailHashed]);
    add(emailHashed);
    return ids;
  }

  /// The cached bytes of a file, or null when KV1 had none.
  Future<Uint8List?> readFileBytes(String fileId) => filesCache.read(fileId);

  /// Whether KV1's settings or a list of its files are in localStorage. Synchronous, and the same test as
  /// web/landing_mode.js applies before the first paint (`appSettings` present, or any key starting `fileInfo`), so
  /// that the page and the app agree on who is a returning KV1 user.
  bool hasLocalTraces() =>
      _safeRead(kv1AppSettingsKey) != null || _safeKeys().any((k) => k.startsWith(kv1FileInfoKeyPrefix));

  /// Whether there is anything at all from KV1 in this browser.
  Future<bool> hasAnyData() async {
    if (_safeRead(kv1AppSettingsKey) != null) return true;
    if (_safeKeys().any((key) => key.startsWith(kv1FileInfoKeyPrefix))) return true;
    try {
      return await filesCache.exists();
    } catch (_) {
      return false;
    }
  }

  List<String> _safeKeys() {
    try {
      return localStorage.keys();
    } catch (_) {
      return const [];
    }
  }

  String? _safeRead(String key) {
    try {
      return localStorage.read(key);
    } catch (_) {
      return null;
    }
  }
}

/// Where Kee Vault 2 keeps its own record of what it has done with KV1's data (one JSON string). This is KV2's own
/// storage, never KV1's.
abstract class Kv1RecoveryRecordStore {
  /// The browser's localStorage under KV2's own key. Where there is no browser, the record is only kept in memory.
  factory Kv1RecoveryRecordStore.browser() => impl.createKv1RecoveryRecordStore();

  String? read();
  void write(String json);
}

/// Keeps the record in memory only: for tests, and platforms with no KV1 data.
class Kv1MemoryRecordStore implements Kv1RecoveryRecordStore {
  Kv1MemoryRecordStore([this.value]);

  String? value;

  @override
  String? read() => value;

  @override
  void write(String json) => value = json;
}
