import 'package:kdbx/kdbx.dart';

/// One automatic repair of a single entry, run on every vault the app reads (see [VaultRepairs]).
///
/// Contract:
/// * [needsRepair] runs for every entry of every vault read, so it must be cheap on the common path: no JSON parsing,
///   no decryption of protected values and no allocation beyond trivial strings. It may do expensive confirmation, such
///   as parsing, but only for the few entries that look broken.
/// * [repair] runs only when [needsRepair] returned true and must be idempotent and deterministic: the same input must
///   give the same output on every device, so two devices repairing the same entry write identical data.
/// * Repairs go through the kdbx repair methods (`KdbxEntry.repairBrowserSettings`), never the ordinary setters, so no
///   history entry is added and a clean file stays clean.
abstract class EntryRepair {
  /// Stable identifier used in logs and analytics. Never change it once shipped.
  String get id;

  bool needsRepair(KdbxEntry entry);

  void repair(KdbxEntry entry);
}
