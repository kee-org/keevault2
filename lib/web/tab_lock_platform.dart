import 'dart:async';

import 'tab_lock_platform_stub.dart' if (dart.library.js_interop) 'tab_lock_platform_web.dart' as impl;

/// A cross-tab lock that is held until [release] or until it is taken away
abstract class TabLockHandle {
  void release();

  /// Completes when the lock was taken from us by another tab (or released)
  Future<void> get lost;
}

/// What [TabCoordinator] needs from the browser: the Web Locks API and a BroadcastChannel. A fake in tests.
abstract class TabLockPlatform {
  /// The lock if no other tab holds it, otherwise null
  Future<TabLockHandle?> tryAcquire();

  /// Waits for the lock; with [steal] takes it from the current holder at once
  Future<TabLockHandle> acquire({bool steal = false});

  void post(String message);
  Stream<String> get messages;

  factory TabLockPlatform() => impl.createTabLockPlatform();
}
