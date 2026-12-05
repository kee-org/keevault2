import 'dart:async';

import '../logging/logger.dart';

/// Runs the operations that read or replace the open vault file (save, upload, refresh, merges) one at a time, in the
/// order they were asked for.
///
/// Each of them takes the open vault file from the state, awaits storage, the network or decryption, and then emits a
/// new one. Two of them overlapping means that the second works on a copy that the first is about to replace, so
/// whichever finishes last can put back an older vault, upload old bytes or merge into a stale merge target. That is
/// much more likely on the web, where a local save takes seconds rather than milliseconds.
///
/// An operation that is run from inside another one (in the zone of the running task) runs straight away instead of
/// waiting for itself, which would never finish.
class VaultSyncQueue {
  Future<void> _tail = Future<void>.value();
  int _queued = 0;
  Object? _activeToken;
  String? _activeName;

  static final Object _zoneKey = Object();

  /// Whether an operation is running or waiting to run
  bool get isBusy => _queued > 0;

  /// The name of the running operation, for logs
  String? get activeName => _activeName;

  /// Whether the caller is running inside the operation that is running now
  bool get isInsideActiveTask => _activeToken != null && identical(Zone.current[_zoneKey], _activeToken);

  /// Runs [task] once every operation queued before it has finished, and completes with its result or error. A failed
  /// operation does not stop the ones after it.
  Future<T> run<T>(String name, Future<T> Function() task) {
    if (isInsideActiveTask) {
      l.w('Vault operation "$name" was started from inside "$_activeName" so runs now rather than in turn');
      return task();
    }
    // With nothing running or waiting, the task starts at once (synchronously, as a direct call would) rather than
    // after a turn of the event loop
    final idle = _queued == 0;
    _queued++;
    final previous = _tail;
    final done = Completer<void>();
    _tail = done.future;
    Future<T> body() async {
      if (!idle) await previous;
      final token = Object();
      _activeToken = token;
      _activeName = name;
      try {
        return await runZoned(task, zoneValues: {_zoneKey: token});
      } finally {
        _activeToken = null;
        _activeName = null;
        _queued--;
        done.complete();
      }
    }

    return body();
  }
}
