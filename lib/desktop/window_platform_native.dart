import 'dart:async';
import 'dart:ui' show Offset, Size;

import 'package:flutter/services.dart' show MethodChannel;
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

import '../config/platform.dart';
import 'window_bounds.dart';
import 'window_controller.dart';

/// The `window_manager` implementation. Only created on desktop; Android and iOS never call it.
DesktopWindow? createDesktopWindow() => KeeVaultPlatform.isDesktop ? _ManagedWindow() : null;

/// macOS only: quitting from the menu, the Dock or at logout terminates the application without closing the window, so the
/// native side hands such requests to the same close handling and ends the process only when told to (see AppLifecycle in
/// macos/Runner/MainFlutterWindow.swift).
const _lifecycleChannel = MethodChannel('com.keevault.keevault/app_lifecycle');

class _ManagedWindow with WindowListener implements DesktopWindow {
  Future<void> Function()? _onClose;
  Future<bool> Function()? _onQuit;
  void Function(WindowBounds)? _onBounds;

  @override
  set onCloseRequested(Future<void> Function() callback) => _onClose = callback;

  @override
  set onQuitRequested(Future<bool> Function() callback) => _onQuit = callback;

  @override
  set onBoundsChanged(void Function(WindowBounds bounds) callback) => _onBounds = callback;

  @override
  Future<void> initialize({
    required String title,
    required double minWidth,
    required double minHeight,
    required WindowBounds bounds,
  }) async {
    await windowManager.ensureInitialized();
    final options = WindowOptions(
      size: Size(bounds.width, bounds.height),
      minimumSize: Size(minWidth, minHeight),
      title: title,
    );
    await windowManager.waitUntilReadyToShow(options, () async {
      if (bounds.hasPosition) {
        await windowManager.setPosition(Offset(bounds.x!, bounds.y!));
      } else {
        await windowManager.center();
      }
      await windowManager.show();
      await windowManager.focus();
    });
    // The window only closes when the controller says so
    await windowManager.setPreventClose(true);
    windowManager.addListener(this);
    if (KeeVaultPlatform.isMacOS) {
      _lifecycleChannel.setMethodCallHandler((call) async {
        if (call.method == 'quitRequested') {
          // The answer decides whether the native side lets the termination (logout, Cmd+Q ...) proceed. If anything goes
          // wrong the answer is no: nothing is lost, and the native side has its own timeout.
          final handler = _onQuit;
          if (handler == null) return false;
          try {
            return await handler();
          } catch (_) {
            return false;
          }
        }
        return null;
      });
      await _lifecycleChannel.invokeMethod<void>('ready');
    }
  }

  @override
  Future<List<ScreenArea>> screens() async {
    try {
      final displays = await screenRetriever.getAllDisplays();
      return [
        for (final d in displays)
          ScreenArea(
            d.visiblePosition?.dx ?? 0,
            d.visiblePosition?.dy ?? 0,
            d.visibleSize?.width ?? d.size.width,
            d.visibleSize?.height ?? d.size.height,
          ),
      ];
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> destroy() =>
      KeeVaultPlatform.isMacOS ? _lifecycleChannel.invokeMethod<void>('quit') : windowManager.destroy();

  @override
  Future<bool> isFocused() => windowManager.isFocused();

  @override
  Future<void> focus() async {
    await windowManager.show();
    await windowManager.focus();
  }

  // macOS: hiding keeps the app running and its Dock icon (the window is not closed). A click on the Dock icon does not
  // bring the window back by itself, so the tray menu's Open item is the way back (see tray_platform_native.dart).
  @override
  Future<void> show() => windowManager.show();

  @override
  Future<void> hide() => windowManager.hide();

  @override
  Future<void> minimize() => windowManager.minimize();

  @override
  void onWindowClose() {
    final handler = _onClose;
    if (handler != null) unawaited(handler());
  }

  Future<void> _reportBounds() async {
    if (await windowManager.isMaximized() || await windowManager.isFullScreen() || await windowManager.isMinimized()) {
      return;
    }
    final rect = await windowManager.getBounds();
    _onBounds?.call(WindowBounds(x: rect.left, y: rect.top, width: rect.width, height: rect.height));
  }

  // The "...ed" variants (end of a drag) exist only on Windows and macOS; the continuous ones exist everywhere. The
  // controller waits until the window has stopped changing before it saves anything.
  @override
  void onWindowResize() => unawaited(_reportBounds());

  @override
  void onWindowMove() => unawaited(_reportBounds());
}
