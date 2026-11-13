@TestOn('browser')
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/web/kv1_cleanup.dart';
import 'package:keevault/web/kv1_data.dart';
import 'package:keevault/web/kv1_recovery.dart';
import 'package:web/web.dart' as web;

import 'kv1_test_support.dart';

// The browser side of the Kee Vault 1 data: localStorage and the `FilesCache` IndexedDB database, created here exactly as
// KV1 creates it (app/scripts/storage/io-browser-cache.js). Runs under both dart2js and dart2wasm:
//   flutter test --platform chrome [--wasm] test/kv1_data_web_test.dart

Future<T> _await<T extends JSAny?>(web.IDBRequest request) {
  final completer = Completer<T>();
  request.onsuccess = ((web.Event _) => completer.complete(request.result as T)).toJS;
  request.onerror = ((web.Event _) => completer.completeError(StateError('${request.error?.message}'))).toJS;
  return completer.future;
}

/// What KV1 does: open with no version, create the `files` store on upgrade, put(data, id)
Future<void> _kv1WritesCache(Map<String, JSAny> files) async {
  final request = web.window.indexedDB.open('FilesCache');
  request.onupgradeneeded = ((web.Event _) {
    (request.result as web.IDBDatabase).createObjectStore('files');
  }).toJS;
  final db = await _await<web.IDBDatabase>(request);
  final tx = db.transaction(['files'.toJS].toJS, 'readwrite');
  final done = Completer<void>();
  tx.oncomplete = ((web.Event _) => done.complete()).toJS;
  for (final entry in files.entries) {
    tx.objectStore('files').put(entry.value, entry.key.toJS);
  }
  await done.future;
  db.close();
}

Future<void> _deleteCache() => _await<JSAny?>(web.window.indexedDB.deleteDatabase('FilesCache'));

Future<List<String>> _databaseNames() async {
  final result = await web.window.indexedDB.databases().toDart;
  return result.toDart.map((info) => info.name).toList();
}

Future<({int version, List<String> stores})> _inspectCache() async {
  final request = web.window.indexedDB.open('FilesCache');
  final db = await _await<web.IDBDatabase>(request);
  final stores = <String>[for (var i = 0; i < db.objectStoreNames.length; i++) db.objectStoreNames.item(i)!];
  final version = db.version;
  db.close();
  return (version: version, stores: stores);
}

void main() {
  final storage = web.window.localStorage;
  final kv1Keys = [kv1AppSettingsKey, kv1FileInfoStorageKey(kv1TestUserId), kv1FileInfoStorageKey('other')];

  setUp(() async {
    await _deleteCache();
    for (final key in [...kv1Keys, 'kv.kv1Recovery']) {
      storage.removeItem(key);
    }
  });

  tearDown(() async {
    await _deleteCache();
    for (final key in [...kv1Keys, 'kv.kv1Recovery']) {
      storage.removeItem(key);
    }
  });

  group('localStorage', () {
    test('reads settings and file lists under the keys KV1 uses', () {
      storage.setItem(kv1AppSettingsKey, kv1AppSettingsJson());
      storage.setItem(kv1FileInfoStorageKey(kv1TestUserId), kv1FileInfoJson());
      storage.setItem('flutter.unrelated', 'x');
      final data = Kv1Data.browser();

      expect(data.rememberedAccountEmail(), 'someone@example.com');
      expect(data.fileInfosForUser([kv1TestUserId]).single.id, kv1TestFileId);
      expect(data.allFileInfos().where((f) => f.modified), hasLength(1));
      storage.removeItem('flutter.unrelated');
    });

    test('with nothing there it finds nothing', () async {
      final data = Kv1Data.browser();
      expect(data.appSettings(), isNull);
      expect(data.allFileInfos(), isEmpty);
      expect(await data.hasAnyData(), isFalse);
    });
  });

  group('FilesCache', () {
    test('a cache that does not exist is not there, and looking does not create it', () async {
      final cache = Kv1Data.browser().filesCache;
      expect(await cache.exists(), isFalse);
      expect(await cache.read(kv1TestFileId), isNull);
      expect(await Kv1Data.browser().hasAnyData(), isFalse);
      // Creating an empty database would break Kee Vault 1 after a rollback: it only creates its store with the database
      expect(await _databaseNames(), isNot(contains('FilesCache')));
    });

    test('reads an ArrayBuffer by file ID, as KV1 stores it', () async {
      final bytes = Uint8List.fromList([for (var i = 0; i < 1000; i++) i % 251]);
      await _kv1WritesCache({kv1TestFileId: bytes.buffer.toJS});
      final cache = Kv1Data.browser().filesCache;

      expect(await cache.exists(), isTrue);
      expect(await cache.read(kv1TestFileId), bytes);
      expect(await cache.read('some-other-file'), isNull);
      expect(await Kv1Data.browser().hasAnyData(), isTrue);
    });

    test('also reads a typed array', () async {
      await _kv1WritesCache({
        'typed': Uint8List.fromList([5, 6, 7]).toJS,
      });
      expect(await Kv1Data.browser().readFileBytes('typed'), [5, 6, 7]);
    });

    test('reading leaves the database as KV1 made it: same version, same store, same contents', () async {
      await _kv1WritesCache({
        kv1TestFileId: Uint8List.fromList([1, 2, 3]).buffer.toJS,
      });
      final before = await _inspectCache();
      final cache = Kv1Data.browser().filesCache;
      await cache.exists();
      await cache.read(kv1TestFileId);
      await cache.read('missing');
      final after = await _inspectCache();

      expect(before.version, 1);
      expect(after.version, before.version);
      expect(after.stores, ['files']);
      expect(await cache.read(kv1TestFileId), [1, 2, 3]);
    });

    test('the connection is closed, so KV1 or another tab can still delete or upgrade the database', () async {
      await _kv1WritesCache({
        kv1TestFileId: Uint8List.fromList([1]).buffer.toJS,
      });
      final cache = Kv1Data.browser().filesCache;
      await cache.read(kv1TestFileId);
      await cache.exists();
      // A blocked deletion would never finish
      await _deleteCache().timeout(const Duration(seconds: 5));
      expect(await _databaseNames(), isNot(contains('FilesCache')));
    });
  });

  group('recovery record', () {
    test('is kept under its own key and never touches KV1 keys', () {
      storage.setItem(kv1AppSettingsKey, kv1AppSettingsJson());
      final before = storage.getItem(kv1AppSettingsKey);
      final records = Kv1RecoveryRecords(Kv1RecoveryRecordStore.browser());
      final file = parseKv1FileInfos(kv1FileInfoJson(), storageKey: 'k').single;
      records.record(file, Kv1RecoveryOutcome.merged);

      expect(storage.getItem('kv.kv1Recovery'), isNotNull);
      expect(Kv1RecoveryRecords(Kv1RecoveryRecordStore.browser()).isHandled(file), isTrue);
      expect(storage.getItem(kv1AppSettingsKey), before);
    });
  });

  group('cleanup (only when explicitly enabled; the shipped flag is off)', () {
    test('deletes the KV1 keys and the cache but nothing else', () async {
      storage.setItem(kv1AppSettingsKey, kv1AppSettingsJson());
      storage.setItem(kv1FileInfoStorageKey(kv1TestUserId), kv1FileInfoJson(modified: false));
      storage.setItem('kv.kv1Recovery', '{}');
      await _kv1WritesCache({
        kv1TestFileId: Uint8List.fromList([1]).buffer.toJS,
      });
      final data = Kv1Data.browser();
      final records = Kv1RecoveryRecords(Kv1RecoveryRecordStore.browser());

      expect(await Kv1LegacyCleanup(data: data, records: records, enabled: false).run(), Kv1CleanupResult.disabled);
      expect(storage.getItem(kv1AppSettingsKey), isNotNull);
      expect(await data.filesCache.exists(), isTrue);

      expect(await Kv1LegacyCleanup(data: data, records: records, enabled: true).run(), Kv1CleanupResult.deleted);
      expect(storage.getItem(kv1AppSettingsKey), isNull);
      expect(storage.getItem(kv1FileInfoStorageKey(kv1TestUserId)), isNull);
      expect(storage.getItem('kv.kv1Recovery'), isNotNull);
      expect(await data.filesCache.exists(), isFalse);
    });
  });
}
