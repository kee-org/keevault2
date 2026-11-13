import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../../logging/logger.dart';
import 'heartbeat_timer.dart';

@JS('kvBuildBase')
external JSString? get _kvBuildBase;

/// The worker is resolved against the running build's directory (`window.kvBuildBase`, set by web/flutter_bootstrap.js),
/// never against `<base href>`. See web/kprpc/heartbeat_worker.js.
Stream<void> createHeartbeat() => _WorkerHeartbeat().stream;

class _WorkerHeartbeat {
  late final StreamController<void> _controller = StreamController<void>.broadcast(onListen: _start, onCancel: _stop);
  web.Worker? _worker;
  StreamSubscription<void>? _timer;

  Stream<void> get stream => _controller.stream;

  void _start() {
    if (_startWorker()) return;
    _startTimer();
  }

  bool _startWorker() {
    final base = _kvBuildBase;
    if (base == null) return false;
    try {
      final url = Uri.parse(base.toDart).resolve('kprpc/heartbeat_worker.js').toString();
      final worker = web.Worker(url.toJS);
      worker.onmessage = ((web.MessageEvent _) => _tick()).toJS;
      worker.onerror = ((web.Event event) {
        event.preventDefault();
        l.w('Heartbeat worker failed; using a timer');
        _stopWorker();
        if (_controller.hasListener) _startTimer();
      }).toJS;
      worker.postMessage({'type': 'start', 'intervalMs': kprpcHeartbeatInterval.inMilliseconds}.jsify());
      _worker = worker;
      return true;
    } catch (e) {
      l.w('Heartbeat worker could not start (${e.runtimeType}); using a timer');
      return false;
    }
  }

  void _tick() {
    if (_controller.hasListener) _controller.add(null);
  }

  void _startTimer() {
    _timer ??= timerHeartbeat().listen((_) => _tick());
  }

  void _stopWorker() {
    final worker = _worker;
    _worker = null;
    if (worker == null) return;
    worker.postMessage({'type': 'stop'}.jsify());
    worker.terminate();
  }

  void _stop() {
    _stopWorker();
    unawaited(_timer?.cancel());
    _timer = null;
  }
}
