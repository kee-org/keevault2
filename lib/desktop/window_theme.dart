import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../config/platform.dart';
import '../logging/logger.dart';

const _channel = MethodChannel('com.keevault.keevault/window_theme');

/// The value the native side understands for [mode]
String windowThemeName(ThemeMode mode) => switch (mode) {
  ThemeMode.light => 'light',
  ThemeMode.dark => 'dark',
  ThemeMode.system => 'system',
};

/// Tells the native window how to draw its title bar (spec 10.4). Only Windows implements the channel; elsewhere, and if the
/// native side is missing, this does nothing.
Future<void> applyWindowTheme(ThemeMode mode, {MethodChannel channel = _channel}) async {
  try {
    await channel.invokeMethod<void>('setMode', windowThemeName(mode));
  } on MissingPluginException {
    // No native support on this platform
  } on PlatformException catch (e) {
    l.w('Could not set the window theme: ${e.message}');
  }
}

/// Keeps a Windows title bar in step with the app's theme setting (system, light or dark): the setting can differ from the
/// system's, and Windows would otherwise follow only the system. Wrap the app with it; it adds nothing to the widget tree
/// and does nothing off Windows.
class WindowThemeSync extends StatefulWidget {
  const WindowThemeSync({super.key, required this.mode, required this.child, this.enabled});

  final ThemeMode mode;
  final Widget child;

  /// Defaults to running on Windows only; tests override it
  final bool? enabled;

  @override
  State<WindowThemeSync> createState() => _WindowThemeSyncState();
}

class _WindowThemeSyncState extends State<WindowThemeSync> {
  bool get _enabled => widget.enabled ?? KeeVaultPlatform.isWindows;

  @override
  void initState() {
    super.initState();
    if (_enabled) unawaited(applyWindowTheme(widget.mode));
  }

  @override
  void didUpdateWidget(WindowThemeSync oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_enabled && oldWidget.mode != widget.mode) unawaited(applyWindowTheme(widget.mode));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
