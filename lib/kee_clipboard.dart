import 'dart:async';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:keevault/logging/logger.dart';

import 'config/platform.dart';
import 'config/platform_capabilities.dart';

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
  Future<bool> writeSensitive(String text);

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
  Future<bool> writeSensitive(String text) async {
    // Plain web pages have no way to mark clipboard data as sensitive
    if (KeeVaultPlatform.isWeb) {
      await writeText(text);
      return false;
    }
    try {
      return await _channel.invokeMethod('copySensitive', {'text': text}) ?? false;
    } catch (e) {
      // Fallback to standard clipboard if platform call fails
      await writeText(text);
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

  static Timer? _clearTimer;
  // Only a hash is kept so the secret is not held in memory any longer than it already would be.
  static List<int>? _copiedHash;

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
      final notified = await backend.writeSensitive(text);
      _scheduleClear(text);
      return notified;
    } else {
      await backend.writeText(text);
      // A later non-secret copy replaces our secret so there is nothing left for us to clear
      _forget();
      return false;
    }
  }

  static void _scheduleClear(String text) {
    _forget();
    if (!_clearsAutomatically) return;
    // Remembered even when the timer is off, so that locking or quitting still clears the secret
    _copiedHash = _hash(text);
    final seconds = clearDelaySeconds();
    if (seconds <= 0) return;
    _clearTimer = Timer(Duration(seconds: seconds), () => unawaited(clearIfOurs()));
  }

  static void _forget() {
    _clearTimer?.cancel();
    _clearTimer = null;
    _copiedHash = null;
  }

  /// Empties the clipboard if it still holds the last secret that we copied. Called when the timer expires, when the
  /// vault locks and when the app quits. Never clears something the user copied from elsewhere.
  static Future<void> clearIfOurs() async {
    final expected = _copiedHash;
    _forget();
    if (expected == null) return;
    try {
      final current = await backend.readText();
      if (current == null || !_sameHash(_hash(current), expected)) return;
      await backend.clear();
      l.d('Cleared copied secret from the clipboard');
    } catch (e) {
      // On the web the browser only allows this while the page has focus
      l.i('Could not clear the clipboard: $e');
    }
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
}
