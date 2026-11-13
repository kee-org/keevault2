import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/web/kv1_data.dart';

import 'kv1_test_support.dart';

void main() {
  group('storage keys', () {
    test('match what KV1 writes: camelCase of file-info plus the user ID', () {
      expect(kv1SettingsStorageKey('app-settings'), kv1AppSettingsKey);
      expect(kv1FileInfoStorageKey('abc123'), 'fileInfoabc123');
    });

    test('a hyphen in the user ID is removed and the next character capitalised, as KV1 does', () {
      expect(kv1FileInfoStorageKey('ab-cd-ef'), 'fileInfoabCdEf');
      expect(kv1FileInfoStorageKey('ab-_c'), 'fileInfoab_c');
      // Nothing after the hyphen to capitalise
      expect(kv1FileInfoStorageKey('abc-'), 'fileInfoabc-');
    });

    test('base64 characters other than hyphen are left alone', () {
      expect(kv1FileInfoStorageKey(kv1TestUserId), 'fileInfo$kv1TestUserId');
    });
  });

  group('parseKv1FileInfos', () {
    test('reads a modified account vault', () {
      final files = parseKv1FileInfos(kv1FileInfoJson(), storageKey: 'fileInfoX');
      expect(files, hasLength(1));
      final file = files.single;
      expect(file.id, kv1TestFileId);
      expect(file.modified, isTrue);
      expect(file.isAccountVault, isTrue);
      expect(file.storageKey, 'fileInfoX');
      expect(file.syncDate, '2025-01-02T03:04:05.678Z');
      expect(file.fingerprint, '$kv1TestFileId|2025-01-02T03:04:05.678Z|2025-01-02T03:04:05.000Z');
    });

    test('an unmodified file, and one with other storage, are not account vaults needing recovery', () {
      expect(parseKv1FileInfos(kv1FileInfoJson(modified: false), storageKey: 'k').single.modified, isFalse);
      expect(parseKv1FileInfos(kv1FileInfoJson(storage: 'file'), storageKey: 'k').single.isAccountVault, isFalse);
    });

    test('modified must be exactly true', () {
      final json = '[{"id":"a","storage":"vault","modified":"true"},{"id":"b","storage":"vault"}]';
      expect(parseKv1FileInfos(json, storageKey: 'k').map((f) => f.modified), [false, false]);
    });

    test('never throws on damaged or unexpected data', () {
      for (final json in [null, '', 'not json', '{}', '"x"', '[1,"a",null,{"name":"no id"},{"id":""}]', '[{"id":5}]']) {
        expect(parseKv1FileInfos(json, storageKey: 'k'), isEmpty, reason: '$json');
      }
    });

    test('several files in one list', () {
      final json = '[{"id":"a","storage":"vault","modified":true},{"id":"b","storage":"vault","modified":false}]';
      expect(parseKv1FileInfos(json, storageKey: 'k').map((f) => f.id), ['a', 'b']);
    });
  });

  group('parseKv1AppSettings', () {
    test('reads the remembered email and the user ID lookup', () {
      final settings = parseKv1AppSettings(kv1AppSettingsJson())!;
      expect(settings.rememberedAccountEmail, 'someone@example.com');
      expect(settings.userIdByEmailHash, {kv1TestEmailHash: kv1TestUserId});
    });

    test('a cleared email is no email', () {
      expect(parseKv1AppSettings(kv1AppSettingsJson(email: ''))!.rememberedAccountEmail, isNull);
      expect(parseKv1AppSettings(kv1AppSettingsJson(email: null))!.rememberedAccountEmail, isNull);
    });

    test('never throws on damaged data', () {
      for (final json in [null, '', 'not json', '[]', '"x"', '1']) {
        expect(parseKv1AppSettings(json), isNull, reason: '$json');
      }
    });
  });

  group('Kv1Data', () {
    late FakeKv1LocalStorage storage;
    late FakeKv1FilesCache cache;
    late Kv1Data data;

    setUp(() {
      storage = FakeKv1LocalStorage({
        kv1AppSettingsKey: kv1AppSettingsJson(),
        kv1FileInfoStorageKey(kv1TestUserId): kv1FileInfoJson(),
        kv1FileInfoStorageKey('other-user'): kv1FileInfoJson(id: 'other-file', modified: false),
        'flutter.something': 'unrelated',
        'kv.used': '1',
      });
      cache = FakeKv1FilesCache(
        files: {
          kv1TestFileId: Uint8List.fromList([1, 2, 3]),
        },
      );
      data = Kv1Data(localStorage: storage, filesCache: cache);
    });

    test('allFileInfos finds every user, and only fileInfo keys', () {
      expect(data.allFileInfos().map((f) => f.id), unorderedEquals([kv1TestFileId, 'other-file']));
    });

    test('fileInfosForUser reads only that user, trying each candidate once', () {
      expect(data.fileInfosForUser([kv1TestUserId, kv1TestUserId, '']).map((f) => f.id), [kv1TestFileId]);
      expect(data.fileInfosForUser(['nobody']), isEmpty);
    });

    test('user ID candidates: the known ID, KV1 own lookup from the hashed email, then the hashed email', () {
      expect(data.userIdCandidates(userId: 'known', emailHashed: kv1TestEmailHash), [
        'known',
        kv1TestUserId,
        kv1TestEmailHash,
      ]);
      expect(data.userIdCandidates(userId: kv1TestUserId, emailHashed: kv1TestEmailHash), [
        kv1TestUserId,
        kv1TestEmailHash,
      ]);
      expect(data.userIdCandidates(), isEmpty);
    });

    test('a user whose KV1 ID is their hashed email (no lookup entry) is still found', () {
      storage.values[kv1AppSettingsKey] = kv1AppSettingsJson(userId: null);
      storage.values[kv1FileInfoStorageKey(kv1TestEmailHash)] = kv1FileInfoJson(id: 'by-hash');
      final ids = data.userIdCandidates(userId: 'known-but-new', emailHashed: kv1TestEmailHash);
      expect(data.fileInfosForUser(ids).map((f) => f.id), ['by-hash']);
    });

    test('the remembered email is available for other code to use', () {
      expect(data.rememberedAccountEmail(), 'someone@example.com');
    });

    test('file bytes come from the cache by file ID', () async {
      expect(await data.readFileBytes(kv1TestFileId), [1, 2, 3]);
      expect(await data.readFileBytes('missing'), isNull);
    });

    test('hasAnyData is true for settings, file infos or the cache alone', () async {
      expect(await data.hasAnyData(), isTrue);
      expect(
        await Kv1Data(
          localStorage: FakeKv1LocalStorage({kv1AppSettingsKey: '{}'}),
          filesCache: FakeKv1FilesCache(present: false),
        ).hasAnyData(),
        isTrue,
      );
      expect(
        await Kv1Data(
          localStorage: FakeKv1LocalStorage({'fileInfoabc': '[]'}),
          filesCache: FakeKv1FilesCache(present: false),
        ).hasAnyData(),
        isTrue,
      );
      expect(await Kv1Data(localStorage: FakeKv1LocalStorage(), filesCache: FakeKv1FilesCache()).hasAnyData(), isTrue);
    });

    test('hasAnyData is false when KV1 left nothing, whatever else is in localStorage', () async {
      final empty = Kv1Data(
        localStorage: FakeKv1LocalStorage({'flutter.x': '1', 'kv.used': '1', 'kv.kv1Recovery': '{}'}),
        filesCache: FakeKv1FilesCache(present: false),
      );
      expect(await empty.hasAnyData(), isFalse);
    });

    test('reading never changes anything', () async {
      final before = Map.of(storage.values);
      data.appSettings();
      data.allFileInfos();
      data.fileInfosForUser([kv1TestUserId]);
      data.userIdCandidates(userId: 'x', emailHashed: kv1TestEmailHash);
      await data.readFileBytes(kv1TestFileId);
      await data.hasAnyData();
      expect(storage.values, before);
      expect(storage.removed, isEmpty);
      expect(cache.deleted, isFalse);
    });

    test('a browser that refuses access to storage reads as no data', () async {
      final blocked = Kv1Data(localStorage: _ThrowingStorage(), filesCache: _ThrowingCache());
      expect(blocked.appSettings(), isNull);
      expect(blocked.allFileInfos(), isEmpty);
      expect(blocked.fileInfosForUser(['x']), isEmpty);
      expect(await blocked.hasAnyData(), isFalse);
    });
  });
}

class _ThrowingStorage implements Kv1LocalStorage {
  @override
  List<String> keys() => throw StateError('blocked');
  @override
  String? read(String key) => throw StateError('blocked');
  @override
  void remove(String key) => throw StateError('blocked');
}

class _ThrowingCache implements Kv1FilesCache {
  @override
  Future<bool> exists() => throw StateError('blocked');
  @override
  Future<Uint8List?> read(String fileId) => throw StateError('blocked');
  @override
  Future<void> deleteDatabase() => throw StateError('blocked');
}
