import 'dart:js_interop';

import 'package:web/web.dart' as web;

bool _installed = false;

void installUnloadGuard(bool Function() hasUnsavedChanges) {
  if (_installed) return;
  _installed = true;
  web.window.addEventListener(
    'beforeunload',
    ((web.BeforeUnloadEvent event) {
      if (hasUnsavedChanges()) {
        // The text is ignored by modern browsers, which show their own message
        event.preventDefault();
        event.returnValue = '';
      }
    }).toJS,
  );
}
