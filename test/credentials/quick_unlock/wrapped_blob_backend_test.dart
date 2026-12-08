import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/credentials/quick_unlock/quick_unlock_backend.dart';
import 'package:keevault/credentials/quick_unlock/record_store.dart';
import 'package:keevault/credentials/quick_unlock/wrapped_blob_backend.dart';

import 'fake_key_releaser.dart';

String _b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

List<int> _unb64(String text) => base64Url.decode(text + '=' * ((4 - text.length % 4) % 4));

/// The stored record, decoded to a mutable map, for tampering tests.
Map<String, dynamic> _record(MemoryQuickUnlockRecordStore store) => jsonDecode(store.record!) as Map<String, dynamic>;

void _save(MemoryQuickUnlockRecordStore store, Map<String, dynamic> record) => store.record = jsonEncode(record);

void main() {
  late FakeKeyReleaser releaser;
  late MemoryQuickUnlockRecordStore store;
  late WrappedBlobBackend backend;

  setUp(() {
    releaser = FakeKeyReleaser();
    store = MemoryQuickUnlockRecordStore();
    backend = WrappedBlobBackend(releaser: releaser, store: store, stage: 'dev');
  });

  test('not enrolled initially', () async {
    expect(backend.needsEnrolment, isTrue);
    expect(backend.readNeedsUserAction, isTrue);
    expect(await backend.isEnrolled(), isFalse);
    expect(await backend.read(), isNull);
    expect(await backend.write('hello', {}), isFalse);
  });

  test('enrol, write and read in the same session release nothing', () async {
    await backend.enrol();
    expect(await backend.isEnrolled(), isTrue);
    expect(await backend.write('hello', {'u1': 123}), isTrue);
    expect(await backend.read(), 'hello');
    expect(releaser.releaseCount, 0);
  });

  test('after lock, write does not release and read releases once', () async {
    await backend.enrol();
    await backend.write('old', {});
    backend.lock();

    expect(await backend.write('newest', {}), isTrue);
    expect(releaser.releaseCount, 0);

    expect(await backend.read(), 'newest');
    expect(releaser.releaseCount, 1);

    expect(await backend.read(), 'newest');
    expect(releaser.releaseCount, 1);
  });

  test('a fresh backend over the same store reads with one release', () async {
    await backend.enrol();
    await backend.write('hello', {});

    final restarted = WrappedBlobBackend(releaser: releaser, store: store, stage: 'dev');
    expect(await restarted.isEnrolled(), isTrue);
    expect(await restarted.read(), 'hello');
    expect(releaser.releaseCount, 1);
  });

  test('stored expiry hints are answered by user id', () async {
    await backend.enrol();
    await backend.write('hello', {'u1': 123});
    expect(await backend.storedExpiryFor('u1'), 123);
    expect(await backend.storedExpiryFor('other'), isNull);
  });

  test('the stored record holds neither the contents nor the user id in clear', () async {
    await backend.enrol();
    await backend.write('hello', {'u1': 123});
    final raw = store.record!;
    // A bare substring check for 'u1' would match random base64 now and then, so check the JSON key form.
    expect(raw.contains('hello'), isFalse);
    expect(raw.contains('"u1"'), isFalse);
  });

  test('a changed blob ciphertext is reported as corrupt', () async {
    await backend.enrol();
    await backend.write('hello', {});

    final record = _record(store);
    final blob = record['blob'] as Map<String, dynamic>;
    final ct = _unb64(blob['ct'] as String);
    ct[0] ^= 1;
    blob['ct'] = _b64(ct);
    _save(store, record);

    expect(await backend.read(), isNull);
    expect(backend.lastReadFailure, QuickUnlockReason.corrupt);
  });

  test('a changed slot wrapped key is reported as corrupt after lock', () async {
    await backend.enrol();
    await backend.write('hello', {});
    backend.lock();

    final record = _record(store);
    final slot = (record['slots'] as List).first as Map<String, dynamic>;
    final wrapped = _unb64(slot['wrapped'] as String);
    wrapped[0] ^= 1;
    slot['wrapped'] = _b64(wrapped);
    _save(store, record);

    expect(await backend.read(), isNull);
    expect(backend.lastReadFailure, QuickUnlockReason.corrupt);
    expect(releaser.releaseCount, 1);
  });

  test('a release that gives a different secret is reported as corrupt', () async {
    await backend.enrol();
    await backend.write('hello', {});
    backend.lock();
    releaser.secret = Uint8List.fromList(List<int>.filled(32, 9));

    expect(await backend.read(), isNull);
    expect(backend.lastReadFailure, QuickUnlockReason.corrupt);
  });

  test('a cancelled release is reported with its reason', () async {
    await backend.enrol();
    await backend.write('hello', {});
    backend.lock();
    releaser.throwOnRelease = const QuickUnlockException(QuickUnlockReason.cancelled);

    expect(await backend.read(), isNull);
    expect(backend.lastReadFailure, QuickUnlockReason.cancelled);
  });

  test('a record for another stage is not enrolled here', () async {
    await backend.enrol();
    await backend.write('hello', {});

    final record = _record(store);
    record['stage'] = 'beta';
    _save(store, record);

    expect(await backend.isEnrolled(), isFalse);
    expect(await backend.read(), isNull);
    expect(backend.lastReadFailure, QuickUnlockReason.notEnrolled);
  });

  test('re-enrolling forgets the first slot and drops the old blob', () async {
    await backend.enrol();
    await backend.write('hello', {});
    await backend.enrol();

    expect(releaser.forgotten, [
      {'credentialId': 'fake-1'},
    ]);
    expect(await backend.read(), isNull);
  });

  test('delete forgets the slots, removes the record and reports success', () async {
    await backend.enrol();
    await backend.write('hello', {});

    expect(await backend.delete(), isTrue);
    expect(releaser.forgotten, [
      {'credentialId': 'fake-1'},
    ]);
    expect(store.record, isNull);
    expect(await backend.isEnrolled(), isFalse);
  });

  test('enrol with a secret that is not 32 bytes throws prfFailed', () async {
    releaser.secret = Uint8List.fromList(List<int>.filled(16, 1));
    await expectLater(
      backend.enrol(),
      throwsA(isA<QuickUnlockException>().having((e) => e.reason, 'reason', QuickUnlockReason.prfFailed)),
    );
    expect(store.record, isNull);
  });

  test('overlapping writes run in turn and the last one wins', () async {
    await backend.enrol();
    final first = backend.write('a', {});
    final second = backend.write('b', {});
    expect(await Future.wait([first, second]), [true, true]);
    expect(await backend.read(), 'b');
  });
}
