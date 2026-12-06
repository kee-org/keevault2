// The tray icon is tray_manager on desktop and nothing elsewhere (the web has no tray). Mobile also reaches the native file
// (dart.library.io) but never creates a tray: createDesktopTray checks for desktop.
export 'tray_platform_stub.dart' if (dart.library.io) 'tray_platform_native.dart';
