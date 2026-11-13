import 'dart:async';

import 'package:flutter/services.dart';

import '../config/platform.dart';
import '../logging/logger.dart';
import 'os_lock_signal_linux.dart';

const _channel = EventChannel('com.keevault.keevault/os_lock');

Stream<void> osLockSignal() {
  if (KeeVaultPlatform.isWindows || KeeVaultPlatform.isMacOS) {
    // The native side sends an event whenever the session or screen is locked
    return _channel.receiveBroadcastStream().handleError((Object e) => l.w('OS lock channel error: $e'));
  }
  if (KeeVaultPlatform.isLinux) {
    return linuxOsLockSignal();
  }
  return const Stream<void>.empty();
}
