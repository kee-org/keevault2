import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'pwa_analytics.dart' show installedDisplayModes;

/// Install events web/flutter_bootstrap.js saw before the app ran
@JS('kvPwaEvents')
external JSArray<JSString>? _queuedEvents;

@JS('kvPwaEvents')
external set _queuedEventsSetter(JSArray<JSString>? value);

/// Where web/flutter_bootstrap.js sends install events once the app has taken the queued ones
@JS('kvPwaEventListener')
external set _eventListener(JSFunction? value);

@JS('navigator.standalone')
external JSBoolean? get _iosStandalone;

void startPwaAnalytics({
  required void Function(String? displayMode) onDisplayMode,
  required void Function(String event) onInstallEvent,
}) {
  onDisplayMode(currentInstalledDisplayMode());
  final queued = _queuedEvents?.toDart ?? const <JSString>[];
  _queuedEventsSetter = JSArray<JSString>();
  for (final event in queued) {
    onInstallEvent(event.toDart);
  }
  _eventListener = ((JSString event) => onInstallEvent(event.toDart)).toJS;
}

/// The display mode the app runs in as an installed app, or null in an ordinary browser tab
String? currentInstalledDisplayMode() {
  for (final mode in installedDisplayModes) {
    if (web.window.matchMedia('(display-mode: $mode)').matches) return mode;
  }
  // Safari on iOS and iPadOS before 16.4 does not support display-mode for Home Screen web apps
  if (_iosStandalone?.toDart ?? false) return 'standalone';
  return null;
}
