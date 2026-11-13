import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/cubit/kv1_recovery_cubit.dart';
import 'package:keevault/files/file_exporter.dart';
import 'package:keevault/vault_backend/user.dart';
import 'package:keevault/web/kv1_cleanup.dart';
import 'package:keevault/web/kv1_data.dart';
import 'package:keevault/web/kv1_recovery.dart';

import 'kv1_test_support.dart';

class _FakeVault implements Kv1RecoveryVault {
  _FakeVault(this.credentials);

  final Credentials credentials;
  bool ready = true;
  final List<Kv1MergeResult> results = [];
  final List<({Uint8List bytes, Credentials credentials, bool differ})> calls = [];

  @override
  Credentials? get currentCredentials => credentials;

  @override
  bool get canAcceptRecoveredFile => ready;

  @override
  Future<Kv1MergeResult> mergeRecoveredFile(
    User user,
    Uint8List bytes,
    Credentials credentials, {
    required bool credentialsDiffer,
  }) async {
    calls.add((bytes: bytes, credentials: credentials, differ: credentialsDiffer));
    return results.removeAt(0);
  }
}

class _FakeExporter implements FileExporter {
  final List<({String name, Uint8List data})> saved = [];
  bool cancel = false;

  @override
  bool get isDownload => true;

  @override
  Future<String?> saveFile({
    required String fileName,
    required Uint8List data,
    String mimeType = 'application/octet-stream',
  }) async {
    if (cancel) return null;
    saved.add((name: fileName, data: data));
    return fileName;
  }
}

void main() {
  final bytes = Uint8List.fromList([9, 8, 7]);
  late _FakeVault vault;
  late FakeKv1LocalStorage storage;
  late FakeKv1FilesCache cache;
  late Kv1Data data;
  late Kv1RecoveryRecords records;
  late _FakeExporter exporter;
  late StreamController<void> resets;
  late Kv1RecoveryCubit cubit;
  late User user;

  Kv1RecoveryCubit build({bool enabled = true}) => Kv1RecoveryCubit(
    vault: vault,
    data: data,
    records: records,
    cleanup: Kv1LegacyCleanup(data: data, records: records),
    enabled: enabled,
    exporter: exporter,
    clock: () => DateTime.utc(2026, 11, 16),
    resetSignals: resets.stream,
  );

  setUp(() {
    vault = _FakeVault(Credentials(ProtectedValue.fromString('current')));
    storage = FakeKv1LocalStorage({
      kv1AppSettingsKey: kv1AppSettingsJson(),
      kv1FileInfoStorageKey(kv1TestUserId): kv1FileInfoJson(),
    });
    cache = FakeKv1FilesCache(files: {kv1TestFileId: bytes});
    data = Kv1Data(localStorage: storage, filesCache: cache);
    records = Kv1RecoveryRecords(Kv1MemoryRecordStore());
    exporter = _FakeExporter();
    resets = StreamController<void>.broadcast();
    user = User()
      ..id = kv1TestUserId
      ..emailHashed = kv1TestEmailHash
      ..email = 'someone@example.com';
    cubit = build();
  });

  tearDown(() async {
    await cubit.close();
    await resets.close();
  });

  group('nothing to do', () {
    test('disabled (not the web): never looks', () async {
      cubit = build(enabled: false);
      await cubit.check(user);
      expect(cache.reads, 0);
      expect(vault.calls, isEmpty);
    });

    test('no modified file: nothing is read or merged, and it does not look again', () async {
      storage.values[kv1FileInfoStorageKey(kv1TestUserId)] = kv1FileInfoJson(modified: false);
      await cubit.check(user);
      expect(cubit.state, isA<Kv1RecoveryIdle>());
      expect(cache.reads, 0);
      expect(vault.calls, isEmpty);
      // Changing the data now shows that a second check is skipped
      storage.values[kv1FileInfoStorageKey(kv1TestUserId)] = kv1FileInfoJson();
      await cubit.check(user);
      expect(vault.calls, isEmpty);
    });

    test('another user\'s unsynced changes are left alone', () async {
      storage.values.remove(kv1FileInfoStorageKey(kv1TestUserId));
      storage.values[kv1FileInfoStorageKey('someone-else')] = kv1FileInfoJson();
      await cubit.check(user);
      expect(vault.calls, isEmpty);
      expect(records.load(), isEmpty);
    });

    test('waits while the vault is busy, then does it when ready', () async {
      vault.ready = false;
      await cubit.check(user);
      expect(cache.reads, 0);
      vault.ready = true;
      vault.results.add(Kv1MergeResult.merged);
      await cubit.check(user);
      expect(vault.calls, hasLength(1));
    });
  });

  group('merging with the vault password', () {
    test('merges, records it, reports it and never offers it again', () async {
      vault.results.add(Kv1MergeResult.merged);
      final states = <Kv1RecoveryState>[];
      final sub = cubit.stream.listen(states.add);
      await cubit.check(user);
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();

      expect(vault.calls, hasLength(1));
      expect(vault.calls.single.bytes, bytes);
      expect(vault.calls.single.credentials, same(vault.credentials));
      expect(vault.calls.single.differ, isFalse);
      expect(states.map((s) => s.runtimeType), [Kv1RecoveryInProgress, Kv1RecoveryCompleted]);
      expect((states.last as Kv1RecoveryCompleted).fileCount, 1);
      expect(records.load()[kv1TestFileId]!.outcome, Kv1RecoveryOutcome.merged);

      cubit.acknowledge();
      expect(cubit.state, isA<Kv1RecoveryIdle>());
      await cubit.check(user);
      expect(vault.calls, hasLength(1));
    });

    test('a fresh cubit (a new session) finds it already done, using KV2 record only', () async {
      vault.results.add(Kv1MergeResult.merged);
      await cubit.check(user);
      final next = build();
      await next.check(user);
      expect(vault.calls, hasLength(1));
      await next.close();
    });

    test('KV1 storage is untouched by a successful recovery', () async {
      final before = Map.of(storage.values);
      vault.results.add(Kv1MergeResult.merged);
      await cubit.check(user);
      expect(storage.values, before);
      expect(storage.removed, isEmpty);
      expect(cache.deleted, isFalse);
    });

    test('if the vault is busy when the merge starts, nothing is recorded and it is tried again later', () async {
      vault.results.addAll([Kv1MergeResult.busy, Kv1MergeResult.merged]);
      await cubit.check(user);
      expect(cubit.state, isA<Kv1RecoveryIdle>());
      expect(records.load(), isEmpty);
      await cubit.check(user);
      expect(vault.calls, hasLength(2));
      expect(records.load()[kv1TestFileId]!.outcome, Kv1RecoveryOutcome.merged);
    });

    test('a file with no cached bytes is recorded as missing and nothing is merged', () async {
      cache.files.clear();
      await cubit.check(user);
      expect(vault.calls, isEmpty);
      expect(records.load()[kv1TestFileId]!.outcome, Kv1RecoveryOutcome.missing);
      expect(cubit.state, isA<Kv1RecoveryIdle>());
    });
  });

  group('the password has changed', () {
    setUp(() async {
      vault.results.add(Kv1MergeResult.wrongPassword);
      await cubit.check(user);
    });

    test('asks for the old password and records nothing yet', () {
      expect(cubit.state, isA<Kv1RecoveryPasswordRequired>());
      expect((cubit.state as Kv1RecoveryPasswordRequired).lastAttemptFailed, isFalse);
      expect(records.load(), isEmpty);
    });

    test('a wrong old password asks again; the right one recovers using different credentials', () async {
      vault.results.addAll([Kv1MergeResult.wrongPassword, Kv1MergeResult.merged]);
      await cubit.submitOldPassword('wrong');
      expect((cubit.state as Kv1RecoveryPasswordRequired).lastAttemptFailed, isTrue);
      expect(vault.calls.last.differ, isTrue);
      expect(vault.calls.last.credentials, isNot(same(vault.credentials)));
      await cubit.submitOldPassword('old password');
      expect(cubit.state, isA<Kv1RecoveryCompleted>());
      expect(records.load()[kv1TestFileId]!.outcome, Kv1RecoveryOutcome.merged);
    });

    test('while waiting, other checks do nothing', () async {
      await cubit.check(user);
      expect(vault.calls, hasLength(1));
      expect(cubit.state, isA<Kv1RecoveryPasswordRequired>());
    });

    test('download offers the raw file as the last resort and then the file is done', () async {
      expect(await cubit.downloadFile(), isTrue);
      expect(exporter.saved.single.data, bytes);
      expect(exporter.saved.single.name, endsWith('.kdbx'));
      expect(records.load()[kv1TestFileId]!.outcome, Kv1RecoveryOutcome.downloaded);
      expect(cubit.state, isA<Kv1RecoveryIdle>());
    });

    test('a cancelled download leaves the choice open', () async {
      exporter.cancel = true;
      expect(await cubit.downloadFile(), isFalse);
      expect(records.load(), isEmpty);
      expect(cubit.state, isA<Kv1RecoveryPasswordRequired>());
    });

    test('skip records the decision and does not ask again', () async {
      await cubit.skip();
      expect(records.load()[kv1TestFileId]!.outcome, Kv1RecoveryOutcome.skipped);
      expect(cubit.state, isA<Kv1RecoveryIdle>());
      await cubit.check(user);
      expect(vault.calls, hasLength(1));
    });

    test('locking the vault forgets the question until the next unlock, which asks again', () async {
      resets.add(null);
      await Future<void>.delayed(Duration.zero);
      expect(cubit.state, isA<Kv1RecoveryIdle>());
      vault.results.add(Kv1MergeResult.wrongPassword);
      await cubit.check(user);
      expect(vault.calls, hasLength(2));
      expect(cubit.state, isA<Kv1RecoveryPasswordRequired>());
    });
  });

  group('a file that cannot be merged', () {
    for (final result in [Kv1MergeResult.incompatible, Kv1MergeResult.failed]) {
      test('${result.name} offers the download and records nothing until the user chooses', () async {
        vault.results.add(result);
        await cubit.check(user);
        expect(cubit.state, isA<Kv1RecoveryUnmergeable>());
        expect(records.load(), isEmpty);
        expect(await cubit.downloadFile(), isTrue);
        expect(records.load()[kv1TestFileId]!.outcome, Kv1RecoveryOutcome.downloaded);
      });
    }
  });

  group('several files', () {
    test('are recovered one after another, and one failure stops at that file', () async {
      storage.values[kv1FileInfoStorageKey(kv1TestUserId)] =
          '[{"id":"a","storage":"vault","modified":true},{"id":"b","storage":"vault","modified":true}]';
      cache.files['a'] = Uint8List.fromList([1]);
      cache.files['b'] = Uint8List.fromList([2]);
      vault.results.addAll([Kv1MergeResult.merged, Kv1MergeResult.incompatible]);
      await cubit.check(user);
      expect(vault.calls.map((c) => c.bytes.first), [1, 2]);
      expect(cubit.state, isA<Kv1RecoveryUnmergeable>());
      expect(records.load().keys, ['a']);
      await cubit.skip();
      expect(records.load().keys, unorderedEquals(['a', 'b']));
      expect(cubit.state, isA<Kv1RecoveryCompleted>());
    });
  });

  group('cleanup', () {
    test('the shipped build deletes nothing after recovery', () async {
      vault.results.add(Kv1MergeResult.merged);
      await cubit.check(user);
      expect(storage.removed, isEmpty);
      expect(cache.deleted, isFalse);
    });
  });
}
