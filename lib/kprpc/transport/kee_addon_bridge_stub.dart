import 'kee_addon_bridge.dart';

/// Not a web platform: there is no page for the extension to talk to.
KeeAddonBridge createKeeAddonBridge() => throw UnsupportedError(
  'The Kee browser extension bridge needs a web page (PlatformCapabilities.supportsKeeEventBridge)',
);
