import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'kee_addon_bridge.dart';

KeeAddonBridge createKeeAddonBridge() => _WebKeeAddonBridge();

// The page globals. Read through @JS, because they are properties of window and may be undefined.
@JS('KeeAddonSupportedFeatures')
external JSAny? get _supportedFeatures;

@JS('messageToKeeAddon')
external JSAny? get _messageToKeeAddon;

const _magicSpanId = 'keeVaultMagic_existsHere';
const _addonEnabledEvent = 'KeeAddonEnabled';

/// The page side of the extension bridge, as `lib/linkContentScriptToKeeVaultWebsite.js` expects it. Everything is done
/// through DOM APIs: the page's Trusted Types policy forbids string-to-HTML sinks (web_hosting/headers.js).
class _WebKeeAddonBridge implements KeeAddonBridge {
  web.EventListener? _enabledListener;
  web.EventListener? _messageListener;
  String? _messageEventName;
  web.Element? _span;

  @override
  void listenForAddonEnabled(void Function(String eventName) onEnabled) {
    final previous = _enabledListener;
    if (previous != null) web.document.removeEventListener(_addonEnabledEvent, previous);
    final listener = ((web.Event event) {
      final detail = (event as web.CustomEvent).detail;
      if (detail != null && detail.typeofEquals('string')) onEnabled((detail as JSString).toDart);
    }).toJS;
    _enabledListener = listener;
    web.document.addEventListener(_addonEnabledEvent, listener);
  }

  @override
  void listenForMessages(String eventName, void Function(String detail) onMessage) {
    _removeMessageListener();
    final listener = ((web.Event event) {
      final detail = (event as web.CustomEvent).detail;
      if (detail != null && detail.typeofEquals('string')) onMessage((detail as JSString).toDart);
    }).toJS;
    _messageEventName = eventName;
    _messageListener = listener;
    web.document.addEventListener(eventName, listener);
  }

  void _removeMessageListener() {
    final name = _messageEventName;
    final listener = _messageListener;
    if (name != null && listener != null) web.document.removeEventListener(name, listener);
    _messageEventName = null;
    _messageListener = null;
  }

  @override
  List<String>? readSupportedFeatures() {
    final value = _supportedFeatures;
    if (value == null || !value.isA<JSArray<JSAny?>>()) return null;
    return [
      for (final item in (value as JSArray<JSAny?>).toDart)
        if (item != null && item.typeofEquals('string')) (item as JSString).toDart,
    ];
  }

  @override
  void sendToAddon(Map<String, Object?> message) {
    final function = _messageToKeeAddon;
    if (function == null || !function.typeofEquals('function')) return;
    (function as JSFunction).callAsFunction(globalContext, message.jsify());
  }

  @override
  bool get isLinkPresent {
    final function = _messageToKeeAddon;
    return function != null && function.typeofEquals('function');
  }

  @override
  void insertMagicSpan() {
    removeMagicSpan();
    final span = web.document.createElement('span');
    span.id = _magicSpanId;
    span.setAttribute('hidden', '');
    web.document.body?.appendChild(span);
    _span = span;
  }

  @override
  void removeMagicSpan() {
    _span?.remove();
    _span = null;
    web.document.getElementById(_magicSpanId)?.remove();
  }

  @override
  void dispose() {
    final previous = _enabledListener;
    if (previous != null) web.document.removeEventListener(_addonEnabledEvent, previous);
    _enabledListener = null;
    _removeMessageListener();
    removeMagicSpan();
  }
}
