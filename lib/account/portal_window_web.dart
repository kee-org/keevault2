import 'package:web/web.dart' as web;

import 'portal_window.dart';

PortalWindow openPortalWindow({bool sameTab = false}) =>
    sameTab ? BrowserPortalWindow.sameTab() : BrowserPortalWindow.newTab();

String? currentReturnOrigin() => web.window.location.origin;

class BrowserPortalWindow implements PortalWindow {
  BrowserPortalWindow.sameTab() : _window = null, isBlocked = false;

  /// Flutter web delivers pointer events synchronously, so this runs while the click still counts as a user gesture
  /// and is not treated as an unwanted pop-up.
  BrowserPortalWindow.newTab() : _window = web.window.open('', '_blank'), isBlocked = false {
    final window = _window;
    if (window == null) {
      isBlocked = true;
    } else {
      // The tab is navigated through our reference. The site we send it to must not be able to reach back to us.
      window.opener = null;
    }
  }

  final web.Window? _window;

  @override
  bool isBlocked;

  @override
  Future<bool> navigate(Uri url) async {
    final window = _window;
    if (window != null) {
      window.location.href = url.toString();
      return true;
    }
    if (isBlocked) return false;
    web.window.location.assign(url.toString());
    return true;
  }

  @override
  void close() => _window?.close();
}
