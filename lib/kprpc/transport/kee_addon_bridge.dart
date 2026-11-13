/// The page side of the Kee browser extension's DOM-event bridge (Kee Vault 1 wire format, plan section 7.1).
///
/// The extension's content script adds `lib/linkContentScriptToKeeVaultWebsite.js` to the page, which defines
/// `window.KeeAddonSupportedFeatures` and `window.messageToKeeAddon(detail)` and dispatches `KeeAddonEnabled` on
/// `document` with the random name of the event the extension listens on (`detail` is a string). Messages from the
/// extension arrive as `CustomEvent`s on `document` named by that random string, with a string `detail`.
///
/// The web binding is in `kee_addon_bridge_web.dart`; everywhere else `createKeeAddonBridge` throws, so callers check
/// `PlatformCapabilities.current.supportsKeeEventBridge` first. Tests use a fake.
library;

import 'kee_addon_bridge_stub.dart' if (dart.library.js_interop) 'kee_addon_bridge_web.dart' as impl;

/// What [KprpcEventSession] needs from the page and the extension bridge.
///
/// Implementations replace the previous listener when [listenForAddonEnabled] or [listenForMessages] is called again.
abstract interface class KeeAddonBridge {
  /// Calls [onEnabled] with the event name for the extension's messages each time `KeeAddonEnabled` fires.
  void listenForAddonEnabled(void Function(String eventName) onEnabled);

  /// Calls [onMessage] with the string `detail` of each event named [eventName] that the extension dispatches.
  void listenForMessages(String eventName, void Function(String detail) onMessage);

  /// `window.KeeAddonSupportedFeatures`, or null when the extension has not set it.
  List<String>? readSupportedFeatures();

  /// Passes [message] to `window.messageToKeeAddon` as a JavaScript object (not a string), as Kee Vault 1 does.
  /// Does nothing when the function is not there.
  void sendToAddon(Map<String, Object?> message);

  /// Appends `<span id="keeVaultMagic_existsHere" hidden>` to the body. The extension looks for this element.
  void insertMagicSpan();

  /// Removes the span again. The extension's link script stays in the page.
  void removeMagicSpan();

  /// True when the extension's link script is already in the page (`window.messageToKeeAddon` is a function), so it
  /// will not dispatch `KeeAddonEnabled` again on its own.
  bool get isLinkPresent;

  /// Removes every listener and the span.
  void dispose();
}

/// The bridge for this platform. Throws [UnsupportedError] where there is no page to talk to (desktop and mobile).
KeeAddonBridge createKeeAddonBridge() => impl.createKeeAddonBridge();
