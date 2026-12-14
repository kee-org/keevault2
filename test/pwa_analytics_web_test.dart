@TestOn('browser')
library;

import 'dart:js_interop';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/web/pwa_analytics_web.dart';

@JS('kvPwaEvents')
external JSArray<JSString>? get _queuedEvents;

@JS('kvPwaEvents')
external set _queuedEvents(JSArray<JSString>? value);

@JS('kvPwaEventListener')
external JSFunction? get _eventListener;

@JS('kvPwaEventListener')
external set _eventListener(JSFunction? value);

// Runs under both dart2js and dart2wasm: `flutter test --platform chrome [--wasm]`
void main() {
  tearDown(() {
    _queuedEvents = null;
    _eventListener = null;
  });

  test('takes the events queued before the app ran, then listens for later ones', () {
    // As web/flutter_bootstrap.js leaves them
    _queuedEvents = ['installable'.toJS, 'installed'.toJS].toJS;
    final events = <String>[];
    final modes = <String?>[];
    startPwaAnalytics(onDisplayMode: modes.add, onInstallEvent: events.add);

    expect(events, ['installable', 'installed']);
    expect(_queuedEvents!.toDart, isEmpty);
    // The test page is an ordinary browser tab
    expect(modes, [null]);

    _eventListener!.callAsFunction(null, 'dismissed'.toJS);
    expect(events, ['installable', 'installed', 'dismissed']);
  });

  test('works with no queue (the bootstrap script did not run)', () {
    final events = <String>[];
    startPwaAnalytics(onDisplayMode: (_) {}, onInstallEvent: events.add);
    expect(events, isEmpty);
    _eventListener!.callAsFunction(null, 'installed'.toJS);
    expect(events, ['installed']);
  });

  test('an ordinary browser tab is not an installed display mode', () {
    expect(currentInstalledDisplayMode(), isNull);
  });
}
