// Port of KeePassRPCTest/RequestReplayCacheTests.cs (plan 14.3 item 2): first use accepted, a repeat refused until the
// ten minutes have passed, the bound of 512 with the oldest dropped, and null or empty ids never recorded.
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kprpc/passkeys/request_replay_cache.dart';

void main() {
  final t0 = DateTime.utc(2026, 12, 7, 12);

  test('the defaults match the plan: 512 ids for 10 minutes', () {
    final cache = RequestReplayCache();
    expect(cache.maxEntries, 512);
    expect(cache.lifetime, const Duration(minutes: 10));
    expect(RequestReplayCache.defaultMaxEntries, 512);
    expect(RequestReplayCache.defaultLifetime, const Duration(minutes: 10));
  });

  test('FirstUseIsAcceptedAndRepeatIsAReplay (plan 14.3 item 2, PASSKEY_REPLAY)', () {
    final cache = RequestReplayCache();
    expect(cache.tryRecord('id-1', t0), isTrue);
    expect(cache.tryRecord('id-1', t0.add(const Duration(seconds: 1))), isFalse);
  });

  test('DifferentIdsDoNotCollide', () {
    final cache = RequestReplayCache();
    expect(cache.tryRecord('a', t0), isTrue);
    expect(cache.tryRecord('b', t0), isTrue);
    expect(cache.count, 2);
  });

  test('an id is unseen again once its lifetime has elapsed', () {
    final cache = RequestReplayCache();
    expect(cache.tryRecord('id', t0), isTrue);
    expect(cache.tryRecord('id', t0.add(const Duration(minutes: 9, seconds: 59))), isFalse);
    expect(cache.tryRecord('id', t0.add(const Duration(minutes: 10))), isTrue);
  });

  test('expired ids are pruned, so the count falls back', () {
    final cache = RequestReplayCache();
    cache.tryRecord('old', t0);
    cache.tryRecord('newer', t0.add(const Duration(minutes: 5)));
    expect(cache.count, 2);
    // Recording at 10 minutes prunes "old" only.
    cache.tryRecord('now', t0.add(const Duration(minutes: 10)));
    expect(cache.count, 2);
    expect(cache.tryRecord('newer', t0.add(const Duration(minutes: 10))), isFalse);
  });

  test('the bound drops the oldest id when full', () {
    final cache = RequestReplayCache(maxEntries: 3, lifetime: const Duration(hours: 1));
    cache.tryRecord('a', t0);
    cache.tryRecord('b', t0);
    cache.tryRecord('c', t0);
    cache.tryRecord('d', t0);
    expect(cache.count, 3);
    expect(cache.tryRecord('a', t0), isTrue, reason: 'the oldest was dropped, so it is new again');
    expect(cache.tryRecord('d', t0), isFalse, reason: 'the newest is still held');
  });

  test('the bound holds under many inserts (512 ids, then 1,000 more)', () {
    final cache = RequestReplayCache();
    for (var i = 0; i < 512 + 1000; i++) {
      expect(cache.tryRecord('id-$i', t0), isTrue);
      expect(cache.count, lessThanOrEqualTo(512));
    }
    expect(cache.count, 512);
    expect(cache.tryRecord('id-${512 + 999}', t0), isFalse);
    expect(cache.tryRecord('id-0', t0), isTrue);
  });

  test('a null or empty id is never recorded and is refused', () {
    final cache = RequestReplayCache();
    expect(cache.tryRecord(null, t0), isFalse);
    expect(cache.tryRecord('', t0), isFalse);
    expect(cache.count, 0);
  });

  test('the constructor rejects bad bounds', () {
    expect(() => RequestReplayCache(maxEntries: 0), throwsArgumentError);
    expect(() => RequestReplayCache(lifetime: Duration.zero), throwsArgumentError);
  });
}
