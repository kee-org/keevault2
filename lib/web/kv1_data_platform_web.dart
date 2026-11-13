import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../logging/logger.dart';
import 'kv1_data.dart';

Kv1Data createKv1Data() => Kv1Data(localStorage: _BrowserKv1LocalStorage(), filesCache: _BrowserKv1FilesCache());

/// The localStorage key of Kee Vault 2's own record of what it has done with KV1's data. Not one of KV1's keys, and not
/// one of the `flutter.` prefixed keys of the shared preferences plugin.
const kv1RecoveryRecordKey = 'kv.kv1Recovery';

Kv1RecoveryRecordStore createKv1RecoveryRecordStore() => _BrowserRecordStore();

class _BrowserKv1LocalStorage implements Kv1LocalStorage {
  @override
  List<String> keys() {
    final storage = web.window.localStorage;
    final result = <String>[];
    for (var i = 0; i < storage.length; i++) {
      final key = storage.key(i);
      if (key != null) result.add(key);
    }
    return result;
  }

  @override
  String? read(String key) => web.window.localStorage.getItem(key);

  @override
  void remove(String key) => web.window.localStorage.removeItem(key);
}

class _BrowserRecordStore implements Kv1RecoveryRecordStore {
  @override
  String? read() {
    try {
      return web.window.localStorage.getItem(kv1RecoveryRecordKey);
    } catch (e) {
      l.d('Could not read the Kee Vault 1 recovery record: $e');
      return null;
    }
  }

  @override
  void write(String json) {
    try {
      web.window.localStorage.setItem(kv1RecoveryRecordKey, json);
    } catch (e) {
      // Without the record, recovery may be offered again next time, which is safe: merging twice changes nothing
      l.w('Could not store the Kee Vault 1 recovery record: $e');
    }
  }
}

/// Reads the `FilesCache` IndexedDB database that Kee Vault 1 created.
///
/// Opening a database that does not exist would CREATE it (empty, with no object store), which would break KV1 if we
/// ever rolled back to it: KV1 only creates its object store when the database is new. So every open aborts the version
/// change that creating a database involves, which leaves nothing behind. The connection is closed after every use so
/// that it never blocks a version change or deletion by another tab.
class _BrowserKv1FilesCache implements Kv1FilesCache {
  /// The open database, or null if it does not exist.
  Future<web.IDBDatabase?> _openExisting() {
    final completer = Completer<web.IDBDatabase?>();
    // Deliberately no version: we must not change the database's version either
    final request = web.window.indexedDB.open(kv1FilesCacheDatabaseName);
    var wouldCreate = false;
    request.onupgradeneeded = ((web.Event _) {
      wouldCreate = true;
      try {
        request.transaction?.abort();
      } catch (e) {
        l.w('Could not abort the creation of an empty Kee Vault 1 cache database: $e');
      }
    }).toJS;
    request.onsuccess = ((web.Event _) {
      final db = request.result as web.IDBDatabase;
      if (wouldCreate) {
        // Should not be possible after the abort, but never leave an empty database behind
        db.close();
        completer.complete(null);
        return;
      }
      db.onversionchange = ((web.Event _) => db.close()).toJS;
      completer.complete(db);
    }).toJS;
    request.onerror = ((web.Event event) {
      if (wouldCreate) {
        // The expected result of our own abort: there is no Kee Vault 1 cache
        event.preventDefault();
        completer.complete(null);
      } else {
        completer.completeError(StateError('Failed to open the Kee Vault 1 cache: ${request.error?.message}'));
      }
    }).toJS;
    request.onblocked = ((web.Event _) {
      if (!completer.isCompleted) completer.completeError(StateError('The Kee Vault 1 cache is blocked'));
    }).toJS;
    return completer.future;
  }

  @override
  Future<bool> exists() async {
    final db = await _openExisting();
    if (db == null) return false;
    db.close();
    return true;
  }

  @override
  Future<Uint8List?> read(String fileId) async {
    final db = await _openExisting();
    if (db == null) return null;
    try {
      if (!db.objectStoreNames.contains(kv1FilesCacheStoreName)) return null;
      final completer = Completer<JSAny?>();
      final transaction = db.transaction(kv1FilesCacheStoreName.toJS, 'readonly');
      final request = transaction.objectStore(kv1FilesCacheStoreName).get(fileId.toJS);
      request.onsuccess = ((web.Event _) => completer.complete(request.result)).toJS;
      request.onerror = ((web.Event _) => completer.completeError(
        StateError('Failed to read from the Kee Vault 1 cache: ${request.error?.message}'),
      )).toJS;
      final value = await completer.future;
      return _toBytes(value);
    } finally {
      db.close();
    }
  }

  /// KV1 stores an ArrayBuffer. Typed arrays are accepted too in case another version stored one.
  Uint8List? _toBytes(JSAny? value) {
    if (value == null) return null;
    if (value.isA<JSArrayBuffer>()) {
      return Uint8List.fromList((value as JSArrayBuffer).toDart.asUint8List());
    }
    if (value.isA<JSUint8Array>()) {
      return Uint8List.fromList((value as JSUint8Array).toDart);
    }
    l.w('Unexpected type of Kee Vault 1 cached file');
    return null;
  }

  @override
  Future<void> deleteDatabase() {
    final completer = Completer<void>();
    final request = web.window.indexedDB.deleteDatabase(kv1FilesCacheDatabaseName);
    request.onsuccess = ((web.Event _) {
      if (!completer.isCompleted) completer.complete();
    }).toJS;
    request.onerror = ((web.Event _) {
      if (!completer.isCompleted) {
        completer.completeError(StateError('Failed to delete the Kee Vault 1 cache: ${request.error?.message}'));
      }
    }).toJS;
    request.onblocked = ((web.Event _) {
      if (!completer.isCompleted) completer.completeError(StateError('Deleting the Kee Vault 1 cache is blocked'));
    }).toJS;
    return completer.future;
  }
}
