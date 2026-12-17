import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

Completer<void>? _waiting;

Future<void>? whenPageFocused() {
  if (web.document.hasFocus()) return null;
  var waiting = _waiting;
  if (waiting == null) {
    final completer = waiting = _waiting = Completer<void>();
    web.window.addEventListener(
      'focus',
      ((web.Event _) {
        _waiting = null;
        completer.complete();
      }).toJS,
      web.AddEventListenerOptions(once: true),
    );
  }
  return waiting.future;
}
