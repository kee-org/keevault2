import 'browser_family_stub.dart' if (dart.library.js_interop) 'browser_family_web.dart';

/// The browser engines Kee is published for. Everything else (Safari, unknown) is [other].
enum BrowserFamily { chromium, firefox, other }

/// Classifies a user agent string. Firefox is checked first; every Chromium-based browser (Chrome, Edge, Brave, Opera,
/// Chrome on iOS) includes "Chrome/", "Chromium/", "Edg/" or "CriOS" in its user agent, whereas Safari does not.
BrowserFamily browserFamilyFromUserAgent(String userAgent) {
  if (userAgent.contains('Firefox/') || userAgent.contains('FxiOS/')) return BrowserFamily.firefox;
  if (userAgent.contains('Chrome/') ||
      userAgent.contains('Chromium/') ||
      userAgent.contains('Edg/') ||
      userAgent.contains('CriOS/')) {
    return BrowserFamily.chromium;
  }
  return BrowserFamily.other;
}

/// The family of the browser this page is running in ([BrowserFamily.other] outside a browser).
BrowserFamily get currentBrowserFamily => browserFamilyFromUserAgent(browserUserAgent);
