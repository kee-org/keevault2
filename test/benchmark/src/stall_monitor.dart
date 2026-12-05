import 'dart:async';

/// Measures the longest time that the event loop could not run a timer while an operation ran: on the web (and in the
/// app's UI isolate everywhere) that is the longest the app could not draw a frame or react to input. A smooth app
/// needs this under about 16 ms; anything over a few hundred feels frozen.
///
/// Browsers do not run timers more often than every 4 ms or so, which is the smallest value this can report there.
class StallMonitor {
  final Stopwatch _stopwatch = Stopwatch();
  Timer? _timer;
  int _lastTick = 0;
  int _longest = 0;

  void start() {
    _stopwatch
      ..reset()
      ..start();
    _lastTick = 0;
    _longest = 0;
    _timer = Timer.periodic(const Duration(milliseconds: 1), (_) => _tick());
  }

  void _tick() {
    final now = _stopwatch.elapsedMilliseconds;
    if (now - _lastTick > _longest) _longest = now - _lastTick;
    _lastTick = now;
  }

  /// Stops and returns the longest stall in milliseconds
  int stop() {
    _timer?.cancel();
    _timer = null;
    _tick();
    _stopwatch.stop();
    return _longest;
  }
}
