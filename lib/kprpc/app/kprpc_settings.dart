/// The settings of the Kee connection (desktop WebSocket server). Keys and defaults live here and nowhere else. The
/// settings section (`lib/widgets/kee/kee_settings.dart`) writes these keys through `Settings`.
library;

import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:keevault/kprpc/transport/websocket_server.dart';

/// Whether the desktop server runs. On by default (plan P1-D3).
const String kprpcServerEnabledSettingKey = 'kprpcServerEnabled';
const bool kprpcServerEnabledDefault = true;

/// The loopback port of the desktop server. 12546 is KeePassRPC's default, so the extension works without
/// configuration.
const String kprpcServerPortSettingKey = 'kprpcServerPort';
const int kprpcServerPortDefault = kprpcDefaultWebSocketPort;

/// Whether the Kee extension may use the passkeys stored in this vault (plan P4.4). On by default. When it is off, the
/// server does not advertise `KPRPC_FEATURE_PASSKEYS` and refuses the passkey methods with `PASSKEY_DISABLED`. A change
/// applies to the next session.
const String kprpcPasskeysEnabledSettingKey = 'kprpcPasskeysEnabled';
const bool kprpcPasskeysEnabledDefault = true;

/// What the controller reads. Tests pass their own; the app uses [FlutterKprpcSettingsSource].
abstract interface class KprpcSettingsSource {
  bool get serverEnabled;
  int get serverPort;
  bool get passkeysEnabled;
}

/// Reads the settings through `Settings` (flutter_settings_screens). A value of the wrong type, or a port outside 1 to
/// 65535, gives the default. The port is stored as text by the settings screen's text field, so text and integers are
/// both accepted.
final class FlutterKprpcSettingsSource implements KprpcSettingsSource {
  const FlutterKprpcSettingsSource();

  @override
  bool get serverEnabled => _read<bool>(kprpcServerEnabledSettingKey) ?? kprpcServerEnabledDefault;

  @override
  int get serverPort {
    final text = _read<String>(kprpcServerPortSettingKey);
    final port = text != null ? int.tryParse(text.trim()) : _read<int>(kprpcServerPortSettingKey);
    return port != null && port >= 1 && port <= 65535 ? port : kprpcServerPortDefault;
  }

  @override
  bool get passkeysEnabled => _read<bool>(kprpcPasskeysEnabledSettingKey) ?? kprpcPasskeysEnabledDefault;

  static T? _read<T>(String key) {
    try {
      return Settings.getValue<T>(key);
    } on TypeError {
      return null;
    }
  }
}
