import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/lock/idle_lock_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  IdleLockSettings settings = const IdleLockSettings(
    idleTimeout: Duration(minutes: 15),
    lockOnOsLock: true,
    lockOnHide: false,
  );
  late int lockCalls;
  late List<bool> results;
  late StreamController<void> osLock;
  late IdleLockController controller;

  setUp(() {
    settings = const IdleLockSettings(idleTimeout: Duration(minutes: 15), lockOnOsLock: true, lockOnHide: false);
    lockCalls = 0;
    results = [true];
    osLock = StreamController<void>.broadcast();
  });
  tearDown(() {
    controller.dispose();
    unawaited(osLock.close());
  });

  IdleLockController create() => controller = IdleLockController(
    lock: () async {
      final result = results.length > lockCalls ? results[lockCalls] : results.last;
      lockCalls++;
      return result;
    },
    settings: () => settings,
    osLockSignal: osLock.stream,
    retryDelay: const Duration(seconds: 10),
  );

  test('locks after the idle timeout', () {
    fakeAsync((async) {
      create().recordActivity();
      async.elapse(const Duration(minutes: 14, seconds: 59));
      expect(lockCalls, 0);
      async.elapse(const Duration(seconds: 2));
      expect(lockCalls, 1);
    });
  });

  test('activity restarts the countdown', () {
    fakeAsync((async) {
      create().recordActivity();
      async.elapse(const Duration(minutes: 10));
      controller.recordActivity();
      async.elapse(const Duration(minutes: 10));
      expect(lockCalls, 0);
      async.elapse(const Duration(minutes: 6));
      expect(lockCalls, 1);
    });
  });

  test('never locks when the timeout is Never', () {
    settings = const IdleLockSettings(idleTimeout: null, lockOnOsLock: true, lockOnHide: false);
    fakeAsync((async) {
      create().recordActivity();
      async.elapse(const Duration(days: 2));
      expect(lockCalls, 0);
    });
  });

  test('a changed setting applies from the next activity', () {
    fakeAsync((async) {
      create().recordActivity();
      settings = const IdleLockSettings(idleTimeout: Duration(minutes: 1), lockOnOsLock: true, lockOnHide: false);
      controller.settingsChanged();
      async.elapse(const Duration(minutes: 1, seconds: 1));
      expect(lockCalls, 1);
    });
  });

  test('a lock that could not complete is retried until it does', () {
    results = [false, false, true];
    fakeAsync((async) {
      create().recordActivity();
      async.elapse(const Duration(minutes: 15, seconds: 1));
      expect(lockCalls, 1);
      async.elapse(const Duration(seconds: 10));
      expect(lockCalls, 2);
      async.elapse(const Duration(seconds: 10));
      expect(lockCalls, 3);
      async.elapse(const Duration(minutes: 5));
      expect(lockCalls, 3);
    });
  });

  test('activity while a retry is pending cancels it and restarts the idle countdown', () {
    results = [false, true];
    fakeAsync((async) {
      create().recordActivity();
      async.elapse(const Duration(minutes: 15, seconds: 1));
      expect(lockCalls, 1);
      controller.recordActivity();
      async.elapse(const Duration(minutes: 14));
      expect(lockCalls, 1);
      async.elapse(const Duration(minutes: 2));
      expect(lockCalls, 2);
    });
  });

  test('an exception while locking is retried', () {
    var calls = 0;
    fakeAsync((async) {
      controller = IdleLockController(
        lock: () async {
          calls++;
          if (calls == 1) throw Exception('boom');
          return true;
        },
        settings: () => settings,
        retryDelay: const Duration(seconds: 10),
      );
      controller.recordActivity();
      async.elapse(const Duration(minutes: 15, seconds: 1));
      expect(calls, 1);
      async.elapse(const Duration(seconds: 11));
      expect(calls, 2);
    });
  });

  group('time asleep', () {
    // Platform timers stop while the computer sleeps, the wall clock does not. [sleep] moves only the wall clock.
    late Duration slept;
    late FakeAsync fake;
    DateTime wallClock() => fake.getClock(DateTime(2026, 12, 12, 19)).now().add(slept);
    void sleep(Duration d) => slept += d;

    IdleLockController createWithWallClock() => controller = IdleLockController(
      lock: () async {
        lockCalls++;
        return true;
      },
      settings: () => settings,
      now: wallClock,
    );

    setUp(() => slept = Duration.zero);

    test('time asleep counts as idle time and the lock follows soon after waking', () {
      settings = const IdleLockSettings(idleTimeout: Duration(hours: 4), lockOnOsLock: true, lockOnHide: false);
      fakeAsync((async) {
        fake = async;
        createWithWallClock().recordActivity();
        async.elapse(const Duration(minutes: 20));
        sleep(const Duration(hours: 13));
        expect(lockCalls, 0);
        async.elapse(const Duration(minutes: 1));
        expect(lockCalls, 1);
        async.elapse(const Duration(hours: 5));
        expect(lockCalls, 1, reason: 'nothing more to lock until the user is active again');
      });
    });

    test('resuming after the timeout has passed locks at once', () {
      fakeAsync((async) {
        fake = async;
        createWithWallClock().recordActivity();
        sleep(const Duration(hours: 1));
        controller.onLifecycleChange(AppLifecycleState.resumed);
        async.flushMicrotasks();
        expect(lockCalls, 1);
      });
    });

    test('coming back to inactive or hidden after the timeout has passed locks at once', () {
      for (final state in [AppLifecycleState.inactive, AppLifecycleState.hidden]) {
        lockCalls = 0;
        fakeAsync((async) {
          fake = async;
          createWithWallClock().recordActivity();
          sleep(const Duration(hours: 1));
          controller.onLifecycleChange(state);
          async.flushMicrotasks();
          expect(lockCalls, 1, reason: '$state');
          controller.dispose();
        });
        slept = Duration.zero;
      }
    });

    test('inactive before the timeout does not lock', () {
      fakeAsync((async) {
        fake = async;
        createWithWallClock().recordActivity();
        sleep(const Duration(minutes: 10));
        controller.onLifecycleChange(AppLifecycleState.inactive);
        async.flushMicrotasks();
        expect(lockCalls, 0);
        async.elapse(const Duration(minutes: 5, seconds: 1));
        expect(lockCalls, 1);
      });
    });

    test('resuming before the timeout does not restart the countdown', () {
      fakeAsync((async) {
        fake = async;
        createWithWallClock().recordActivity();
        sleep(const Duration(minutes: 10));
        controller.onLifecycleChange(AppLifecycleState.resumed);
        async.elapse(const Duration(minutes: 4, seconds: 59));
        expect(lockCalls, 0);
        async.elapse(const Duration(seconds: 2));
        expect(lockCalls, 1);
      });
    });
  });

  test('the OS locking triggers a lock immediately when enabled', () {
    fakeAsync((async) {
      create();
      osLock.add(null);
      async.flushMicrotasks();
      expect(lockCalls, 1);
    });
  });

  test('the OS locking is ignored when disabled', () {
    settings = const IdleLockSettings(idleTimeout: null, lockOnOsLock: false, lockOnHide: false);
    fakeAsync((async) {
      create();
      osLock.add(null);
      async.flushMicrotasks();
      expect(lockCalls, 0);
    });
  });

  test('hiding the window locks only when enabled; losing focus never does', () {
    fakeAsync((async) {
      create();
      controller.onLifecycleChange(AppLifecycleState.hidden);
      controller.onLifecycleChange(AppLifecycleState.inactive);
      async.flushMicrotasks();
      expect(lockCalls, 0);
      settings = const IdleLockSettings(idleTimeout: null, lockOnOsLock: true, lockOnHide: true);
      controller.onLifecycleChange(AppLifecycleState.inactive);
      async.flushMicrotasks();
      expect(lockCalls, 0);
      controller.onLifecycleChange(AppLifecycleState.hidden);
      async.flushMicrotasks();
      expect(lockCalls, 1);
    });
  });

  group('settings', () {
    final original = PlatformCapabilities.current;
    tearDown(() => PlatformCapabilities.current = original);

    Future<void> storeLockOnHide() async {
      SharedPreferences.setMockInitialValues({});
      await Settings.init(cacheProvider: SharePreferenceCache());
      await Settings.setValue<bool>('autoLockOnHide', true);
    }

    test('a stored lock-on-hide is ignored where the window cannot be hidden (Android)', () async {
      await storeLockOnHide();
      PlatformCapabilities.current = PlatformCapabilities.forPlatform(isAndroid: true);
      expect(idleLockSettingsFromAppSettings().lockOnHide, isFalse);
    });

    test('a stored lock-on-hide is used where the window can be hidden (web)', () async {
      await storeLockOnHide();
      PlatformCapabilities.current = PlatformCapabilities.forPlatform(isWeb: true);
      expect(idleLockSettingsFromAppSettings().lockOnHide, isTrue);
    });
  });

  test('no further locks after dispose', () {
    fakeAsync((async) {
      create().recordActivity();
      controller.dispose();
      async.elapse(const Duration(hours: 1));
      expect(lockCalls, 0);
    });
  });
}
