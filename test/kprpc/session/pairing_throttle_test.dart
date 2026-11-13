import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kprpc/session/pairing_throttle.dart';

// Mirrors the PairingThrottle cases of KeePassRPCTest/PairingThrottleTests.cs. The cases that go through the
// connection class are in secure_session_test.dart.

class _FakeClock {
  DateTime now = DateTime.utc(2024, 1, 1, 12);

  DateTime read() => now;

  void advance(Duration by) => now = now.add(by);

  void advanceSeconds(num seconds) =>
      advance(Duration(microseconds: (seconds * Duration.microsecondsPerSecond).round()));
}

const int _free = KprpcPairingThrottle.defaultFreeAttempts;

KprpcPairingThrottle _make(_FakeClock clock) => KprpcPairingThrottle(now: clock.read);

void _expectAllowed(KprpcPairingThrottle throttle, String why) {
  expect(throttle.tryBeginAttempt(), isNull, reason: why);
}

void _expectRejected(KprpcPairingThrottle throttle, double expectedSeconds, String why) {
  final retryAfter = throttle.tryBeginAttempt();
  expect(retryAfter, isNotNull, reason: why);
  expect(retryAfter!.inMicroseconds / Duration.microsecondsPerSecond, closeTo(expectedSeconds, 0.001), reason: why);
}

KprpcPairingThrottle _exhausted(_FakeClock clock) {
  final throttle = _make(clock);
  for (var i = 0; i < _free; i++) {
    _expectAllowed(throttle, 'free attempt');
  }
  return throttle;
}

void main() {
  test('the defaults are as designed', () {
    expect(KprpcPairingThrottle.defaultFreeAttempts, 5);
    expect(KprpcPairingThrottle.defaultInitialCooldown, const Duration(seconds: 30));
    expect(KprpcPairingThrottle.defaultMaxCooldown, const Duration(minutes: 15));
    expect(KprpcPairingThrottle.defaultQuietReset, const Duration(hours: 1));
  });

  test('the first five attempts are allowed immediately', () {
    final throttle = _make(_FakeClock());
    for (var i = 1; i <= 5; i++) {
      _expectAllowed(throttle, 'attempt $i');
    }
  });

  test('the attempt after the free allowance is rejected with thirty seconds', () {
    final throttle = _exhausted(_FakeClock());
    _expectRejected(throttle, 30, 'first attempt beyond the free allowance');
  });

  test('retryAfter shrinks as time passes, and an attempt is allowed after thirty seconds', () {
    final clock = _FakeClock();
    final throttle = _exhausted(clock);

    clock.advanceSeconds(10);
    _expectRejected(throttle, 20, 'after 10s');
    clock.advanceSeconds(19.5);
    _expectRejected(throttle, 0.5, 'after 29.5s');
    clock.advanceSeconds(0.5);
    _expectAllowed(throttle, 'after 30s');
  });

  test('the cool-down doubles for each further allowed attempt', () {
    final clock = _FakeClock();
    final throttle = _exhausted(clock);

    for (final cooldown in [30, 60, 120, 240, 480]) {
      clock.advanceSeconds(cooldown - 1);
      _expectRejected(throttle, 1, '1s short of $cooldown');
      clock.advanceSeconds(1);
      _expectAllowed(throttle, 'after $cooldown');
    }
  });

  test('the cool-down is capped at fifteen minutes, and stays capped', () {
    final clock = _FakeClock();
    final throttle = _exhausted(clock);
    for (final cooldown in [30, 60, 120, 240, 480]) {
      clock.advanceSeconds(cooldown);
      _expectAllowed(throttle, 'ramp up');
    }

    // The next would be 960 s: capped at 900.
    _expectRejected(throttle, 900, 'capped');
    clock.advanceSeconds(900);
    _expectAllowed(throttle, 'after the cap');
    // It stays capped, and nothing overflows after very many attempts. The quiet reset (1 h) is never reached here
    // because an attempt is made every 15 minutes.
    for (var i = 0; i < 100; i++) {
      _expectRejected(throttle, 900, 'still capped $i');
      clock.advanceSeconds(900);
      _expectAllowed(throttle, 'after the cap again $i');
    }
  });

  test('rejected attempts do not extend the cool-down or count', () {
    final clock = _FakeClock();
    final throttle = _exhausted(clock);

    // An attacker hammering the door every 5 s for 25 s.
    for (var i = 0; i < 5; i++) {
      clock.advanceSeconds(5);
      expect(throttle.tryBeginAttempt(), isNotNull);
    }
    clock.advanceSeconds(5); // 30 s since the last allowed attempt
    _expectAllowed(throttle, 'the real user gets in on time');
    // The cool-down for the next is 60 s, not more: the rejections were not counted.
    _expectRejected(throttle, 60, 'next cool-down');
  });

  test('recordSuccess resets everything', () {
    final clock = _FakeClock();
    final throttle = _exhausted(clock);
    _expectRejected(throttle, 30, 'throttled');

    throttle.recordSuccess();

    for (var i = 0; i < _free; i++) {
      _expectAllowed(throttle, 'free again after success $i');
    }
    _expectRejected(throttle, 30, 'back to the first cool-down');
  });

  test('a quiet period resets the count', () {
    final clock = _FakeClock();
    final throttle = _exhausted(clock);
    clock.advanceSeconds(30);
    _expectAllowed(throttle, 'first beyond the allowance'); // the next cool-down would be 60 s

    clock.advance(KprpcPairingThrottle.defaultQuietReset - const Duration(seconds: 1));
    // Not quiet for long enough for a reset, but the cool-down is long over.
    _expectAllowed(throttle, 'second beyond the allowance'); // the next cool-down is 120 s
    _expectRejected(throttle, 120, 'no reset yet');

    clock.advance(KprpcPairingThrottle.defaultQuietReset);
    for (var i = 0; i < _free; i++) {
      _expectAllowed(throttle, 'free again after the quiet period $i');
    }
    _expectRejected(throttle, 30, 'fresh count');
  });

  test('rejected attempts do not delay the quiet reset', () {
    final clock = _FakeClock();
    final throttle = _exhausted(clock);

    // A rejected attempt at 20 s must not count as activity.
    clock.advanceSeconds(20);
    expect(throttle.tryBeginAttempt(), isNotNull);
    clock.advance(KprpcPairingThrottle.defaultQuietReset - const Duration(seconds: 21));
    // An allowed attempt at 59m59s (the cool-down is over); the count becomes free + 1.
    _expectAllowed(throttle, 'allowed');
    clock.advance(KprpcPairingThrottle.defaultQuietReset);
    for (var i = 0; i < _free; i++) {
      _expectAllowed(throttle, 'reset happened, free attempt $i');
    }
    _expectRejected(throttle, 30, 'the count was reset to 0 then used up again');
  });

  test('a clock that moves backwards never gives more than the cool-down', () {
    final clock = _FakeClock();
    final throttle = _exhausted(clock);

    clock.advanceSeconds(-3600);

    _expectRejected(throttle, 30, 'clamped');
  });

  test('the parameters can be injected', () {
    final clock = _FakeClock();
    final throttle = KprpcPairingThrottle(
      now: clock.read,
      freeAttempts: 1,
      initialCooldown: const Duration(seconds: 2),
      maxCooldown: const Duration(seconds: 5),
      quietReset: const Duration(seconds: 100),
    );
    _expectAllowed(throttle, 'the one free attempt');
    _expectRejected(throttle, 2, 'initial cool-down');
    clock.advanceSeconds(2);
    _expectAllowed(throttle, 'after 2 s');
    _expectRejected(throttle, 4, 'doubled');
    clock.advanceSeconds(4);
    _expectAllowed(throttle, 'after 4 s');
    _expectRejected(throttle, 5, 'capped at the maximum');
    clock.advanceSeconds(100);
    _expectAllowed(throttle, 'quiet reset: free again');
    _expectRejected(throttle, 2, 'fresh count');
  });

  test('the system clock default works', () {
    final throttle = KprpcPairingThrottle();
    for (var i = 0; i < _free; i++) {
      _expectAllowed(throttle, 'free attempt');
    }
    final retryAfter = throttle.tryBeginAttempt();
    expect(retryAfter, isNotNull);
    expect(retryAfter!.inMilliseconds, greaterThan(29000));
    expect(retryAfter, lessThanOrEqualTo(const Duration(seconds: 30)));
  });
}
