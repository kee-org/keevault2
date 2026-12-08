// Where WrappedBlobBackend keeps its record (a JSON string holding only ciphertext and non-secret metadata).
// - Web: its own IndexedDB database, `keevault-<stage>-quickunlock` (record_store_web.dart). Separate from the vault
//   database `keevault-<stage>` so it needs no schema upgrade there. Browsers may evict it: a missing record just
//   means "not enrolled".
// - Desktop: a file `quick_unlock_v1.json` in the app support directory, written atomically (record_store_io.dart).
// - Tests: MemoryQuickUnlockRecordStore.

import 'dart:async';

abstract class QuickUnlockRecordStore {
  /// The record, or null if there is none.
  Future<String?> load();

  /// Replaces the record (atomically where the platform allows).
  Future<void> save(String record);

  /// Removes the record. No error if there is none.
  Future<void> delete();
}

class MemoryQuickUnlockRecordStore implements QuickUnlockRecordStore {
  MemoryQuickUnlockRecordStore([this.record]);
  String? record;

  @override
  Future<String?> load() async => record;

  @override
  Future<void> save(String record) async => this.record = record;

  @override
  Future<void> delete() async => record = null;
}
