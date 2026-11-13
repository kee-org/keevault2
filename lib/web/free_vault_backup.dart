/// When to remind a web user with a free (no account) vault to export a backup (spec 8.4).
///
/// The vault of a free user lives only in the browser's storage, which the browser may delete. A reminder is due when the
/// vault has changed since the last export and that export is old enough. Where the browser refused to protect the storage
/// from automatic deletion the interval is shorter.
class FreeVaultBackupPolicy {
  const FreeVaultBackupPolicy._();

  static const Duration normalInterval = Duration(days: 7);
  static const Duration unprotectedInterval = Duration(days: 3);
  static const Duration snooze = Duration(days: 1);

  /// [lastExportedAt] is when the vault was last exported, if ever. [firstUnexportedChangeAt] is when it first changed
  /// after that, and stands in for the export date when there has been no export so that a vault created a moment ago does
  /// not nag at once. [remindAfter] is the end of a "remind me tomorrow" snooze.
  /// [persistenceDenied] is true only when the browser explicitly refused to protect the storage.
  static bool isDue({
    required DateTime now,
    required bool modifiedSinceExport,
    required bool persistenceDenied,
    DateTime? lastExportedAt,
    DateTime? firstUnexportedChangeAt,
    DateTime? remindAfter,
  }) {
    if (!modifiedSinceExport) return false;
    if (remindAfter != null && now.isBefore(remindAfter)) return false;
    final reference = lastExportedAt ?? firstUnexportedChangeAt;
    // Without any date to measure from, start counting now rather than nagging on the first launch
    if (reference == null) return false;
    return now.difference(reference) >= (persistenceDenied ? unprotectedInterval : normalInterval);
  }
}
