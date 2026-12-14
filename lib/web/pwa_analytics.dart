import 'package:matomo_tracker/matomo_tracker.dart';

import '../logging/logger.dart';
import 'pwa_analytics_stub.dart' if (dart.library.js_interop) 'pwa_analytics_web.dart' as impl;

/// The Matomo event category for installing the web app as an app (a PWA), as Kee Vault 1 used
const pwaEventCategory = 'PWA';

/// The Matomo action for each install event web/flutter_bootstrap.js reports. Kee Vault 1 called "Installable" "Prompted"
/// and "Dismissed" "Denied"; the names here say what the browser actually reports.
const pwaEventActions = {
  'installable': 'Installable',
  'accepted': 'Accepted',
  'dismissed': 'Dismissed',
  'installed': 'Installed',
};

/// The Matomo action sent once a start when the app runs installed, with the display mode as the event name
const pwaLaunchedAction = 'Launched';

/// The display modes an installed app runs in, most specific first (an app with its own title bar also matches
/// standalone). A page in an ordinary browser tab matches none of them.
const installedDisplayModes = ['window-controls-overlay', 'fullscreen', 'standalone', 'minimal-ui'];

/// The event for a browser install event [browserEvent], or null for one this does not know
EventInfo? pwaInstallEventInfo(String browserEvent) {
  final action = pwaEventActions[browserEvent];
  return action == null ? null : EventInfo(category: pwaEventCategory, action: action);
}

/// The event for a start in display mode [displayMode] (null in a browser tab, which sends nothing)
EventInfo? pwaLaunchEventInfo(String? displayMode) =>
    displayMode == null ? null : EventInfo(category: pwaEventCategory, action: pwaLaunchedAction, name: displayMode);

/// Sends Matomo events about the web app being installed and used installed: whether it runs installed now, the install
/// events that happened before the app ran (web/flutter_bootstrap.js keeps them), and any that happen later. Call once,
/// after Matomo is initialised. Does nothing except on the web.
void startPwaAnalytics() {
  try {
    impl.startPwaAnalytics(
      onDisplayMode: (mode) => _track(pwaLaunchEventInfo(mode)),
      onInstallEvent: (event) => _track(pwaInstallEventInfo(event)),
    );
  } catch (e) {
    l.d('PWA analytics are unavailable: $e');
  }
}

void _track(EventInfo? eventInfo) {
  if (eventInfo == null) return;
  try {
    MatomoTracker.instance.trackEvent(eventInfo: eventInfo);
  } catch (e) {
    l.d('Failed to track PWA event ${eventInfo.action}: ${e.runtimeType}');
  }
}
