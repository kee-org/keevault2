import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import '../logging/logger.dart';
import 'window_bounds.dart';

/// What the controller needs from the native window. The implementation is `window_manager`
/// (`window_platform_native.dart`); tests use a fake.
abstract class DesktopWindow {
  /// Applies the title, the minimum size and the size (and position, when given) and shows the window. After this the
  /// window does not close by itself: close requests arrive through [onCloseRequested].
  Future<void> initialize({
    required String title,
    required double minWidth,
    required double minHeight,
    required WindowBounds bounds,
  });

  /// The usable rectangles of the connected screens
  Future<List<ScreenArea>> screens();

  /// Called when the user asks to close the window
  set onCloseRequested(Future<void> Function() callback);

  /// Called when the operating system asks the application to quit without closing the window (macOS: Cmd+Q, the Dock menu,
  /// logout or shutdown). The answer is whether the quit may go ahead; the native side ends the process itself when it is
  /// true, so the callback must not call [destroy].
  set onQuitRequested(Future<bool> Function() callback);

  /// Called after the user has moved or resized the window (not while maximized or full screen)
  set onBoundsChanged(void Function(WindowBounds bounds) callback);

  /// Ends the process
  Future<void> destroy();

  /// Brings the window to the front
  Future<void> focus();
}

/// Window size and position are kept across runs.
class WindowBoundsStore {
  WindowBoundsStore({this.key = 'desktopWindowBounds'});

  final String key;

  Future<WindowBounds?> load() async {
    final prefs = await SharedPreferences.getInstance();
    return WindowBounds.tryParse(prefs.getString(key));
  }

  Future<void> save(WindowBounds bounds) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, bounds.toString());
  }
}

/// Desktop window management (spec 9.1): a title with the stage, minimum and default sizes, size and position restored from
/// the last run, and close means quit (there is no tray): the vault is saved and locked the same way as for an idle
/// timeout, the clipboard is cleared, then the process ends. If the vault cannot be saved the user chooses between staying
/// open and quitting without the changes.
class DesktopWindowController {
  DesktopWindowController({
    required this.window,
    required this.store,
    required this.title,
    required this.lockAndSave,
    required this.confirmQuitAnyway,
    required this.discardSecrets,
    this.beforeExit = _nothing,
    this.minWidth = 400,
    this.minHeight = 600,
    this.defaultWidth = 1200,
    this.defaultHeight = 800,
    this.saveDelay = const Duration(milliseconds: 600),
  });

  final DesktopWindow window;
  final WindowBoundsStore store;
  final String title;

  /// Saves any changes locally and locks the vault. Returns false if it could not (the vault stays open).
  final Future<bool> Function() lockAndSave;

  /// Asks "Quit anyway (discard changes)?". True to quit.
  final Future<bool> Function() confirmQuitAnyway;

  /// Clears the clipboard and anything else that should not outlive the process, when quitting without a clean lock
  final Future<void> Function() discardSecrets;

  /// Runs once the decision to quit has been made, on every way out (clean or not): housekeeping such as removing temporary copies of
  /// attachments that were opened in other programs.
  final Future<void> Function() beforeExit;

  final double minWidth;
  final double minHeight;
  final double defaultWidth;
  final double defaultHeight;
  final Duration saveDelay;

  bool _closing = false;
  Timer? _saveTimer;
  WindowBounds? _pendingBounds;

  Future<void> start() async {
    final screens = await window.screens();
    final saved = await store.load();
    final bounds = (saved ?? WindowBounds(width: defaultWidth, height: defaultHeight)).sanitized(
      minWidth: minWidth,
      minHeight: minHeight,
      screens: screens,
    );
    window.onCloseRequested = handleCloseRequested;
    window.onQuitRequested = handleQuitRequested;
    window.onBoundsChanged = _boundsChanged;
    await window.initialize(title: title, minWidth: minWidth, minHeight: minHeight, bounds: bounds);
  }

  void _boundsChanged(WindowBounds bounds) {
    _pendingBounds = bounds;
    _saveTimer?.cancel();
    _saveTimer = Timer(saveDelay, () => unawaited(flushBounds()));
  }

  Future<void> flushBounds() async {
    _saveTimer?.cancel();
    final bounds = _pendingBounds;
    _pendingBounds = null;
    if (bounds == null) return;
    try {
      await store.save(bounds);
    } catch (e) {
      l.w('Could not save the window position: $e');
    }
  }

  /// The window's close button: run the quit handling and end the process.
  Future<void> handleCloseRequested() async {
    if (await _prepareToQuit()) await window.destroy();
  }

  /// The operating system's quit request (see [DesktopWindow.onQuitRequested]): the same handling, but the process is ended
  /// by the native side if the answer is true.
  Future<bool> handleQuitRequested() => _prepareToQuit();

  /// Saves and locks, asking "Quit anyway?" if that fails. True if the process may end now. Only one such attempt runs at a
  /// time: a second request while the first is being handled gets false (a second click on the close button must not start
  /// a second save, and the first attempt decides what happens).
  Future<bool> _prepareToQuit() async {
    if (_closing) return false;
    _closing = true;
    try {
      var clean = false;
      try {
        clean = await lockAndSave();
      } catch (e, st) {
        l.e('Locking before quit failed', error: e, stackTrace: st);
      }
      if (!clean) {
        await window.focus();
        if (!await confirmQuitAnyway()) {
          _closing = false;
          return false;
        }
        await discardSecrets();
      }
      await flushBounds();
      try {
        await beforeExit();
      } catch (e) {
        l.w('Housekeeping before quitting failed: $e');
      }
      // _closing stays true: the process is ending
      return true;
    } catch (e, st) {
      l.e('Preparing to quit failed', error: e, stackTrace: st);
      _closing = false;
      return false;
    }
  }

  void dispose() {
    _saveTimer?.cancel();
  }
}

Future<void> _nothing() async {}
