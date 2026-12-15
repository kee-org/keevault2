import 'dart:async';

import 'package:clock/clock.dart';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_settings_screens/flutter_settings_screens.dart';

import '../config/platform_capabilities.dart';
import '../logging/logger.dart';

/// The idle timeouts offered in the settings, in minutes. 0 means never.
const autoLockIdleMinuteOptions = [1, 2, 5, 10, 15, 30, 60, 240, 0];

/// Lets widgets that take text input count typing as activity: the on-screen keyboards of Android and iOS send no
/// key events. Set by the app while the idle auto-lock is active.
abstract final class IdleActivity {
  static void Function()? onActivity;
  static void record() => onActivity?.call();
}

/// What the user has chosen. Read each time because the settings screen can change them at any moment.
class IdleLockSettings {
  const IdleLockSettings({required this.idleTimeout, required this.lockOnOsLock, required this.lockOnHide});

  /// Null means never
  final Duration? idleTimeout;
  final bool lockOnOsLock;
  final bool lockOnHide;
}

/// Locks the vault after a period without user input, and when the OS locks or the window is hidden, if the user wants
/// that. It never decides how to lock: [lock] returns false when the vault could not be locked yet (for example
/// because a save was in progress or failed) and the attempt is repeated.
///
/// Idle time is measured on the wall clock ([now]), not by how long a timer has run: platform timers do not advance
/// while the computer is asleep, and a browser throttles them in a hidden tab, so a timer alone would keep a vault open
/// for as long again after the computer wakes. The timer only wakes this up; [wallClockCheckInterval] checks again
/// regularly so that time spent asleep is noticed soon after waking, even when no lifecycle change is reported.
class IdleLockController {
  IdleLockController({
    required this.lock,
    required this.settings,
    Stream<void>? osLockSignal,
    this.retryDelay = const Duration(seconds: 10),
    this.wallClockCheckInterval = const Duration(minutes: 1),
    DateTime Function()? now,
  }) : now = now ?? clock.now {
    _osLockSubscription = osLockSignal?.listen((_) {
      if (settings().lockOnOsLock) _lockNow('OS lock');
    });
  }

  final Future<bool> Function() lock;
  final IdleLockSettings Function() settings;
  final Duration retryDelay;
  final Duration wallClockCheckInterval;
  final DateTime Function() now;

  /// When the user last did something. Null once the vault has been locked for being idle, until the next activity.
  DateTime? _lastActivity;
  Timer? _timer;
  Timer? _wallClockCheck;
  StreamSubscription<void>? _osLockSubscription;
  bool _locking = false;
  bool _disposed = false;

  /// Call for every pointer or key event. Cheap enough to call very often.
  void recordActivity() {
    if (_disposed) return;
    _lastActivity = now();
    _arm();
  }

  /// Call when the idle timeout setting changes
  void settingsChanged() => recordActivity();

  void onLifecycleChange(AppLifecycleState state) {
    if (_disposed) return;
    if ((state == AppLifecycleState.hidden || state == AppLifecycleState.paused) && settings().lockOnHide) {
      _lockNow('window hidden');
    } else if (state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      // Coming back is not activity in itself: time spent hidden or asleep counts as idle time, which the platform
      // timers may not have counted. On iOS the app returns through hidden and inactive before resumed, so checking
      // there as well means the lock starts sooner and the vault is not left visible for longer than needed.
      _check();
    }
  }

  void _arm() {
    _timer?.cancel();
    _timer = null;
    final timeout = settings().idleTimeout;
    final last = _lastActivity;
    if (timeout == null || last == null) {
      _stopWallClockCheck();
      return;
    }
    final remaining = timeout - now().difference(last);
    if (remaining <= Duration.zero) {
      _lockNow('idle timeout');
      return;
    }
    _timer = Timer(remaining, _check);
    _wallClockCheck ??= Timer.periodic(wallClockCheckInterval, (_) => _check());
  }

  /// Locks if the idle timeout has passed on the wall clock, otherwise waits for the rest of it
  void _check() {
    if (_disposed || _locking) return;
    _arm();
  }

  void _stopWallClockCheck() {
    _wallClockCheck?.cancel();
    _wallClockCheck = null;
  }

  void _lockNow(String reason) {
    if (_disposed || _locking) return;
    _locking = true;
    _timer?.cancel();
    _timer = null;
    _stopWallClockCheck();
    unawaited(_attemptLock(reason));
  }

  Future<void> _attemptLock(String reason) async {
    try {
      l.d('Auto-lock triggered by $reason');
      final locked = await lock();
      if (locked) {
        // Nothing more to count until the user is active again
        _lastActivity = null;
      } else if (!_disposed) {
        l.i('Auto-lock deferred. Will try again in ${retryDelay.inSeconds} seconds.');
        _timer = Timer(retryDelay, () => _lockNow('retry'));
      }
    } catch (e, st) {
      l.e('Auto-lock failed unexpectedly', error: e, stackTrace: st);
      if (!_disposed) _timer = Timer(retryDelay, () => _lockNow('retry'));
    } finally {
      _locking = false;
    }
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _stopWallClockCheck();
    unawaited(_osLockSubscription?.cancel());
  }
}

/// Reads the user's choices from the app settings
IdleLockSettings idleLockSettingsFromAppSettings() {
  final minutes = Settings.getValue<int>('autoLockIdleMinutes') ?? 15;
  return IdleLockSettings(
    idleTimeout: minutes <= 0 ? null : Duration(minutes: minutes),
    lockOnOsLock: Settings.getValue<bool>('autoLockOnOsLock') ?? true,
    // Only offered where the window or tab can be hidden: a stored value must never turn it on elsewhere
    lockOnHide: PlatformCapabilities.current.supportsLockOnHide && (Settings.getValue<bool>('autoLockOnHide') ?? false),
  );
}
