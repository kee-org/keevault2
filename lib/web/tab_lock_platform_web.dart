import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'tab_lock_platform.dart';

TabLockPlatform createTabLockPlatform() => _WebTabLockPlatform();

const _lockName = 'keevault-active-tab';

class _WebHandle implements TabLockHandle {
  _WebHandle(this._release, this.lost);

  final Completer<void> _release;

  @override
  final Future<void> lost;

  @override
  void release() {
    if (!_release.isCompleted) _release.complete();
  }
}

class _WebTabLockPlatform implements TabLockPlatform {
  web.BroadcastChannel? _channel;

  Future<TabLockHandle?> _request({required bool ifAvailable, required bool steal}) {
    final granted = Completer<TabLockHandle?>();
    final release = Completer<void>();
    final lost = Completer<void>();
    final callback = ((JSAny? lock) {
      if (lock == null) {
        granted.complete(null);
        return null;
      }
      granted.complete(_WebHandle(release, lost.future));
      // Holding the lock means not settling this promise until we are done with it
      return release.future.then((_) => null).toJS;
    }).toJS;
    final options = web.LockOptions(ifAvailable: ifAvailable, steal: steal);
    unawaited(
      web.window.navigator.locks
          .request(_lockName, options, callback)
          .toDart
          .then(
            (_) {
              if (!lost.isCompleted) lost.complete();
            },
            onError: (Object _) {
              // Taken from us by another tab that asked to steal it
              if (!lost.isCompleted) lost.complete();
              if (!granted.isCompleted) granted.complete(null);
            },
          ),
    );
    return granted.future;
  }

  @override
  Future<TabLockHandle?> tryAcquire() => _request(ifAvailable: true, steal: false);

  @override
  Future<TabLockHandle> acquire({bool steal = false}) async {
    final handle = await _request(ifAvailable: false, steal: steal);
    return handle!;
  }

  web.BroadcastChannel get _bc => _channel ??= web.BroadcastChannel('keevault');

  @override
  void post(String message) => _bc.postMessage(message.toJS);

  @override
  Stream<String> get messages {
    final controller = StreamController<String>.broadcast();
    _bc.onmessage = ((web.MessageEvent event) {
      final data = event.data;
      if (data.isA<JSString>()) controller.add((data as JSString).toDart);
    }).toJS;
    return controller.stream;
  }
}
