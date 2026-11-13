import 'dart:io';

import 'platform_noop.dart' if (dart.library.js_interop) 'platform_web.dart';

// we do this ourselves so we do not have to depend on flutter for this file.
const bool kIsWeb = keeVaultIsWeb;

class KeeVaultPlatform {
  static final Map<String, String> environment = kIsWeb ? const {} : Platform.environment;

  static String get version => kIsWeb ? '0.0' : Platform.version;

  static bool get isWeb => kIsWeb;
  static bool get isLinux => !kIsWeb && Platform.isLinux;
  static bool get isWindows => !kIsWeb && Platform.isWindows;
  static bool get isMacOS => !kIsWeb && Platform.isMacOS;
  static bool get isIOS => !kIsWeb && Platform.isIOS;
  static bool get isAndroid => !kIsWeb && Platform.isAndroid;

  static bool get isDesktop => isWindows || isMacOS || isLinux;
  static bool get isMobile => isAndroid || isIOS;

  static String get operatingSystem => kIsWeb ? 'web' : Platform.operatingSystem;
  static String get operatingSystemVersion => kIsWeb ? 'web' : Platform.operatingSystemVersion;

  static String get localeName => kIsWeb ? 'unknown' : Platform.localeName;
}
