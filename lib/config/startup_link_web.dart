import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// The choice made on the first-visit page (web/flutter_bootstrap.js), for example `#dest=register`. It is passed here
/// rather than in the address bar because Flutter's history handling would put a fragment back after it was taken.
@JS('kvStartupChoice')
external JSString? _startupChoice;

@JS('kvStartupChoice')
external set _startupChoiceSetter(JSString? value);

String? takeWindowFragment() {
  final hash = web.window.location.hash;
  if (hash.isNotEmpty) {
    // Replace rather than assign so the token is not kept in the history either
    web.window.history.replaceState(null, '', web.window.location.pathname + web.window.location.search);
    return hash;
  }
  final choice = _startupChoice?.toDart;
  if (choice == null || choice.isEmpty) return null;
  _startupChoiceSetter = null;
  return choice;
}
