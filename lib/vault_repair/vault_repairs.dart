import 'package:kdbx/kdbx.dart';
import 'package:keevault/extension_methods.dart';
import 'package:keevault/logging/logger.dart';
import 'package:keevault/vault_work/event_loop_yield.dart';
import 'package:keevault/vault_work/vault_work.dart';
import 'package:matomo_tracker/matomo_tracker.dart';

import 'entry_repair.dart';
import 'kprpc_empty_fields_repair.dart';

/// Counts from one [VaultRepairs.run]. Ids and numbers only: never an entry's uuid, title, URL, username or JSON.
class VaultRepairReport {
  final Map<String, int> repaired = {};
  final Map<String, int> failed = {};

  bool get isEmpty => repaired.isEmpty && failed.isEmpty;

  /// Adds [other]'s counts to this report.
  void addFrom(VaultRepairReport other) {
    other.repaired.forEach((id, count) => repaired[id] = (repaired[id] ?? 0) + count);
    other.failed.forEach((id, count) => failed[id] = (failed[id] ?? 0) + count);
  }
}

/// Automatic repairs of vault data, run on every vault the app reads, in memory, before anything uses it. A repaired
/// entry is saved the next time the vault is saved; a repair alone never makes the vault dirty.
class VaultRepairs {
  /// The repairs in effect. Mutable so tests can substitute their own.
  static List<EntryRepair> entryRepairs = [KprpcEmptyFieldsRepair()];

  /// Sends one analytics event: the action (a repair id) and the name (`repaired` or `failed`, with the size band of the
  /// count, see [sizeBand]). The exact count is never sent. Tests replace it.
  static void Function(String action, String name) track = _sendToMatomo;

  /// Entries between checks of the slice time (see [VaultWork.slice]).
  static const entriesPerSliceCheck = 64;

  /// The report of the latest runs on each file, until the file is persisted (see [trackPersisted]).
  static final Expando<VaultRepairReport> _reports = Expando('vaultRepairReport');

  /// Walks every current entry of [file] once (the recycle bin included; history entries are not current entries and
  /// are not visited) and runs each repair on it. An exception in one repair on one entry is logged with the repair id
  /// only and does not stop the others.
  ///
  /// Works in slices like the other vault work: when [VaultWork.slicing] is on, the event loop runs after each slice
  /// of [VaultWork.slice], so opening a large vault does not freeze the UI.
  ///
  /// Nothing is sent to analytics here: every read repairs again, so the counts are sent by [trackPersisted], once the
  /// repairs are stored.
  static Future<VaultRepairReport> run(KdbxFile file) async {
    final report = VaultRepairReport();
    final repairs = entryRepairs;
    if (repairs.isEmpty) return report;

    final sliceClock = Stopwatch()..start();
    var visited = 0;
    for (final entry in file.body.rootGroup.getAllEntries().values) {
      if (++visited % entriesPerSliceCheck == 0 && VaultWork.slicing && sliceClock.elapsed >= VaultWork.slice) {
        await yieldToEventLoop();
        sliceClock
          ..reset()
          ..start();
      }
      for (final repair in repairs) {
        try {
          if (!repair.needsRepair(entry)) continue;
          repair.repair(entry);
          _count(report.repaired, repair.id);
        } catch (_) {
          // The exception is not logged: it could carry part of the entry.
          l.e('Vault repair ${repair.id} failed for an entry and was skipped');
          _count(report.failed, repair.id);
        }
      }
    }

    if (!report.isEmpty) {
      _log(report);
    }
    final attached = _reports[file];
    if (attached == null) {
      _reports[file] = report;
    } else {
      attached.addFrom(report);
    }
    return report;
  }

  /// Call after [file] has been written to storage (or to a copy the app keeps): the repairs it holds are now stored,
  /// so they are sent to analytics, once. Later reads of the stored bytes find nothing to repair, so nothing is counted
  /// twice on this device. A file whose report is never passed here (a copy only merged from, or one replaced by a
  /// merged copy) sends nothing, which is intended.
  static void trackPersisted(KdbxFile file) {
    final report = _reports[file];
    if (report == null) return;
    _reports[file] = null;

    report.repaired.forEach((id, count) => _send(id, 'repaired', count));
    report.failed.forEach((id, count) => _send(id, 'failed', count));
  }

  /// The size band of a count of repairs, for analytics: exact counts stay on the device. [count] must be at least 1.
  static String sizeBand(int count) {
    if (count < 1) throw ArgumentError.value(count, 'count', 'must be at least 1');
    if (count == 1) return '1';
    if (count <= 10) return '2-10';
    if (count <= 50) return '11-50';
    if (count <= 100) return '51-100';
    if (count <= 500) return '101-500';
    return '501+';
  }

  static void _count(Map<String, int> counts, String id) => counts[id] = (counts[id] ?? 0) + 1;

  static void _log(VaultRepairReport report) {
    String describe(Map<String, int> counts) => counts.entries.map((e) => '${e.key}=${e.value}').join(' ');
    l.w(
      'Vault repairs: ${describe(report.repaired)}'
      '${report.failed.isEmpty ? '' : ' failed: ${describe(report.failed)}'}',
    );
  }

  static void _send(String id, String kind, int count) {
    if (count < 1) return;
    try {
      track(id, '$kind:${sizeBand(count)}');
    } catch (_) {
      l.w('Failed to track vault repair');
    }
  }

  static void _sendToMatomo(String action, String name) {
    MatomoTracker.instance.trackEvent(
      eventInfo: EventInfo(category: 'vaultRepair', action: action, name: name),
    );
  }
}

extension KdbxFileRepairOnRead on KdbxFile {
  /// Call once for every vault read from bytes: upgrades the file format if needed, then repairs the entries in memory.
  /// Returns whether the format was upgraded, which is the only reason to save the bytes again straight away.
  Future<bool> prepareAfterRead() async {
    final upgraded = ensureLatestVersion();
    await VaultRepairs.run(this);
    return upgraded;
  }
}
