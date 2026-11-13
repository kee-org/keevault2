import 'package:web/web.dart' as web;

/// The browser's idea of whether there is a network connection (`navigator.onLine`). It can be wrong in both directions
/// but a request that fails while this is true is most likely blocked by something other than a lack of connectivity.
bool? get browserIsOnline => web.window.navigator.onLine;
