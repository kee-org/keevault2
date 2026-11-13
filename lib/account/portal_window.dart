import 'portal_window_io.dart' if (dart.library.js_interop) 'portal_window_web.dart' as impl;

/// Somewhere to show the account management site. On the web that is a browser tab (opened inside the user's click so
/// that pop-up blockers allow it) and elsewhere the system browser.
abstract class PortalWindow {
  /// The browser refused to open a new tab.
  bool get isBlocked;

  /// Shows [url]. Returns false if it could not be shown.
  Future<bool> navigate(Uri url);

  /// Abandons the window, for example because the URL turned out not to be available.
  void close();

  /// Must be called synchronously from the user's gesture, before any await.
  static PortalWindow open({bool sameTab = false}) => impl.openPortalWindow(sameTab: sameTab);

  /// The origin that the account site should send the user back to, if it is not a fixed host (web only).
  static String? get returnOrigin => impl.currentReturnOrigin();
}
