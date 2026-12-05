import 'logger.dart';

/// Times the stages of one operation and logs them on one line, prefixed `[perf]` so that they can be found in a
/// shared log. Only stage names, durations and sizes are logged, never vault content.
class PerfTrace {
  PerfTrace(this.name);

  final String name;
  final Stopwatch _stopwatch = Stopwatch()..start();
  final List<String> _parts = [];
  int _lastMark = 0;
  bool _finished = false;

  /// Records the time since the previous mark (or the start) as [stage]
  void mark(String stage) {
    final now = _stopwatch.elapsedMilliseconds;
    _parts.add('$stage ${now - _lastMark}ms');
    _lastMark = now;
  }

  /// Records a value that is not a duration, such as a size in bytes
  void note(String what, Object value) => _parts.add('$what $value');

  int get elapsedMilliseconds => _stopwatch.elapsedMilliseconds;

  /// Logs the total and every stage. Only the first call logs.
  void finish([String? outcome]) {
    if (_finished) return;
    _finished = true;
    final suffix = outcome == null ? '' : ' ($outcome)';
    final stages = _parts.isEmpty ? '' : ': ${_parts.join(', ')}';
    l.i('[perf] $name$suffix in ${_stopwatch.elapsedMilliseconds}ms$stages');
  }
}
