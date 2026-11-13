@TestOn('browser')
@Timeout(Duration(minutes: 2))
library;

import 'dart:async';
import 'dart:js_interop';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kprpc/kprpc_features.dart';
import 'package:keevault/kprpc/transport/event_session.dart';
import 'package:keevault/kprpc/transport/heartbeat.dart';
import 'package:keevault/kprpc/transport/kee_addon_bridge.dart';
import 'package:web/web.dart' as web;

// Runs under both compilers: `flutter test --platform chrome [--wasm] test/kprpc/transport/kee_addon_bridge_web_test.dart`.
// The page globals are installed the way lib/web/... and the extension's linkContentScriptToKeeVaultWebsite.js install
// them: window.KeeAddonSupportedFeatures (an array) and window.messageToKeeAddon(detail) (a function that dispatches the
// message to the extension). The extension side is simulated by dispatching CustomEvents on document, as the link script
// does: KeeAddonEnabled with the random event name as a string detail, then ackinit and so on on that name.

const _magicSpanId = 'keeVaultMagic_existsHere';

// The page globals the bridge reads, set here as the extension's link script would set them.
@JS('KeeAddonSupportedFeatures')
external set _supportedFeatures(JSAny? value);

@JS('messageToKeeAddon')
external set _messageToKeeAddon(JSFunction? value);

@JS('kvBuildBase')
external set _kvBuildBase(JSString? value);
const _features = [
  'KPRPC_FEATURE_BROWSER_HOSTED',
  'KPRPC_FEATURE_VERSION_1_6',
  'KPRPC_FEATURE_DTO_V2',
  'BROWSER_SETTINGS_SYNC',
];

/// Plays the extension's content script: a string detail on the named event, as `Page.send` dispatches it.
void _extensionSends(String eventName, String detail) {
  web.document.dispatchEvent(web.CustomEvent(eventName, web.CustomEventInit(detail: detail.toJS)));
}

void _dispatchKeeAddonEnabled(String eventName) => _extensionSends('KeeAddonEnabled', eventName);

String _uniqueName(String prefix) => '$prefix${DateTime.now().microsecondsSinceEpoch}${_counter++}';
int _counter = 0;

final List<Map<Object?, Object?>> _sentToAddon = [];

void main() {
  setUp(() {
    _sentToAddon.clear();
    _supportedFeatures = _features.jsify();
    // The link script's messageToKeeAddon(detail) gets a JavaScript object and dispatches it to the extension. The fake
    // records what it was given (as Dart data) and whether it really is an object.
    _messageToKeeAddon = ((JSAny? detail) {
      if (detail != null && detail.typeofEquals('object')) {
        _sentToAddon.add((detail as JSObject).dartify() as Map<Object?, Object?>);
      } else {
        _sentToAddon.add({'<not an object>': detail?.typeofEquals('string')});
      }
    }).toJS;
  });

  tearDown(() {
    _supportedFeatures = null;
    _messageToKeeAddon = null;
    _kvBuildBase = null;
    web.document.getElementById(_magicSpanId)?.remove();
  });

  group('KeeAddonBridge (web)', () {
    test('isLinkPresent is true only when window.messageToKeeAddon is a function', () {
      final bridge = createKeeAddonBridge();
      addTearDown(bridge.dispose);
      expect(bridge.isLinkPresent, isTrue);
      _messageToKeeAddon = null;
      expect(bridge.isLinkPresent, isFalse);
    });

    test('the span is inserted hidden with the id the extension looks for, and removed again', () {
      final bridge = createKeeAddonBridge();
      addTearDown(bridge.dispose);

      bridge.insertMagicSpan();
      final span = web.document.getElementById(_magicSpanId);
      expect(span, isNotNull);
      expect(span!.tagName, 'SPAN');
      expect(span.hasAttribute('hidden'), isTrue);
      expect(span.parentElement, web.document.body);

      bridge.insertMagicSpan();
      expect(web.document.querySelectorAll('#$_magicSpanId').length, 1);

      bridge.removeMagicSpan();
      expect(web.document.getElementById(_magicSpanId), isNull);
    });

    test('KeeAddonEnabled passes its string detail (the event name) to the listener', () {
      final bridge = createKeeAddonBridge();
      addTearDown(bridge.dispose);
      final name = _uniqueName('KeeMessageToPage');
      String? seen;
      bridge.listenForAddonEnabled((eventName) => seen = eventName);

      _dispatchKeeAddonEnabled(name);
      expect(seen, name);
    });

    test('listenForAddonEnabled replaces the previous listener', () {
      final bridge = createKeeAddonBridge();
      addTearDown(bridge.dispose);
      var first = 0;
      var second = 0;
      bridge.listenForAddonEnabled((_) => first++);
      bridge.listenForAddonEnabled((_) => second++);

      _dispatchKeeAddonEnabled(_uniqueName('KeeMessageToPage'));
      expect(first, 0);
      expect(second, 1);
    });

    test('listenForMessages gets string details on its own event name only', () {
      final bridge = createKeeAddonBridge();
      addTearDown(bridge.dispose);
      final name = _uniqueName('KeeMessageToPage');
      final other = _uniqueName('KeeMessageToPageOther');
      final messages = <String>[];
      bridge.listenForMessages(name, messages.add);

      _extensionSends(name, '{"protocol":"ackinit"}');
      _extensionSends(other, '{"protocol":"showgenerator"}');
      expect(messages, ['{"protocol":"ackinit"}']);
    });

    test('listenForMessages replaces the previous listener and its event name', () {
      final bridge = createKeeAddonBridge();
      addTearDown(bridge.dispose);
      final first = _uniqueName('KeeMessageToPage');
      final second = _uniqueName('KeeMessageToPage');
      var firstCalls = 0;
      final secondMessages = <String>[];
      bridge.listenForMessages(first, (_) => firstCalls++);
      bridge.listenForMessages(second, secondMessages.add);

      _extensionSends(first, 'x');
      _extensionSends(second, 'y');
      expect(firstCalls, 0);
      expect(secondMessages, ['y']);
    });

    test('readSupportedFeatures reads the array, and null when it is not set', () {
      final bridge = createKeeAddonBridge();
      addTearDown(bridge.dispose);
      expect(bridge.readSupportedFeatures(), _features);

      _supportedFeatures = null;
      expect(bridge.readSupportedFeatures(), isNull);
    });

    test('sendToAddon passes a JavaScript object, as the link script expects', () {
      final bridge = createKeeAddonBridge();
      addTearDown(bridge.dispose);

      bridge.sendToAddon({
        'tokens': {'client': 'jwt'},
      });
      bridge.sendToAddon({'features': eventFeaturesOffered});
      bridge.sendToAddon({'tokens': <String, Object?>{}});

      expect(_sentToAddon[0], {
        'tokens': {'client': 'jwt'},
      });
      expect(_sentToAddon[1]['features'], eventFeaturesOffered);
      expect(_sentToAddon[2], {'tokens': <Object?, Object?>{}});
    });

    test('sendToAddon does nothing when the function is not on the page', () {
      final bridge = createKeeAddonBridge();
      addTearDown(bridge.dispose);
      _messageToKeeAddon = null;
      bridge.sendToAddon({'ping': true});
      expect(_sentToAddon, isEmpty);
    });
  });

  group('event session over the web bridge', () {
    test('the handshake, pings and teardown go through the page globals and the span', () async {
      final heartbeat = StreamController<void>.broadcast();
      addTearDown(heartbeat.close);
      final session = KprpcEventSession(
        bridge: createKeeAddonBridge(),
        handleRequest: (request, features) async => null,
        showGenerator: () {},
        buildSignal: (signal) => '{"signal":$signal}',
        heartbeat: heartbeat.stream,
      );
      addTearDown(session.dispose);
      session.setTokens({'client': 'client-jwt'});

      session.activate();
      expect(web.document.getElementById(_magicSpanId), isNotNull);
      expect(session.state.value, KeeConnectionState.waiting);

      final name = _uniqueName('KeeMessageToPage');
      _dispatchKeeAddonEnabled(name);
      expect(session.state.value, KeeConnectionState.enabled);
      // The page function is installed, so the link is present and activation sent the re-activation nudge first.
      expect(_sentToAddon, [
        {'ping': true},
        {
          'tokens': {'client': 'client-jwt'},
        },
        {'features': eventFeaturesOffered},
      ]);

      _extensionSends(name, '{"protocol":"ackinit"}');
      expect(session.state.value, KeeConnectionState.connected);
      heartbeat.add(null);
      await Future<void>.delayed(Duration.zero);
      expect(_sentToAddon.last, {'ping': true});

      session.deactivate();
      expect(web.document.getElementById(_magicSpanId), isNull);
      final sentBefore = _sentToAddon.length;
      heartbeat.add(null);
      await Future<void>.delayed(Duration.zero);
      expect(_sentToAddon.length, sentBefore);
    });
  });

  group('heartbeat (web)', () {
    test('without the build directory the heartbeat is a timer that ticks every 5 s', () async {
      // kvBuildBase is set by web/flutter_bootstrap.js. Without it the worker cannot be located, so the timer is used.
      final heartbeat = createHeartbeat();
      await heartbeat.first.timeout(const Duration(seconds: 7));
    });
  });
}
