import 'dart:async';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:keevault/logging/logger.dart';

import 'config/platform.dart';
import 'config/platform_capabilities.dart';
import 'web/page_focus.dart';

/// The settings key for how long a copied secret stays on the clipboard, in seconds.
const clipboardClearSecondsSettingKey = 'clipboardClearSeconds';

/// The delay used when the user has not chosen one.
const defaultClipboardClearSeconds = 60;

/// The delays offered in the settings, in seconds. 0 means never clear automatically.
const clipboardClearSecondsOptions = [0, 10, 20, 30, 60, 120, 300];

/// Where text actually goes. Replaced in tests.
abstract class ClipboardBackend {
  Future<String?> readText();
  Future<void> writeText(String text);

  /// Copies text in a way that asks the OS not to record it in clipboard history, sync it to other devices or show it
  /// in previews. Returns true if the OS itself told the user about the copy (so the app should not).
  ///
  /// [expireAfter] asks the OS to remove the item after that time, where the OS supports it (iOS). Null or zero means
  /// never. Other platforms ignore it.
  Future<bool> writeSensitive(String text, {Duration? expireAfter});

  /// True when the OS removes the item itself after the `expireAfter` given to [writeSensitive], so the app needs no
  /// timer of its own for it.
  bool get expiresNatively;

  /// Clears the clipboard only if nothing has been copied since our last [writeSensitive], without reading it. Returns
  /// null where the platform cannot tell that without reading the clipboard.
  Future<bool?> clearIfUnchanged();

  /// Empties the clipboard without it looking to the user like something was copied (Android 13 and later show a
  /// "Copied" overlay whenever an app writes to the clipboard, including when it writes nothing).
  Future<void> clear();
}

class PlatformClipboardBackend implements ClipboardBackend {
  static const _channel = MethodChannel('com.keevault.keevault/secure_clipboard');

  @override
  Future<String?> readText() async => (await Clipboard.getData(Clipboard.kTextPlain))?.text;

  @override
  Future<void> writeText(String text) => Clipboard.setData(ClipboardData(text: text));

  @override
  Future<bool> writeSensitive(String text, {Duration? expireAfter}) async {
    // Plain web pages have no way to mark clipboard data as sensitive
    if (KeeVaultPlatform.isWeb) {
      await writeText(text);
      return false;
    }
    try {
      return await _channel.invokeMethod('copySensitive', {
            'text': text,
            'expireAfterSeconds': expireAfter?.inSeconds ?? 0,
          }) ??
          false;
    } catch (e) {
      // Fallback to standard clipboard if platform call fails
      await writeText(text);
      return false;
    }
  }

  @override
  bool get expiresNatively => KeeVaultPlatform.isIOS;

  @override
  Future<bool?> clearIfUnchanged() async {
    if (!KeeVaultPlatform.isIOS) return null;
    try {
      return await _channel.invokeMethod<bool>('clearIfUnchanged') ?? false;
    } catch (e) {
      l.i('Could not clear the clipboard if unchanged: $e');
      return false;
    }
  }

  @override
  Future<void> clear() async {
    if (KeeVaultPlatform.isAndroid) {
      try {
        // Removes the clip, which unlike writing an empty one does not show the system's "Copied" overlay
        await _channel.invokeMethod('clear');
        return;
      } catch (e) {
        l.i('Native clipboard clear failed, writing an empty value instead: $e');
      }
    }
    await writeText('');
  }
}

class KeeClipboard {
  static ClipboardBackend backend = PlatformClipboardBackend();

  /// Seconds a copied secret stays on the clipboard before it is cleared. 0 means never. Read on each copy so that a
  /// change in the settings applies to the next copy. Replaced in tests.
  static int Function() clearDelaySeconds = _savedClearDelaySeconds;

  /// Null if the clipboard can be used now, otherwise completes when it is worth trying again. Replaced in tests.
  static Future<void>? Function() whenFocused = whenPageFocused;

  static Timer? _clearTimer;
  // Changes whenever a pending clear is replaced or dropped, so that one which was waiting for focus knows not to run
  static int _generation = 0;
  // Only a hash is kept so the secret is not held in memory any longer than it already would be.
  static List<int>? _copiedHash;
  // Set instead of a hash and timer when the OS expires the copy itself (iOS). Clearing then asks the OS to clear only
  // if nothing else was copied, so the app never reads the clipboard.
  static bool _nativeClearPending = false;

  static List<int> _hash(String text) => sha256.convert(text.codeUnits).bytes;

  static bool get _clearsAutomatically => PlatformCapabilities.current.supportsClipboardAutoClear;

  static int _savedClearDelaySeconds() {
    try {
      return Settings.getValue<int>(clipboardClearSecondsSettingKey) ?? defaultClipboardClearSeconds;
    } catch (e) {
      // Settings are not initialised (for example in tests)
      return defaultClipboardClearSeconds;
    }
  }

  static Future<bool> set(String text, bool hideContent) async {
    if (hideContent) {
      final seconds = clearDelaySeconds();
      final expireAfter = _clearsAutomatically && backend.expiresNatively
          ? (seconds <= 0 ? Duration.zero : Duration(seconds: seconds))
          : null;
      final notified = await backend.writeSensitive(text, expireAfter: expireAfter);
      _scheduleClear(text, seconds);
      return notified;
    } else {
      await backend.writeText(text);
      // A later non-secret copy replaces our secret so there is nothing left for us to clear
      _forget();
      return false;
    }
  }

  static void _scheduleClear(String text, int seconds) {
    _forget();
    if (!_clearsAutomatically) return;
    if (backend.expiresNatively) {
      // The OS removes the copy itself after the delay, so no timer runs here. Still remembered, so that locking or
      // quitting asks the OS to clear it.
      _nativeClearPending = true;
      return;
    }
    // Remembered even when the timer is off, so that locking or quitting still clears the secret
    _copiedHash = _hash(text);
    if (seconds <= 0) return;
    _clearTimer = Timer(Duration(seconds: seconds), () => unawaited(clearIfOurs()));
  }

  static void _forget() {
    _generation++;
    _clearTimer?.cancel();
    _clearTimer = null;
    _copiedHash = null;
    _nativeClearPending = false;
  }

  /// Empties the clipboard if it still holds the last secret that we copied. Called when the timer expires, when the
  /// vault locks and when the app quits. Never clears something the user copied from elsewhere. Where the OS expires
  /// copies itself, the clipboard is never read.
  static Future<void> clearIfOurs() async {
    if (_nativeClearPending) {
      _forget();
      try {
        final cleared = await backend.clearIfUnchanged();
        if (cleared == true) l.d('Cleared copied secret from the clipboard');
      } catch (e) {
        l.i('Could not clear the clipboard: $e');
      }
      return;
    }
    final expected = _copiedHash;
    _forget();
    if (expected == null) return;
    if (_clearWhenFocused(expected)) return;
    final generation = _generation;
    try {
      final current = await backend.readText();
      if (current == null || !_sameHash(_hash(current), expected)) return;
      await backend.clear();
      l.d('Cleared copied secret from the clipboard');
    } catch (e) {
      // Focus may have been lost since we checked
      if (generation == _generation && _clearWhenFocused(expected)) return;
      l.i('Could not clear the clipboard: $e');
    }
  }

  /// In the browser the clipboard can only be read or written while the page has focus, and a clear is often due while
  /// the user is in another tab or app, pasting. Returns false if the clear can be tried now, otherwise arranges for it
  /// to happen when the page is next focused and returns true.
  static bool _clearWhenFocused(List<int> expected) {
    final focused = whenFocused();
    if (focused == null) return false;
    _copiedHash = expected;
    final generation = _generation;
    unawaited(
      focused.then((_) async {
        if (generation == _generation) await clearIfOurs();
      }),
    );
    return true;
  }

  static bool _sameHash(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  @visibleForTesting
  static bool get hasPendingClear => _clearTimer != null;

  @visibleForTesting
  static bool get hasPendingNativeClear => _nativeClearPending;
}
