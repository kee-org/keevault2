import '../logging/logger.dart';
import 'kv1_data.dart';
import 'kv1_recovery.dart';

/// Whether Kee Vault 2 deletes what Kee Vault 1 left in the browser once it has been dealt with: the `FilesCache`
/// IndexedDB database and the `appSettings` and `fileInfo*` localStorage entries.
///
/// DISABLED ON PURPOSE. It will be turned on by hand, in a later release, some months after the cut-over, once the old
/// data is certainly no longer needed as a backup or for a rollback to Kee Vault 1 (web_hosting/rollback/sw.js: KV1
/// needs exactly this data to work, so deleting it ends the possibility of a rollback for the users it was deleted for).
/// Nothing is deleted anywhere while this is false. Do not change it without that decision, and see
/// test/kv1_cleanup_test.dart, which checks that it is false.
const bool kv1LegacyCleanupEnabled = false;

/// What [Kv1LegacyCleanup.run] did.
enum Kv1CleanupResult {
  /// Cleanup is switched off. Nothing was read or deleted.
  disabled,

  /// Some KV1 file still has changes that nobody has recovered or decided to leave, so nothing was deleted.
  blockedByUnrecoveredChanges,

  /// Nothing from KV1 was found.
  nothingToDelete,

  /// The KV1 data was deleted.
  deleted,

  /// Deleting failed part way (a browser error, or another tab holding the database open). Whatever remains is harmless.
  failed,
}

/// Deletes KV1's leftovers, but only when [enabled] and only when no KV1 file with unsynced changes is waiting for
/// recovery (see [kv1FilesNeedingRecovery]), whichever user it belongs to.
class Kv1LegacyCleanup {
  Kv1LegacyCleanup({required this.data, required this.records, this.enabled = kv1LegacyCleanupEnabled, this.onDeleted});

  final Kv1Data data;
  final Kv1RecoveryRecords records;

  /// Defaults to [kv1LegacyCleanupEnabled]. Tests pass their own.
  final bool enabled;

  /// Called after a successful deletion (the app could use it to refresh anything that read the settings).
  final void Function()? onDeleted;

  Future<Kv1CleanupResult> run() async {
    // Before any read, so that disabled really does nothing
    if (!enabled) return Kv1CleanupResult.disabled;

    final recorded = records.load();
    final waiting = kv1FilesNeedingRecovery(data.allFileInfos(), recorded);
    if (waiting.isNotEmpty) {
      l.i('Not removing Kee Vault 1 data: ${waiting.length} file(s) with unsynced changes still need recovery');
      return Kv1CleanupResult.blockedByUnrecoveredChanges;
    }

    try {
      final keys = data.localStorage.keys().where(
        (key) => key == kv1AppSettingsKey || key.startsWith(kv1FileInfoKeyPrefix),
      );
      var removed = 0;
      for (final key in keys.toList()) {
        data.localStorage.remove(key);
        removed++;
      }
      final hadCache = await data.filesCache.exists();
      if (hadCache) await data.filesCache.deleteDatabase();
      if (removed == 0 && !hadCache) return Kv1CleanupResult.nothingToDelete;
      l.i('Removed Kee Vault 1 data: $removed local setting(s)${hadCache ? ' and the files cache' : ''}');
      onDeleted?.call();
      return Kv1CleanupResult.deleted;
    } catch (e) {
      l.w('Removing Kee Vault 1 data failed: $e');
      return Kv1CleanupResult.failed;
    }
  }
}
