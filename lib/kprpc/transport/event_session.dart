import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../logging/logger.dart';
import '../kprpc_features.dart';
import 'kee_addon_bridge.dart';

/// Handles one JSON-RPC request from the extension with the features the extension offered. Returns the reply text, or
/// null when nothing is sent back (a notification). The coordinator passes the dispatcher with `KprpcSessionKind.event`.
typedef KprpcRequestHandler = Future<String?> Function(String request, List<String> clientFeatures);

/// The default feature list of the event session (the list in `kprpc_features.dart`).
List<String> _defaultEventFeatures() => eventFeaturesOffered;

/// What the toolbar and settings show about the Kee extension (plan K2 step 3).
enum KeeConnectionState {
  /// Another tab holds the active-tab lock, so this tab does not talk to the extension.
  inactive,

  /// The magic span is in the page and the extension has not announced itself yet.
  waiting,

  /// No `KeeAddonEnabled` within the timeout after the span was inserted: Kee is not installed or not running.
  notDetected,

  /// The extension is there but does not offer every feature Kee Vault needs.
  needsUpdate,

  /// The features were sent and the extension has not acknowledged them with `ackinit` yet.
  enabled,

  /// `ackinit` arrived; the heartbeat pings the extension.
  connected,
}

/// The extension's exact `JSON.stringify` output for the two protocol messages (browser-addon `vault.ts`
/// `Background.receive`; Kee Vault 1 `kprpc.ts` compares the same strings). Matched exactly, as Kee Vault 1 does, so a
/// JSON-RPC request is never mistaken for one.
const String _ackInitText = '{"protocol":"ackinit"}';
const String _showGeneratorText = '{"protocol":"showgenerator"}';

/// The web event session of plan section 7.1: the page side of the Kee extension's DOM-event bridge, wire-compatible with
/// Kee Vault 1. Only the tab that holds the active-tab lock runs one (see [activate]).
///
/// Messages to the extension are objects passed to `messageToKeeAddon` (see [KeeAddonBridge.sendToAddon]):
/// `{tokens: {client: jwt}}`, `{tokens: {}}` (signed out), `{features: [...]}`, `{ping: true}`, `{focusRequired: true}`,
/// and `{message: <JSON-RPC text>}` for requests, replies and signals. Messages from the extension are strings: the
/// protocol texts above and JSON-RPC text. Nothing logged here includes message contents or tokens.
class KprpcEventSession {
  KprpcEventSession({
    required this.bridge,
    required this.handleRequest,
    required this.showGenerator,
    required this.buildSignal,
    required this.heartbeat,
    this.notDetectedTimeout = const Duration(seconds: 3),
    List<String> Function()? featuresOffered,
  }) : _featuresOffered = featuresOffered ?? _defaultEventFeatures;

  /// The features sent to the extension after it connects. Read each time, so a change to the passkey setting applies
  /// from the next connection.
  final List<String> Function() _featuresOffered;

  final KeeAddonBridge bridge;
  final KprpcRequestHandler handleRequest;
  final void Function() showGenerator;
  final String Function(int signal) buildSignal;

  /// A broadcast stream. The session subscribes only while the connection is up, and cancels when it goes down.
  final Stream<void> heartbeat;

  /// How long the page waits for `KeeAddonEnabled` after the span is inserted (plan 7.1 step 9).
  final Duration notDetectedTimeout;

  final ValueNotifier<KeeConnectionState> _state = ValueNotifier(KeeConnectionState.inactive);

  /// The connection state, for the UI.
  ValueListenable<KeeConnectionState> get state => _state;

  bool _active = false;
  bool _disposed = false;

  /// Bumped whenever the connection changes, so a reply computed for an old connection is dropped.
  int _epoch = 0;

  /// `{tokens: ...}` as it is sent: null until [setTokens] is first called, then `{client: jwt}` or `{}` when signed out.
  Map<String, Object?>? _tokenMessage;

  /// The features the extension offered, given to the request handler.
  List<String> _clientFeatures = const [];

  Timer? _notDetectedTimer;
  StreamSubscription<void>? _pings;

  bool get _isLive => _state.value == KeeConnectionState.enabled || _state.value == KeeConnectionState.connected;

  /// Called when this tab gets the active-tab lock. Registers the `KeeAddonEnabled` listener before inserting the span
  /// (plan 7.1 step 1; Kee Vault 1 renders the span after its listener is registered, plan 3.3).
  ///
  /// **Re-activation nudge.** The extension injects its link script only once per page load, through `Page.connect()`
  /// (browser-addon `src/vault/vault.ts` 118-139), and that script dispatches `KeeAddonEnabled` only when it runs. If
  /// the link is still in the page (this tab had the lock before, and [KeeAddonBridge.removeMagicSpan] keeps it), the
  /// event will not come again on its own. So after the span is inserted, a single `{ping: true}` is sent as a nudge.
  /// The content script's `Page.receive` (vault.ts 148-154) sends a message with neither `features` nor `tokens` to
  /// `Page.connect()` when it has no session, which re-injects the link. With a stale session the background answers
  /// `SESSION_MISSING` or `SESSION_MISMATCH` (browser-addon `EventSession.ts` 145-163), which reaches the page as a
  /// `VaultProtocol.Error` (vault.ts 249-250, `receiveError` 270-272, `tryHandleErrorLocally` 297-307), and that also calls
  /// `Page.connect()`. Either way `KeeAddonEnabled` fires again and the handshake restarts as usual. The nudge sends no
  /// tokens and no features, and `notDetected` still applies. It is sent only when the link is present, so a first
  /// activation sends nothing.
  void activate() {
    if (_disposed) throw StateError('KprpcEventSession used after dispose');
    if (_active) return;
    _active = true;
    _epoch++;
    bridge.listenForAddonEnabled(_onAddonEnabled);
    _set(KeeConnectionState.waiting);
    _notDetectedTimer?.cancel();
    _notDetectedTimer = Timer(notDetectedTimeout, _onNotDetected);
    bridge.insertMagicSpan();
    if (bridge.isLinkPresent) bridge.sendToAddon({'ping': true});
  }

  /// Called when this tab loses the active-tab lock: removes the span, stops the heartbeat and sends nothing more. The
  /// extension keeps the session until it times out (its 90 s ping rule).
  void deactivate() {
    if (!_active) return;
    _active = false;
    _epoch++;
    _notDetectedTimer?.cancel();
    _notDetectedTimer = null;
    _stopPinging();
    bridge.removeMagicSpan();
    _set(KeeConnectionState.inactive);
  }

  /// The account's client token, or null when signed out. Sent on connection and on every change, and only `client` is
  /// sent (the extension reads nothing else from the tokens). Signing out is `setTokens(null)` or an empty map, which
  /// sends `{tokens: {}}`, as Kee Vault 1 does when its token list is emptied (kee-frontend `User.ts` `parseJWTs`).
  void setTokens(Map<String, String>? tokens) {
    final client = tokens?['client'];
    _tokenMessage = client == null || client.isEmpty ? <String, Object?>{} : <String, Object?>{'client': client};
    if (_isLive) bridge.sendToAddon({'tokens': _tokenMessage});
  }

  /// Sends a signal (`KPRPCListener`, for example DATABASE_OPEN) in the event framing, as `{message: ...}`.
  void sendSignal(int signal) {
    if (_isLive) bridge.sendToAddon({'message': buildSignal(signal)});
  }

  /// Asks the extension to bring this tab forward (`{focusRequired: true}`).
  void requestFocus() {
    if (_isLive) bridge.sendToAddon({'focusRequired': true});
  }

  /// Deactivates, removes every listener and releases the state notifier.
  void dispose() {
    if (_disposed) return;
    deactivate();
    _disposed = true;
    bridge.dispose();
    _state.dispose();
  }

  void _onAddonEnabled(String eventName) {
    if (!_active) return;
    // KeeAddonEnabled again means the extension reconnected: start again from step 2 (plan 7.1 step 8).
    _epoch++;
    _notDetectedTimer?.cancel();
    _notDetectedTimer = null;
    _stopPinging();
    final features = bridge.readSupportedFeatures();
    if (features == null || !keeAddonRequiredFeatures.every(features.contains)) {
      // Kee Vault 1 also required BROWSER_SETTINGS_SYNC (kprpc.ts:518). The plan (section 7.1) does not, so it is not
      // required here; the extension still offers it in eventFeaturesOffered.
      l.w('Kee extension does not offer every feature Kee Vault needs');
      _set(KeeConnectionState.needsUpdate);
      return;
    }
    _clientFeatures = List.unmodifiable(features);
    // The listener must exist before the features go out: the extension may answer during the send.
    bridge.listenForMessages(eventName, _onAddonMessage);
    _set(KeeConnectionState.enabled);
    final tokens = _tokenMessage;
    if (tokens != null) bridge.sendToAddon({'tokens': tokens});
    bridge.sendToAddon({'features': _featuresOffered()});
  }

  void _onNotDetected() {
    _notDetectedTimer = null;
    if (_active && _state.value == KeeConnectionState.waiting) _set(KeeConnectionState.notDetected);
  }

  void _onAddonMessage(String detail) {
    if (!_active || !_isLive) return;
    if (detail == _ackInitText) {
      _set(KeeConnectionState.connected);
      _startPinging();
      return;
    }
    if (detail == _showGeneratorText) {
      showGenerator();
      return;
    }
    unawaited(_answer(detail, _epoch));
  }

  Future<void> _answer(String request, int epoch) async {
    String? reply;
    try {
      reply = await handleRequest(request, _clientFeatures);
    } catch (e) {
      // The type only: the exception may carry parameter values.
      l.e('Kee event session: request handler failed (${e.runtimeType})');
      return;
    }
    if (reply == null || !_active || epoch != _epoch) return;
    bridge.sendToAddon({'message': reply});
  }

  void _startPinging() {
    _stopPinging();
    _pings = heartbeat.listen((_) {
      if (_active && _state.value == KeeConnectionState.connected) bridge.sendToAddon({'ping': true});
    });
  }

  void _stopPinging() {
    final pings = _pings;
    _pings = null;
    if (pings != null) unawaited(pings.cancel());
  }

  void _set(KeeConnectionState next) {
    if (_disposed || _state.value == next) return;
    l.d('Kee connection: ${next.name}');
    _state.value = next;
  }
}
