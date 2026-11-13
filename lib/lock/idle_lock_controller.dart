import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_settings_screens/flutter_settings_screens.dart';

import '../logging/logger.dart';

/// The idle timeouts offered in the settings, in minutes. 0 means never.
const autoLockIdleMinuteOptions = [1, 2, 5, 10, 15, 30, 60, 240, 0];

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
class IdleLockController {
  IdleLockController({
    required this.lock,
    required this.settings,
    Stream<void>? osLockSignal,
    this.retryDelay = const Duration(seconds: 10),
  }) {
    _osLockSubscription = osLockSignal?.listen((_) {
      if (settings().lockOnOsLock) _lockNow('OS lock');
    });
  }

  final Future<bool> Function() lock;
  final IdleLockSettings Function() settings;
  final Duration retryDelay;

  Timer? _timer;
  StreamSubscription<void>? _osLockSubscription;
  bool _locking = false;
  bool _disposed = false;

  /// Call for every pointer or key event. Cheap enough to call very often.
  void recordActivity() {
    if (_disposed) return;
    _arm(settings().idleTimeout);
  }

  /// Call when the idle timeout setting changes
  void settingsChanged() => recordActivity();

  void onLifecycleChange(AppLifecycleState state) {
    if (_disposed) return;
    if ((state == AppLifecycleState.hidden || state == AppLifecycleState.paused) && settings().lockOnHide) {
      _lockNow('window hidden');
    } else if (state == AppLifecycleState.resumed) {
      // Time spent hidden or asleep counts as idle time, which the platform timers may not have counted
      recordActivity();
    }
  }

  void _arm(Duration? timeout) {
    _timer?.cancel();
    _timer = null;
    if (timeout == null) return;
    _timer = Timer(timeout, () => _lockNow('idle timeout'));
  }

  void _lockNow(String reason) {
    if (_disposed || _locking) return;
    _locking = true;
    _timer?.cancel();
    _timer = null;
    unawaited(_attemptLock(reason));
  }

  Future<void> _attemptLock(String reason) async {
    try {
      l.d('Auto-lock triggered by $reason');
      final locked = await lock();
      if (!locked && !_disposed) {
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
    unawaited(_osLockSubscription?.cancel());
  }
}

/// Reads the user's choices from the app settings
IdleLockSettings idleLockSettingsFromAppSettings() {
  final minutes = Settings.getValue<int>('autoLockIdleMinutes') ?? 15;
  return IdleLockSettings(
    idleTimeout: minutes <= 0 ? null : Duration(minutes: minutes),
    lockOnOsLock: Settings.getValue<bool>('autoLockOnOsLock') ?? true,
    lockOnHide: Settings.getValue<bool>('autoLockOnHide') ?? false,
  );
}
