import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kprpc/jsonrpc/dispatcher.dart';
import 'package:keevault/kprpc/kprpc_features.dart';
import 'package:keevault/kprpc/passkeys/passkey_feature.dart';
import 'package:keevault/kprpc/transport/event_session.dart';
import 'package:keevault/kprpc/transport/kee_addon_bridge.dart';
import 'package:logger/logger.dart';

const _ackInit = '{"protocol":"ackinit"}';
const _showGenerator = '{"protocol":"showgenerator"}';
const _eventName = 'KeeMessageToPage0.123';
const _extensionFeatures = [
  'KPRPC_FEATURE_BROWSER_HOSTED',
  'KPRPC_FEATURE_VERSION_1_6',
  'KPRPC_FEATURE_DTO_V2',
  'KPRPC_FEATURE_WARN_USER_WHEN_FEATURE_MISSING',
  'BROWSER_SETTINGS_SYNC',
];

/// A bridge that records what the session does and lets the test play the extension.
class FakeBridge implements KeeAddonBridge {
  /// Order of the calls, to check the listener is registered before the span is inserted.
  final calls = <String>[];
  final sent = <Map<String, Object?>>[];
  void Function(String eventName)? _enabledListener;
  void Function(String detail)? _messageListener;
  String? messageEventName;
  List<String>? features = List.of(_extensionFeatures);
  bool spanInserted = false;
  bool linkPresent = false;

  @override
  bool get isLinkPresent => linkPresent;

  /// What the extension does on `KeeAddonEnabled`: fire it with [eventName].
  void fireEnabled([String eventName = _eventName]) => _enabledListener?.call(eventName);

  /// What the extension dispatches on the event name: a string.
  void fireMessage(String detail) => _messageListener?.call(detail);

  @override
  void listenForAddonEnabled(void Function(String eventName) onEnabled) {
    calls.add('listenForAddonEnabled');
    _enabledListener = onEnabled;
  }

  @override
  void listenForMessages(String eventName, void Function(String detail) onMessage) {
    calls.add('listenForMessages');
    messageEventName = eventName;
    _messageListener = onMessage;
  }

  @override
  List<String>? readSupportedFeatures() => features == null ? null : List.of(features!);

  @override
  void sendToAddon(Map<String, Object?> message) {
    sent.add(message);
  }

  @override
  void insertMagicSpan() {
    calls.add('insertMagicSpan');
    spanInserted = true;
  }

  @override
  void removeMagicSpan() {
    calls.add('removeMagicSpan');
    spanInserted = false;
  }

  @override
  void dispose() {
    calls.add('dispose');
    _enabledListener = null;
    _messageListener = null;
  }
}

class Harness {
  Harness({this.timeout = const Duration(seconds: 3), List<String> Function()? featuresOffered}) {
    session = KprpcEventSession(
      bridge: bridge,
      featuresOffered: featuresOffered,
      handleRequest: (request, features) {
        requests.add((request, features));
        return handler(request, features);
      },
      showGenerator: () => generatorShown++,
      buildSignal: (signal) => dispatcher.buildSignal(signal, kind: KprpcSessionKind.event),
      heartbeat: heartbeat.stream,
      notDetectedTimeout: timeout,
    );
  }

  final bridge = FakeBridge();
  final heartbeat = StreamController<void>.broadcast();
  final dispatcher = KprpcDispatcher();
  Future<String?> Function(String request, List<String> features) handler = _noReply;
  final Duration timeout;
  final requests = <(String, List<String>)>[];
  int generatorShown = 0;
  late final KprpcEventSession session;

  static Future<String?> _noReply(String request, List<String> features) async => null;

  List<Map<String, Object?>> get sent => bridge.sent;

  /// Lets the request handler's future and the `unawaited` reply run.
  Future<void> settle() => Future<void>.delayed(Duration.zero);

  void dispose() {
    session.dispose();
    unawaited(heartbeat.close());
  }
}

void main() {
  late Harness h;

  setUp(() {
    h = Harness();
  });

  tearDown(() {
    h.dispose();
  });

  /// Activates and gets the extension to `ackinit`, the normal starting point of most tests.
  Future<void> connect() async {
    h.session.activate();
    h.bridge.fireEnabled();
    h.bridge.fireMessage(_ackInit);
    await h.settle();
  }

  group('activation', () {
    test('registers the KeeAddonEnabled listener before inserting the span', () {
      h.session.activate();
      expect(h.bridge.calls, ['listenForAddonEnabled', 'insertMagicSpan']);
      expect(h.bridge.spanInserted, isTrue);
      expect(h.session.state.value, KeeConnectionState.waiting);
    });

    test('is not detected when KeeAddonEnabled does not come within 3 s', () {
      FakeAsync().run((async) {
        final session = h.session..activate();
        async.elapse(const Duration(seconds: 2));
        expect(session.state.value, KeeConnectionState.waiting);
        async.elapse(const Duration(seconds: 1));
        expect(session.state.value, KeeConnectionState.notDetected);
        expect(h.sent, isEmpty);
      });
    });

    test('KeeAddonEnabled within the timeout cancels the not-detected timer', () {
      FakeAsync().run((async) {
        h.session.activate();
        h.bridge.fireEnabled();
        async.elapse(const Duration(seconds: 10));
        expect(h.session.state.value, KeeConnectionState.enabled);
      });
    });

    test('missing features give needsUpdate and nothing is sent', () {
      h.bridge.features = ['KPRPC_FEATURE_VERSION_1_6', 'KPRPC_FEATURE_BROWSER_HOSTED'];
      h.session.setTokens({'client': 'jwt'});
      h.session.activate();
      h.bridge.fireEnabled();
      expect(h.session.state.value, KeeConnectionState.needsUpdate);
      expect(h.sent, isEmpty);
      expect(h.bridge.calls.contains('listenForMessages'), isFalse);
    });

    test('no features at all (window.KeeAddonSupportedFeatures unset) gives needsUpdate', () {
      h.bridge.features = null;
      h.session.activate();
      h.bridge.fireEnabled();
      expect(h.session.state.value, KeeConnectionState.needsUpdate);
      expect(h.sent, isEmpty);
    });

    test('an update to the extension is picked up on the next KeeAddonEnabled', () {
      h.bridge.features = const [];
      h.session.activate();
      h.bridge.fireEnabled();
      expect(h.session.state.value, KeeConnectionState.needsUpdate);
      h.bridge.features = List.of(_extensionFeatures);
      h.bridge.fireEnabled();
      expect(h.session.state.value, KeeConnectionState.enabled);
    });
  });

  group('handshake', () {
    test('tokens are sent before features when signed in', () {
      h.session.setTokens({'client': 'client-jwt'});
      h.session.activate();
      h.bridge.fireEnabled();
      expect(h.sent, [
        {
          'tokens': {'client': 'client-jwt'},
        },
        {'features': eventFeaturesOffered},
      ]);
      expect(h.session.state.value, KeeConnectionState.enabled);
    });

    test('only features are sent when no tokens have been set', () {
      h.session.activate();
      h.bridge.fireEnabled();
      expect(h.sent, [
        {'features': eventFeaturesOffered},
      ]);
    });

    test('the features sent follow the offer, so the passkey flag appears only when the offer adds it', () {
      var passkeys = false;
      final offering = Harness(featuresOffered: () => withPasskeyFeature(eventFeaturesOffered, offered: passkeys));
      addTearDown(offering.dispose);
      offering.session.activate();
      offering.bridge.fireEnabled();
      expect(offering.sent.single['features'], eventFeaturesOffered);

      // A new connection reads the offer again: the setting changed in between (plan P4.4).
      passkeys = true;
      offering.bridge.fireEnabled();
      expect(offering.sent.last['features'], [...eventFeaturesOffered, 'KPRPC_FEATURE_PASSKEYS']);
    });

    test('the features message holds the event features offered, with the browser flags', () {
      h.session.activate();
      h.bridge.fireEnabled();
      final features = h.sent.single['features']! as List<String>;
      expect(features, eventFeaturesOffered);
      expect(features, containsAll(keeAddonRequiredFeatures));
      expect(features, contains('KPRPC_FEATURE_BROWSER_HOSTED'));
      expect(features, contains('BROWSER_SETTINGS_SYNC'));
      expect(features, contains('KPRPC_FEATURE_DTO_V2'));
    });

    test('the listener for messages uses the name from KeeAddonEnabled', () {
      h.session.activate();
      h.bridge.fireEnabled('KeeMessageToPage0.5');
      expect(h.bridge.messageEventName, 'KeeMessageToPage0.5');
    });

    test('ackinit makes the connection live and each heartbeat tick sends a ping', () async {
      await connect();
      expect(h.session.state.value, KeeConnectionState.connected);
      expect(h.heartbeat.hasListener, isTrue);
      h.heartbeat.add(null);
      h.heartbeat.add(null);
      await h.settle();
      expect(h.sent.where((m) => m.containsKey('ping')), hasLength(2));
      expect(h.sent.last, {'ping': true});
    });

    test('nothing is pinged before ackinit', () async {
      h.session.activate();
      h.bridge.fireEnabled();
      expect(h.heartbeat.hasListener, isFalse);
      h.heartbeat.add(null);
      await h.settle();
      expect(h.sent.where((m) => m.containsKey('ping')), isEmpty);
    });

    test('showgenerator calls the callback and sends nothing', () async {
      await connect();
      h.sent.clear();
      h.bridge.fireMessage(_showGenerator);
      expect(h.generatorShown, 1);
      expect(h.sent, isEmpty);
      expect(h.requests, isEmpty);
    });

    test('a showgenerator text that is not the exact protocol message is JSON-RPC, not the callback', () async {
      await connect();
      h.bridge.fireMessage('{"protocol": "showgenerator"}');
      await h.settle();
      expect(h.generatorShown, 0);
      expect(h.requests.single.$1, '{"protocol": "showgenerator"}');
    });
  });

  group('JSON-RPC', () {
    test('a request is routed to the handler with the extension features and its reply is sent as a message', () async {
      h.handler = (request, features) async => '{"id":1,"result":true}';
      await connect();
      final request = '{"jsonrpc":"2.0","id":1,"method":"GetApplicationMetadata","params":[]}';
      h.bridge.fireMessage(request);
      await h.settle();
      expect(h.requests.single.$1, request);
      expect(h.requests.single.$2, _extensionFeatures);
      expect(h.sent.last, {'message': '{"id":1,"result":true}'});
    });

    test('a null reply sends nothing', () async {
      await connect();
      h.sent.clear();
      h.bridge.fireMessage('{"jsonrpc":"2.0","method":"KPRPCListener","params":[4]}');
      await h.settle();
      expect(h.requests, hasLength(1));
      expect(h.sent, isEmpty);
    });

    test('a handler that throws sends nothing and keeps the session', () async {
      h.handler = (request, features) async => throw StateError('boom');
      await connect();
      h.sent.clear();
      h.bridge.fireMessage('{"id":2,"method":"x","params":[]}');
      await h.settle();
      expect(h.sent, isEmpty);
      expect(h.session.state.value, KeeConnectionState.connected);
    });

    test('a reply that arrives after deactivate is dropped', () async {
      final completer = Completer<String?>();
      h.handler = (request, features) => completer.future;
      await connect();
      h.sent.clear();
      h.bridge.fireMessage('{"id":3,"method":"x","params":[]}');
      h.session.deactivate();
      completer.complete('{"id":3,"result":1}');
      await h.settle();
      expect(h.sent, isEmpty);
    });
  });

  group('re-enable', () {
    test('KeeAddonEnabled again restarts from the features and stops the old pings', () async {
      await connect();
      expect(h.heartbeat.hasListener, isTrue);
      h.sent.clear();

      h.bridge.fireEnabled('KeeMessageToPage0.9');
      expect(h.heartbeat.hasListener, isFalse);
      expect(h.bridge.messageEventName, 'KeeMessageToPage0.9');
      expect(h.session.state.value, KeeConnectionState.enabled);
      expect(h.sent, [
        {'features': eventFeaturesOffered},
      ]);

      h.bridge.fireMessage(_ackInit);
      expect(h.session.state.value, KeeConnectionState.connected);
      expect(h.heartbeat.hasListener, isTrue);
    });

    test('a reply to the previous connection is dropped after re-enable', () async {
      final completer = Completer<String?>();
      h.handler = (request, features) => completer.future;
      await connect();
      h.bridge.fireMessage('{"id":4,"method":"x","params":[]}');
      h.bridge.fireEnabled('KeeMessageToPage0.9');
      h.sent.clear();
      completer.complete('{"id":4,"result":1}');
      await h.settle();
      expect(h.sent, isEmpty);
    });
  });

  group('deactivate', () {
    test('removes the span, stops pinging and ignores later messages', () async {
      await connect();
      h.sent.clear();
      h.session.deactivate();

      expect(h.bridge.spanInserted, isFalse);
      expect(h.session.state.value, KeeConnectionState.inactive);
      expect(h.heartbeat.hasListener, isFalse);

      h.heartbeat.add(null);
      h.bridge.fireMessage('{"id":5,"method":"x","params":[]}');
      h.bridge.fireMessage(_showGenerator);
      h.bridge.fireEnabled();
      h.bridge.fireMessage(_ackInit);
      await h.settle();
      expect(h.sent, isEmpty);
      expect(h.requests, isEmpty);
      expect(h.generatorShown, 0);
      expect(h.session.state.value, KeeConnectionState.inactive);
    });

    test('a later token change or focus request sends nothing', () async {
      await connect();
      h.session.deactivate();
      h.sent.clear();
      h.session.setTokens({'client': 'jwt'});
      h.session.requestFocus();
      h.session.sendSignal(4);
      expect(h.sent, isEmpty);
    });

    test('activate again after deactivate restarts the handshake', () async {
      await connect();
      h.session.deactivate();
      h.session.activate();
      expect(h.session.state.value, KeeConnectionState.waiting);
      expect(h.bridge.spanInserted, isTrue);
      h.bridge.fireEnabled();
      expect(h.session.state.value, KeeConnectionState.enabled);
    });
  });

  group('tokens', () {
    test('a token change while connected is sent as {tokens: {client: jwt}}', () async {
      await connect();
      h.sent.clear();
      h.session.setTokens({'client': 'new-jwt', 'storage': 'not sent'});
      expect(h.sent, [
        {
          'tokens': {'client': 'new-jwt'},
        },
      ]);
    });

    test('sign-out sends {tokens: {}}', () async {
      await connect();
      h.session.setTokens({'client': 'jwt'});
      h.sent.clear();
      h.session.setTokens(null);
      expect(h.sent, [
        {'tokens': <String, Object?>{}},
      ]);
    });

    test('a signed-out state is sent on the next connection, as an empty tokens message', () async {
      h.session.setTokens(const {});
      h.session.activate();
      h.bridge.fireEnabled();
      expect(h.sent.first, {'tokens': <String, Object?>{}});
      expect(h.sent.last, {'features': eventFeaturesOffered});
    });

    test('a token change while waiting is only stored and sent on connection', () {
      h.session.activate();
      h.session.setTokens({'client': 'later'});
      expect(h.sent, isEmpty);
      h.bridge.fireEnabled();
      expect(h.sent.first, {
        'tokens': {'client': 'later'},
      });
    });
  });

  group('outgoing', () {
    test('requestFocus sends focusRequired while live and nothing before', () async {
      h.session.requestFocus();
      expect(h.sent, isEmpty);
      await connect();
      h.sent.clear();
      h.session.requestFocus();
      expect(h.sent, [
        {'focusRequired': true},
      ]);
    });

    test('sendSignal uses the dispatcher event framing inside a message', () async {
      await connect();
      h.sent.clear();
      h.session.sendSignal(4);
      expect(h.sent, [
        {'message': '{"jsonrpc":"2.0","method":"KPRPCListener","params":[4]}'},
      ]);
    });
  });

  group('re-activation nudge', () {
    test('first activation with no link in the page sends nothing', () {
      h.bridge.linkPresent = false;
      h.session.activate();
      expect(h.sent, isEmpty);
    });

    test('re-activation with the link present sends exactly one ping, and no tokens or features', () {
      h.session.setTokens({'client': 'jwt'});
      h.bridge.linkPresent = true;
      h.session.activate();
      expect(h.sent, [
        {'ping': true},
      ]);
      expect(h.bridge.calls, ['listenForAddonEnabled', 'insertMagicSpan']);
      expect(h.session.state.value, KeeConnectionState.waiting);
    });

    test('the nudge does not stop the not-detected timeout', () {
      FakeAsync().run((async) {
        h.bridge.linkPresent = true;
        h.session.activate();
        async.elapse(const Duration(seconds: 3));
        expect(h.session.state.value, KeeConnectionState.notDetected);
      });
    });

    test('a following KeeAddonEnabled restarts the handshake as usual', () async {
      h.session.setTokens({'client': 'jwt'});
      h.bridge.linkPresent = true;
      h.session.activate();
      h.sent.clear();
      h.bridge.fireEnabled();
      expect(h.sent, [
        {
          'tokens': {'client': 'jwt'},
        },
        {'features': eventFeaturesOffered},
      ]);
      h.bridge.fireMessage(_ackInit);
      expect(h.session.state.value, KeeConnectionState.connected);
      h.heartbeat.add(null);
      await h.settle();
      expect(h.sent.last, {'ping': true});
    });
  });

  test('dispose releases the bridge and the state', () async {
    await connect();
    h.session.dispose();
    expect(h.bridge.calls.last, 'dispose');
    expect(h.session.state.value, KeeConnectionState.inactive);
  });

  test('nothing is logged at info or above that includes a message, token or secret', () async {
    const tokenMarker = 'TOKEN-MARKER-5521';
    const requestMarker = 'REQUEST-MARKER-7739';
    const replyMarker = 'REPLY-MARKER-1408';
    final logs = <OutputEvent>[];
    void capture(OutputEvent event) => logs.add(event);
    Logger.addOutputListener(capture);
    addTearDown(() => Logger.removeOutputListener(capture));

    h.handler = (request, features) async => '{"id":6,"result":"$replyMarker"}';
    h.session.setTokens({'client': tokenMarker});
    await connect();
    h.bridge.fireMessage('{"id":6,"method":"$requestMarker","params":[]}');
    h.bridge.fireMessage('{"id":7,"method":"Broken","params":["$requestMarker"]}');
    h.bridge.fireEnabled('KeeMessageToPage0.2');
    h.bridge.features = const [];
    h.bridge.fireEnabled('KeeMessageToPage0.3');
    await h.settle();

    final loud = logs.where((e) => e.level.index >= Level.info.index);
    for (final event in loud) {
      for (final line in event.lines) {
        expect(line, isNot(contains(tokenMarker)));
        expect(line, isNot(contains(requestMarker)));
        expect(line, isNot(contains(replyMarker)));
      }
    }
  });
}
