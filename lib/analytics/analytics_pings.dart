import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:matomo_tracker/matomo_tracker.dart';

import '../logging/logger.dart';

/// Turns matomo_tracker's pings (sent every 30 seconds to measure how long the last page was looked at) on only while
/// the vault is open and the app can be seen. A locked or hidden app is not being used, and pings that cannot be sent
/// would only pile up. Actions that are tracked meanwhile are still sent.
class AnalyticsPingGate {
  AnalyticsPingGate({void Function()? start, void Function()? stop})
    : _start = start ?? _resumeMatomo,
      _stop = stop ?? _stopMatomoPings;

  final void Function() _start;
  final void Function() _stop;

  bool _vaultOpen = false;
  bool _visible = true;
  bool? _active;

  set vaultOpen(bool value) {
    _vaultOpen = value;
    _apply();
  }

  void onLifecycleChange(AppLifecycleState state) {
    _visible = state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;
    _apply();
  }

  void _apply() {
    final active = _vaultOpen && _visible;
    if (active == _active) return;
    _active = active;
    try {
      active ? _start() : _stop();
    } catch (e) {
      // Analytics were not initialised (an ad blocker, or offline at startup)
      l.t('Analytics pings could not be ${active ? 'started' : 'stopped'}: ${e.runtimeType}');
    }
  }

  /// Restarts the ping timer, and the send timer if it had stopped
  static void _resumeMatomo() => MatomoTracker.instance.resume();

  /// Only the pings: the queue keeps being sent, so actions tracked while locked are not held back. matomo_tracker's
  /// own pause() would stop sending too, and has no other way to stop only the pings.
  // ignore: invalid_use_of_visible_for_testing_member
  static void _stopMatomoPings() => MatomoTracker.instance.pingTimer?.cancel();
}
