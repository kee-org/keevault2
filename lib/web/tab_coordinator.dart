import 'dart:async';

import 'package:flutter/foundation.dart';

import '../logging/logger.dart';
import 'tab_lock_platform.dart';

enum TabRole { active, inactive }

/// Lets only one tab of the web app work with the vault at a time (spec 8.9). A second tab is told that the vault is open
/// elsewhere and can ask to "use here instead", which makes the first tab save, lock and let go.
///
/// Two tabs writing the same IndexedDB vault and syncing with the server would otherwise overwrite each other's changes.
class TabCoordinator {
  TabCoordinator(this._platform, {required this.yieldToOtherTab, this.takeoverTimeout = const Duration(seconds: 15)});

  final TabLockPlatform _platform;

  /// Called in the active tab when another tab asks for the vault. Must save the vault and lock it and say whether it
  /// managed to; the lock is only given up if so.
  final Future<bool> Function() yieldToOtherTab;
  final Duration takeoverTimeout;

  final ValueNotifier<TabRole> role = ValueNotifier(TabRole.active);

  TabLockHandle? _handle;
  StreamSubscription<String>? _messages;
  bool _yielding = false;

  Future<void> start() async {
    _messages = _platform.messages.listen(_onMessage);
    final handle = await _platform.tryAcquire();
    if (handle != null) {
      _become(handle);
    } else {
      role.value = TabRole.inactive;
    }
  }

  void _become(TabLockHandle handle) {
    _handle = handle;
    role.value = TabRole.active;
    unawaited(
      handle.lost.then((_) {
        if (identical(_handle, handle)) {
          _handle = null;
          role.value = TabRole.inactive;
        }
      }),
    );
  }

  Future<void> _onMessage(String message) async {
    if (message != 'takeover' || _handle == null || _yielding) return;
    _yielding = true;
    try {
      if (await yieldToOtherTab()) {
        _handle?.release();
        _handle = null;
        role.value = TabRole.inactive;
      } else {
        l.w('Could not save and lock before handing the vault to another tab. Keeping it.');
      }
    } finally {
      _yielding = false;
    }
  }

  /// This tab asks for the vault. The other tab saves and lets go; if it does not within [takeoverTimeout] it is
  /// overruled so that the user is never stuck.
  Future<void> useHere() async {
    if (role.value == TabRole.active) return;
    _platform.post('takeover');
    TabLockHandle handle;
    try {
      handle = await _platform.acquire().timeout(takeoverTimeout);
    } on TimeoutException {
      l.w('The other tab did not give up the vault in time so it is being overruled');
      handle = await _platform.acquire(steal: true);
    }
    _become(handle);
  }

  void dispose() {
    unawaited(_messages?.cancel());
    _handle?.release();
    role.dispose();
  }
}
