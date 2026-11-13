import 'dart:async';

import 'tab_lock_platform.dart';

/// Only one "tab" exists outside the browser so the lock is always ours.
TabLockPlatform createTabLockPlatform() => _AlwaysAvailable();

class _Handle implements TabLockHandle {
  @override
  void release() {}

  @override
  Future<void> get lost => Completer<void>().future;
}

class _AlwaysAvailable implements TabLockPlatform {
  @override
  Future<TabLockHandle?> tryAcquire() async => _Handle();

  @override
  Future<TabLockHandle> acquire({bool steal = false}) async => _Handle();

  @override
  void post(String message) {}

  @override
  Stream<String> get messages => const Stream<String>.empty();
}
