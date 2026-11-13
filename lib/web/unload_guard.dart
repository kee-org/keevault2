import 'unload_guard_stub.dart' if (dart.library.js_interop) 'unload_guard_web.dart' as impl;

/// Makes the browser ask for confirmation before the tab is closed, reloaded or navigated away while [hasUnsavedChanges]
/// returns true. Does nothing outside the browser.
void installUnloadGuard(bool Function() hasUnsavedChanges) => impl.installUnloadGuard(hasUnsavedChanges);
