import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../config/environment_config.dart';
import 'vault_storage.dart';

VaultStorage createVaultStorage() => IndexedDbVaultStorage('keevault-${EnvironmentConfig.stage}');

/// The value stored for each key
extension type _Record._(JSObject _) implements JSObject {
  external factory _Record({String key, JSUint8Array bytes, double lastModified});
  external String get key;
  external JSUint8Array get bytes;
  external double get lastModified;
}

/// Stores each file as a record in an IndexedDB object store. Browsers partition IndexedDB by origin so each stage's
/// web app (hosted on its own origin) has its own data without needing a stage-specific key.
class IndexedDbVaultStorage implements VaultStorage {
  IndexedDbVaultStorage(this.databaseName);

  final String databaseName;
  static const _storeName = 'files';
  Future<web.IDBDatabase>? _db;

  Future<web.IDBDatabase> _open() => _db ??= _openNew();

  Future<web.IDBDatabase> _openNew() {
    final completer = Completer<web.IDBDatabase>();
    final request = web.window.indexedDB.open(databaseName, 1);
    request.onupgradeneeded = ((web.Event _) {
      final db = request.result as web.IDBDatabase;
      if (!db.objectStoreNames.contains(_storeName)) {
        db.createObjectStore(_storeName, web.IDBObjectStoreParameters(keyPath: 'key'.toJS));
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

  /// Completes when the transaction has been committed, not merely when the request has succeeded.
  ///
  /// A failed write fires both `error` (the request's, bubbling up) and then `abort`, so only the first may complete it:
  /// completing it twice would throw inside the browser's event handler.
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

  Future<_Record?> _get(String key) async {
    checkVaultStorageKey(key);
    final db = await _open();
    final store = db.transaction(_storeName.toJS, 'readonly').objectStore(_storeName);
    final result = await _request<JSAny?>(store.get(key.toJS));
    return result == null ? null : (result as _Record);
  }

  Future<DateTime> _put(String key, Uint8List bytes) async {
    final db = await _open();
    final modified = DateTime.now();
    final tx = db.transaction(_storeName.toJS, 'readwrite', web.IDBTransactionOptions(durability: 'strict'));
    final done = _complete(tx);
    // The structured clone copies the bytes so the caller's buffer is not retained.
    tx
        .objectStore(_storeName)
        .put(_Record(key: key, bytes: bytes.toJS, lastModified: modified.millisecondsSinceEpoch.toDouble()));
    await done;
    return modified;
  }

  @override
  Future<StoredBytes?> read(String key) async {
    final record = await _get(key);
    if (record == null) return null;
    return StoredBytes(record.bytes.toDart, DateTime.fromMillisecondsSinceEpoch(record.lastModified.toInt()));
  }

  @override
  Future<DateTime?> lastModified(String key) async {
    final record = await _get(key);
    return record == null ? null : DateTime.fromMillisecondsSinceEpoch(record.lastModified.toInt());
  }

  @override
  Future<DateTime> write(String key, Uint8List bytes) async {
    checkVaultStorageKey(key);
    return await _put(key, bytes);
  }

  @override
  Future<bool> exists(String key) async => (await _get(key)) != null;

  @override
  Future<void> delete(String key) async {
    checkVaultStorageKey(key);
    final db = await _open();
    final tx = db.transaction(_storeName.toJS, 'readwrite', web.IDBTransactionOptions(durability: 'strict'));
    final done = _complete(tx);
    tx.objectStore(_storeName).delete(key.toJS);
    await done;
  }

  @override
  Future<void> copy(String fromKey, String toKey) async {
    final source = await _get(fromKey);
    if (source == null) throw StateError('Cannot copy missing vault storage key $fromKey');
    await _put(toKey, source.bytes.toDart);
  }

  @override
  Future<List<String>> list(String prefix) async {
    final db = await _open();
    final store = db.transaction(_storeName.toJS, 'readonly').objectStore(_storeName);
    // ￿ sorts after any character that can appear in a key we create
    final range = web.IDBKeyRange.bound(prefix.toJS, '$prefix￿'.toJS);
    final keys = await _request<JSArray<JSString>>(store.getAllKeys(range));
    return keys.toDart.map((k) => k.toDart).toList()..sort();
  }
}
