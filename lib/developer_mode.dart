import 'package:flutter/foundation.dart';

/// Developer mode shows technical details that are of no use in normal operation. It is deliberately kept only in
/// memory, so that restarting the app is the one way to leave it.
class DeveloperMode {
  /// Tapping the build number on the Help screen this many times turns developer mode on
  static const tapsToEnable = 10;

  /// The user is told how many taps remain once they have tapped more than this many times
  static const silentTaps = 5;

  static final ValueNotifier<bool> enabled = ValueNotifier(false);
}
