// The web record store: its own IndexedDB database, `keevault-<stage>-quickunlock`, so it needs no schema upgrade of the
// vault database. A missing record means "not enrolled"; the browser may evict it.

import 'dart:async';
import 'dart:js_interop';

import 'package:keevault/config/environment_config.dart';
import 'package:web/web.dart' as web;

import 'record_store.dart';

QuickUnlockRecordStore createQuickUnlockRecordStore() =>
    IndexedDbQuickUnlockRecordStore('keevault-${EnvironmentConfig.stage}-quickunlock');

class IndexedDbQuickUnlockRecordStore implements QuickUnlockRecordStore {
  IndexedDbQuickUnlockRecordStore(this.databaseName);

  final String databaseName;
  static const _storeName = 'records';
  static const _key = 'record';
  Future<web.IDBDatabase>? _db;

  Future<web.IDBDatabase> _open() => _db ??= _openNew();

  Future<web.IDBDatabase> _openNew() {
    final completer = Completer<web.IDBDatabase>();
    final request = web.window.indexedDB.open(databaseName, 1);
    request.onupgradeneeded = ((web.Event _) {
      final db = request.result as web.IDBDatabase;
      if (!db.objectStoreNames.contains(_storeName)) {
        db.createObjectStore(_storeName);
      }
    }).toJS;
    request.onsuccess = ((web.Event _) {
      final db = request.result as web.IDBDatabase;
      // Let another tab upgrade or delete the database instead of blocking it.
      db.onversionchange = ((web.Event _) {
        db.close();
        _db = null;
      }).toJS;
      completer.complete(db);
    }).toJS;
    request.onerror = ((web.Event _) {
      _db = null;
      completer.completeError(StateError('Failed to open IndexedDB: ${request.error?.message}'));
    }).toJS;
    request.onblocked = ((web.Event _) {
      _db = null;
      completer.completeError(StateError('IndexedDB is blocked by another tab'));
    }).toJS;
    return completer.future;
  }

  Future<T> _request<T extends JSAny?>(web.IDBRequest request) {
    final completer = Completer<T>();
    request.onsuccess = ((web.Event _) => completer.complete(request.result as T)).toJS;
    request.onerror = ((web.Event _) => completer.completeError(
      StateError('IndexedDB request failed: ${request.error?.message}'),
    )).toJS;
    return completer.future;
  }

  /// Completes when the transaction has been committed. A failed write fires both `error` and `abort`, so only the
  /// first may complete it.
  Future<void> _complete(web.IDBTransaction transaction) {
    final completer = Completer<void>();
    void fail(String what) {
      if (completer.isCompleted) return;
      completer.completeError(StateError('IndexedDB transaction $what: ${transaction.error?.message}'));
    }

    transaction.oncomplete = ((web.Event _) {
      if (!completer.isCompleted) completer.complete();
    }).toJS;
    transaction.onerror = ((web.Event _) => fail('failed')).toJS;
    transaction.onabort = ((web.Event _) => fail('aborted')).toJS;
    return completer.future;
  }

  @override
  Future<String?> load() async {
    final db = await _open();
    final store = db.transaction(_storeName.toJS, 'readonly').objectStore(_storeName);
    final result = await _request<JSAny?>(store.get(_key.toJS));
    return (result as JSString?)?.toDart;
  }

  @override
  Future<void> save(String record) async {
    final db = await _open();
    final tx = db.transaction(_storeName.toJS, 'readwrite', web.IDBTransactionOptions(durability: 'strict'));
    final done = _complete(tx);
    tx.objectStore(_storeName).put(record.toJS, _key.toJS);
    await done;
  }

  @override
  Future<void> delete() async {
    final db = await _open();
    final tx = db.transaction(_storeName.toJS, 'readwrite', web.IDBTransactionOptions(durability: 'strict'));
    final done = _complete(tx);
    tx.objectStore(_storeName).delete(_key.toJS);
    await done;
  }
}
