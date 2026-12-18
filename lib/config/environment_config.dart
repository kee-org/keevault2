import 'package:collection/collection.dart' show IterableExtension;
import 'package:flutter/foundation.dart' show kIsWasm, kIsWeb;
import 'package:keevault/vault_backend/remote_service.dart';

class EnvironmentConfig {
  static const stage = String.fromEnvironment('KEEVAULT_STAGE', defaultValue: 'dev');
  static const channel = String.fromEnvironment('KEEVAULT_CHANNEL', defaultValue: 'dev');

  /// The app version and build number from pubspec.yaml, given by tool/build_web.sh and tool/dev_web.sh (the web build
  /// has no native package information to ask, and a `version.json` at a fixed URL could name the wrong build). Empty when not given.
  static const appVersion = String.fromEnvironment('KEEVAULT_VERSION');
  static const buildNumber = String.fromEnvironment('KEEVAULT_BUILD_NUMBER');

  /// How the stage is shown after the app name, for example " (beta)". Empty for production. The same value is given to
  /// the native build (as the KEEVAULT_NAME_SUFFIX environment variable, see tool/build_desktop.sh) so that the window
  /// title, the app name and the installed identity agree.
  static const nameSuffix = String.fromEnvironment('KEEVAULT_NAME_SUFFIX');

  /// The title of the main window on desktop
  static const windowTitle = 'Kee Vault$nameSuffix';

  /// The app name shown in diagnostics: "Kee Vault" for production, otherwise with the stage, for example "Kee Vault (beta)"
  static String get diagnosticsAppName => stage == 'prod' ? 'Kee Vault' : 'Kee Vault ($stage)';

  /// On the web, which compiler built the running app: WebAssembly (dart2wasm) or the JavaScript fallback (dart2js),
  /// chosen by the browser at load time. Null on other platforms.
  static const String? webCompiler = kIsWeb ? (kIsWasm ? 'WebAssembly (dart2wasm)' : 'JavaScript (dart2js)') : null;

  static const iapAppleAppStore = bool.hasEnvironment('IAP_APPLE_APP_STORE');
  static const iapGooglePlay = bool.hasEnvironment('IAP_GOOGLE_PLAY');

  /// Where the Chargebee customer portal is reached from (via an SSO token from the account service)
  static const accountManagementUrl = 'https://account.kee.pm';

  static String get webUrl {
    switch (stage) {
      case 'dev':
        // Local development only (tool/dev_web.sh). The dev backend and dev S3 CORS allow exactly this origin and dev emails
        // link to it.
        return 'https://app-dev.kee.pm:8087';
      case 'beta':
        return 'https://app-beta.kee.pm';
      case 'prod':
        return 'https://keevault.pm';
      default:
        throw Exception('Unknown stage defined');
    }
  }
}

extension EnumParserStage on String {
  Stage? toStage() {
    return Stage.values.firstWhereOrNull((e) => e.toString().toLowerCase() == 'stage.$this'.toLowerCase());
  }
}
