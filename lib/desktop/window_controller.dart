import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import '../logging/logger.dart';
import 'tray_controller.dart';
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

  /// Brings the window to the front (and shows it, if it was hidden)
  Future<void> focus();

  /// Shows a hidden window again, without taking the focus
  Future<void> show();

  /// Whether the window has the keyboard focus. The default says yes, so a window that cannot tell gets no extra
  /// notification (the implementation that can tell overrides it).
  Future<bool> isFocused() async => true;

  /// Hides the window. The process keeps running; on macOS the Dock icon stays (the window is not closed), and on Windows and
  /// Linux the taskbar entry goes. [show] brings it back.
  Future<void> hide();

  /// Minimises the window to the taskbar or Dock
  Future<void> minimize();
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
/// the last run. Closing the window quits by default: the vault is saved and locked the same way as for an idle timeout, the
/// clipboard is cleared, then the process ends. If the vault cannot be saved the user chooses between staying open and
/// quitting without the changes.
///
/// When [closeHides] is true (the SSH agent is enabled and "closing hides" is on, plan D11) closing does the same save, lock
/// and clipboard clearing but then hides the window (or minimises it when there is no tray icon to bring it back), so the
/// agent keeps running. A failed save keeps the window open and says why; it does not offer to quit. Quitting from the tray
/// menu, and an operating system quit request (macOS Cmd+Q, logout), always run the full quit.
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
    this.closeHides = _never,
    this.tray,
    this.trayLabels,
    this.trayPoll = const Duration(seconds: 2),
    HideNoticeStore? hideNotice,
    this.showHideNotice = _neverDismissed,
    this.notSaved = _nothing,
  }) : _hideNotice = hideNotice ?? HideNoticeStore();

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

  /// True when closing the window should hide it instead of quitting. Read at each close, so a settings change applies at once.
  final bool Function() closeHides;

  /// The tray icon that brings the window back, or null where there is none (then closing minimises the window).
  final DesktopTray? tray;

  /// The tray's labels. Required when [tray] is given.
  final TrayLabels Function()? trayLabels;

  /// How often the tray icon is checked against [closeHides]. Null: only when the controller is started (tests).
  final Duration? trayPoll;

  final HideNoticeStore _hideNotice;

  /// Shown the first time the window is shown again after a hide, explaining that the app is still running. Returns true when
  /// the user chose "don't show again".
  final Future<bool> Function() showHideNotice;

  /// Tells the user that a save failed, so the window stayed open (the close or the tray's Lock did nothing else)
  final Future<void> Function() notSaved;

  TrayController? _trayController;
  bool _closing = false;
  bool _explainOnShow = false;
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
    final tray = this.tray;
    if (tray != null) {
      final labels = trayLabels;
      assert(labels != null, 'trayLabels is required with a tray');
      final controller = _trayController = TrayController(tray: tray, wanted: closeHides, labels: labels!);
      tray
        ..onOpen = openFromTray
        ..onLock = lockFromTray
        ..onQuit = quitFromTray;
      await controller.sync();
      final poll = trayPoll;
      if (poll != null) controller.startPolling(poll);
    }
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

  /// The window's close button: hides the window when [closeHides] says so, else runs the quit handling and ends the process.
  Future<void> handleCloseRequested() async {
    if (closeHides()) {
      await _hideAfterSave();
      return;
    }
    await _quitAfterSave();
  }

  /// The tray menu's Quit: the full quit, the same as the operating system's quit request except that this side ends it.
  Future<void> quitFromTray() => _quitAfterSave();

  /// The tray menu's Open, and a click on the tray icon: shows the window and, the first time after a hide, explains that the
  /// app is still running (unless the user chose not to see that again).
  Future<void> openFromTray() async {
    await window.show();
    await window.focus();
    if (!_explainOnShow) return;
    _explainOnShow = false;
    try {
      if (await showHideNotice()) await _hideNotice.dismiss();
    } catch (e) {
      l.w('The hide explanation could not be shown: $e');
    }
  }

  /// The tray menu's Lock: saves and locks like closing does, but the window stays where it is. If the save fails the window
  /// is shown and the user is told why.
  Future<void> lockFromTray() async {
    if (_closing) return;
    _closing = true;
    try {
      await _saveAndLockOrKeepOpen();
    } finally {
      _closing = false;
    }
  }

  Future<void> _quitAfterSave() async {
    if (await _prepareToQuit()) await window.destroy();
  }

  /// Closing while [closeHides] is on: save, lock, clear the clipboard, then hide the window (or minimise it when the tray icon
  /// cannot be shown). A failed save keeps the window open. Nothing is offered that would discard changes.
  Future<void> _hideAfterSave() async {
    if (_closing) return;
    _closing = true;
    try {
      if (!await _saveAndLockOrKeepOpen()) return;
      try {
        await discardSecrets();
      } catch (e) {
        l.w('Clearing secrets before hiding failed: $e');
      }
      await flushBounds();
      final tray = _trayController;
      if (tray != null && await tray.canHideWindow()) {
        await window.hide();
        if (!await _hideNotice.isDismissed()) _explainOnShow = true;
      } else {
        await window.minimize();
      }
    } catch (e, st) {
      l.e('Hiding the window failed', error: e, stackTrace: st);
    } finally {
      _closing = false;
    }
  }

  /// Saves and locks. If that fails the window is shown and [notSaved] says so. True when the vault is saved and locked.
  Future<bool> _saveAndLockOrKeepOpen() async {
    var clean = false;
    try {
      clean = await lockAndSave();
    } catch (e, st) {
      l.e('Locking failed', error: e, stackTrace: st);
    }
    if (!clean) {
      await window.focus();
      try {
        await notSaved();
      } catch (e) {
        l.w('Could not show the save failure: $e');
      }
    }
    return clean;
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
    _trayController?.dispose();
  }
}

bool _never() => false;

Future<bool> _neverDismissed() async => false;

Future<void> _nothing() async {}
