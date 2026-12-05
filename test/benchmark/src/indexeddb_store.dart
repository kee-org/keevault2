import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'vault_benchmark.dart';

extension type _Record._(JSObject _) implements JSObject {
  external factory _Record({String key, JSUint8Array bytes, double lastModified});
}

/// Writes as lib/storage/vault_storage_web.dart does (one record per file, a `strict` durability readwrite transaction
/// that must complete), for the release web benchmark, which cannot import the app's storage because that pulls in
/// Flutter. Keep the two in step if the app's changes.
class IndexedDbBenchStore implements BenchStore {
  IndexedDbBenchStore([this.databaseName = 'keevault-benchmark']);

  final String databaseName;
  static const _storeName = 'files';
  Future<web.IDBDatabase>? _db;

  @override
  String get description => 'IndexedDB (copy of the app\'s)';

  Future<web.IDBDatabase> _open() => _db ??= () {
    final completer = Completer<web.IDBDatabase>();
    final request = web.window.indexedDB.open(databaseName, 1);
    request.onupgradeneeded = ((web.Event _) {
      final db = request.result as web.IDBDatabase;
      if (!db.objectStoreNames.contains(_storeName)) {
        db.createObjectStore(_storeName, web.IDBObjectStoreParameters(keyPath: 'key'.toJS));
      }
    }).toJS;
    request.onsuccess = ((web.Event _) => completer.complete(request.result as web.IDBDatabase)).toJS;
    request.onerror = ((web.Event _) => completer.completeError(
      StateError('IndexedDB: ${request.error?.message}'),
    )).toJS;
    return completer.future;
  }();

  @override
  Future<void> write(String key, Uint8List bytes) async {
    final db = await _open();
    final tx = db.transaction(_storeName.toJS, 'readwrite', web.IDBTransactionOptions(durability: 'strict'));
    final done = Completer<void>();
    // A failure fires both error and abort, so complete only once
    tx.oncomplete = ((web.Event _) {
      if (!done.isCompleted) done.complete();
    }).toJS;
    tx.onerror = ((web.Event _) {
      if (!done.isCompleted) done.completeError(StateError('IndexedDB: ${tx.error?.message}'));
    }).toJS;
    tx.onabort = ((web.Event _) {
      if (!done.isCompleted) done.completeError(StateError('IndexedDB aborted: ${tx.error?.message}'));
    }).toJS;
    tx
        .objectStore(_storeName)
        .put(_Record(key: key, bytes: bytes.toJS, lastModified: DateTime.now().millisecondsSinceEpoch.toDouble()));
    await done.future;
  }
}
