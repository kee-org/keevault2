import 'page_focus_stub.dart' if (dart.library.js_interop) 'page_focus_web.dart' as impl;

/// Null if the page has focus now, otherwise a future that completes when it next gets focus. Browsers such as Chrome
/// refuse all clipboard access from a page without focus. Always null outside the browser.
Future<void>? whenPageFocused() => impl.whenPageFocused();
