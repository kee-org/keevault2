import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/web/kv1_cleanup.dart';
import 'package:keevault/web/kv1_data.dart';
import 'package:keevault/web/kv1_recovery.dart';

import 'kv1_test_support.dart';

void main() {
  late FakeKv1LocalStorage storage;
  late FakeKv1FilesCache cache;
  late Kv1RecoveryRecords records;
  late Kv1Data data;

  Kv1LegacyCleanup cleanup({required bool enabled}) => Kv1LegacyCleanup(data: data, records: records, enabled: enabled);

  setUp(() {
    storage = FakeKv1LocalStorage({
      kv1AppSettingsKey: kv1AppSettingsJson(),
      kv1FileInfoStorageKey(kv1TestUserId): kv1FileInfoJson(modified: false),
      kv1FileInfoStorageKey('second-user'): kv1FileInfoJson(id: 'second-file', modified: false),
      'flutter.keep': 'kv2 data',
      'kv.used': '1',
      'kv.kv1Recovery': '{}',
    });
    cache = FakeKv1FilesCache(
      files: {
        kv1TestFileId: Uint8List.fromList([1]),
      },
    );
    records = Kv1RecoveryRecords(Kv1MemoryRecordStore());
    data = Kv1Data(localStorage: storage, filesCache: cache);
  });

  test('the shipped constant is false: nothing is deleted until someone turns it on by hand', () {
    expect(kv1LegacyCleanupEnabled, isFalse);
  });

  test('by default the cleanup follows the shipped constant', () {
    expect(Kv1LegacyCleanup(data: data, records: records).enabled, kv1LegacyCleanupEnabled);
  });

  test('disabled: reports so and neither reads nor deletes anything', () async {
    final before = Map.of(storage.values);
    expect(await cleanup(enabled: false).run(), Kv1CleanupResult.disabled);
    expect(storage.values, before);
    expect(storage.removed, isEmpty);
    expect(cache.deleted, isFalse);
    expect(cache.reads, 0);
  });

  test('disabled: not even when there is nothing left to recover and a callback is waiting', () async {
    var called = false;
    final c = Kv1LegacyCleanup(data: data, records: records, enabled: false, onDeleted: () => called = true);
    await c.run();
    expect(called, isFalse);
    expect(storage.removed, isEmpty);
  });

  test('enabled: removes appSettings, every fileInfo list and the cache, and nothing else', () async {
    var called = false;
    final c = Kv1LegacyCleanup(data: data, records: records, enabled: true, onDeleted: () => called = true);
    expect(await c.run(), Kv1CleanupResult.deleted);
    expect(
      storage.removed,
      unorderedEquals([kv1AppSettingsKey, kv1FileInfoStorageKey(kv1TestUserId), kv1FileInfoStorageKey('second-user')]),
    );
    expect(storage.values.keys, unorderedEquals(['flutter.keep', 'kv.used', 'kv.kv1Recovery']));
    expect(cache.deleted, isTrue);
    expect(called, isTrue);
  });

  test('enabled: with nothing from KV1 there is nothing to delete', () async {
    data = Kv1Data(
      localStorage: FakeKv1LocalStorage({'flutter.keep': 'x'}),
      filesCache: FakeKv1FilesCache(present: false),
    );
    expect(await cleanup(enabled: true).run(), Kv1CleanupResult.nothingToDelete);
  });

  test('enabled: unsynced changes that nobody has dealt with block it, for any user', () async {
    storage.values[kv1FileInfoStorageKey('second-user')] = kv1FileInfoJson(id: 'second-file', modified: true);
    expect(await cleanup(enabled: true).run(), Kv1CleanupResult.blockedByUnrecoveredChanges);
    expect(storage.removed, isEmpty);
    expect(cache.deleted, isFalse);
  });

  test('enabled: once the changes have been recovered (or downloaded or skipped) it goes ahead', () async {
    storage.values[kv1FileInfoStorageKey(kv1TestUserId)] = kv1FileInfoJson(modified: true);
    expect(await cleanup(enabled: true).run(), Kv1CleanupResult.blockedByUnrecoveredChanges);
    records.record(data.fileInfosForUser([kv1TestUserId]).single, Kv1RecoveryOutcome.merged);
    expect(await cleanup(enabled: true).run(), Kv1CleanupResult.deleted);
    expect(cache.deleted, isTrue);
  });

  test('enabled: a file KV1 has touched again since it was recovered blocks it again', () async {
    storage.values[kv1FileInfoStorageKey(kv1TestUserId)] = kv1FileInfoJson(modified: true);
    records.record(data.fileInfosForUser([kv1TestUserId]).single, Kv1RecoveryOutcome.merged);
    storage.values[kv1FileInfoStorageKey(kv1TestUserId)] = kv1FileInfoJson(
      modified: true,
      syncDate: '2025-06-01T00:00:00.000Z',
    );
    expect(await cleanup(enabled: true).run(), Kv1CleanupResult.blockedByUnrecoveredChanges);
    expect(cache.deleted, isFalse);
  });

  test('enabled: a failure is reported, not thrown', () async {
    data = Kv1Data(localStorage: storage, filesCache: _FailingCache());
    expect(await cleanup(enabled: true).run(), Kv1CleanupResult.failed);
  });
}

class _FailingCache extends FakeKv1FilesCache {
  @override
  Future<void> deleteDatabase() => throw StateError('blocked by another tab');
}
