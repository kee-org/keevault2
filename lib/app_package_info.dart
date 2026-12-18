import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:keevault/config/environment_config.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// The app's package information. The web build knows its version at build time (`KEEVAULT_VERSION` and
/// `KEEVAULT_BUILD_NUMBER`, from pubspec.yaml, set by tool/build_web.sh and tool/dev_web.sh) and has no native package
/// information to ask. package_info_plus would fetch a `version.json` at a fixed URL, which can only name the newest
/// deployed build, not the one that is running (an older tab would report the newer version), so the web never uses it:
/// a web run started without the defines reports 'Unknown'. Every other platform asks the plugin.
Future<PackageInfo> loadAppPackageInfo() async {
  if (kIsWeb) {
    return PackageInfo(
      appName: 'keevault',
      packageName: 'keevault',
      version: EnvironmentConfig.appVersion.isEmpty ? 'Unknown' : EnvironmentConfig.appVersion,
      buildNumber: EnvironmentConfig.buildNumber.isEmpty ? 'Unknown' : EnvironmentConfig.buildNumber,
    );
  }
  return PackageInfo.fromPlatform();
}
