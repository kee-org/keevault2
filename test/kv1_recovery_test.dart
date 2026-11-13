import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/web/kv1_data.dart';
import 'package:keevault/web/kv1_recovery.dart';

import 'kv1_test_support.dart';

Kv1FileInfo _file({
  String id = 'f1',
  bool modified = true,
  String? storage = kv1VaultStorageName,
  String syncDate = 's1',
  String openDate = 'o1',
}) => Kv1FileInfo(
  id: id,
  storageKey: 'fileInfoX',
  storage: storage,
  modified: modified,
  syncDate: syncDate,
  openDate: openDate,
);

void main() {
  group('kv1FilesNeedingRecovery', () {
    test('only modified account vaults', () {
      final files = [
        _file(id: 'modified'),
        _file(id: 'clean', modified: false),
        _file(id: 'other-storage', storage: 'file'),
        _file(id: 'no-storage', storage: null),
      ];
      expect(kv1FilesNeedingRecovery(files, {}).map((f) => f.id), ['modified']);
    });

    test('a file that has been dealt with is not offered again, for any outcome', () {
      for (final outcome in Kv1RecoveryOutcome.values) {
        final store = Kv1MemoryRecordStore();
        final records = Kv1RecoveryRecords(store);
        final file = _file();
        records.record(file, outcome);
        expect(kv1FilesNeedingRecovery([file], records.load()), isEmpty, reason: outcome.name);
        expect(records.isHandled(file), isTrue);
      }
    });

    test('a record stops applying when KV1 has touched the file since (different fingerprint)', () {
      final records = Kv1RecoveryRecords(Kv1MemoryRecordStore());
      records.record(_file(), Kv1RecoveryOutcome.merged);
      expect(kv1FilesNeedingRecovery([_file(syncDate: 's2')], records.load()), hasLength(1));
      expect(kv1FilesNeedingRecovery([_file(openDate: 'o2')], records.load()), hasLength(1));
      expect(kv1FilesNeedingRecovery([_file(id: 'f2')], records.load()), hasLength(1));
    });
  });

  group('Kv1RecoveryRecords', () {
    test('survive being stored and loaded, with the time', () {
      final store = Kv1MemoryRecordStore();
      final at = DateTime.utc(2026, 11, 16, 12, 30);
      Kv1RecoveryRecords(store).record(_file(), Kv1RecoveryOutcome.downloaded, now: at);
      Kv1RecoveryRecords(store).record(_file(id: 'f2'), Kv1RecoveryOutcome.skipped, now: at);
      final loaded = Kv1RecoveryRecords(store).load();
      expect(loaded.keys, unorderedEquals(['f1', 'f2']));
      expect(loaded['f1']!.outcome, Kv1RecoveryOutcome.downloaded);
      expect(loaded['f1']!.at, at);
      expect(loaded['f1']!.fingerprint, _file().fingerprint);
    });

    test('the record holds only a file ID, a fingerprint, an outcome and a time', () {
      final store = Kv1MemoryRecordStore();
      Kv1RecoveryRecords(store).record(_file(), Kv1RecoveryOutcome.merged);
      expect(store.value, isNot(contains('@')));
      expect(store.value, matches(RegExp(r'^\{"f1":\{"fp":"[^"]*","outcome":"merged","at":"[^"]*"\}\}$')));
    });

    test('damaged storage reads as nothing recorded', () {
      for (final raw in [null, '', 'nope', '[]', '{"f1":5}', '{"f1":{"fp":"x","outcome":"bogus","at":"2026-01-01"}}']) {
        expect(Kv1RecoveryRecords(Kv1MemoryRecordStore(raw)).load(), isEmpty, reason: '$raw');
      }
    });

    test('recording never touches KV1 storage', () {
      final kv1 = FakeKv1LocalStorage({kv1AppSettingsKey: kv1AppSettingsJson()});
      final before = Map.of(kv1.values);
      Kv1RecoveryRecords(Kv1MemoryRecordStore()).record(_file(), Kv1RecoveryOutcome.merged);
      expect(kv1.values, before);
    });
  });
}
