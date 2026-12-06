import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import '../logging/logger.dart';

/// The notification area (Windows, Linux) or menu bar (macOS) icon that keeps Kee Vault running when its window is hidden
/// (plan D11). The native implementation is `tray_manager` (`tray_platform_native.dart`); tests use a fake. Only the icon and
/// its menu are here: deciding when the icon is shown is [TrayController], and what closing does is in
/// `DesktopWindowController`.
abstract interface class DesktopTray {
  /// Whether the user can see the icon. On Linux this asks the desktop for a StatusNotifierItem host (KDE, and GNOME with
  /// the AppIndicator extension); without one the icon is not shown, so the window is minimised instead of hidden.
  /// Checked each time it matters, because the host may appear or go away while the app runs.
  Future<bool> get available;

  /// Shows the icon with its tooltip and menu. Calling it again while the icon is shown updates the labels.
  Future<void> show(TrayLabels labels);

  /// Removes the icon from the desktop
  Future<void> hide();

  /// The menu's "Open" item, and a left click where the platform reports one (Windows)
  set onOpen(Future<void> Function() callback);

  /// The menu's "Lock" item
  set onLock(Future<void> Function() callback);

  /// The menu's "Quit" item
  set onQuit(Future<void> Function() callback);
}

/// The words the tray shows. They come from the localisation, so the controller asks for them each time it shows the icon.
class TrayLabels {
  const TrayLabels({required this.tooltip, required this.open, required this.lock, required this.quit});

  final String tooltip;
  final String open;
  final String lock;
  final String quit;

  @override
  bool operator ==(Object other) =>
      other is TrayLabels && other.tooltip == tooltip && other.open == open && other.lock == lock && other.quit == quit;

  @override
  int get hashCode => Object.hash(tooltip, open, lock, quit);
}

/// Whether the first-time explanation of hiding ("still running in the tray") has been turned off with "don't show again".
/// Kept in SharedPreferences, like the window position.
class HideNoticeStore {
  HideNoticeStore({this.key = 'sshAgentTrayHideNoticeDismissed'});

  final String key;

  Future<bool> isDismissed() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(key) ?? false;
  }

  Future<void> dismiss() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, true);
  }
}

/// Shows and removes the tray icon so that it matches [wanted] (the agent is enabled and closing hides). Calls to the
/// tray are queued, so a poll and a close never interleave. The icon is only shown while wanted: when the setting changes
/// it follows within one poll, and closing checks it straight away.
class TrayController {
  TrayController({required this.tray, required this.wanted, required this.labels});

  final DesktopTray tray;

  /// True while the window should hide instead of quitting
  final bool Function() wanted;

  /// The labels to show the icon with
  final TrayLabels Function() labels;

  bool _shown = false;
  Timer? _poll;
  Future<void> _queue = Future<void>.value();

  /// Whether the icon is currently shown by this controller
  bool get shown => _shown;

  /// Checks [wanted] every [interval] until [dispose]
  void startPolling(Duration interval) {
    _poll?.cancel();
    _poll = Timer.periodic(interval, (_) => unawaited(sync()));
  }

  /// Shows the icon if [wanted] and removes it if not
  Future<void> sync() => _enqueue(() async {
    if (wanted()) {
      if (!_shown) await _showIcon();
    } else if (_shown) {
      await _hideIcon();
    }
  });

  /// Called before the window is hidden: makes sure the icon is there, and says whether it can be seen (so the window may
  /// be hidden). False means the window should be minimised instead.
  Future<bool> canHideWindow() => _enqueue(() async {
    if (!_shown) await _showIcon();
    if (!_shown) return false;
    try {
      return await tray.available;
    } catch (e) {
      l.w('Could not ask the desktop whether the tray is available: $e');
      return false;
    }
  });

  void dispose() {
    _poll?.cancel();
    _poll = null;
  }

  Future<void> _showIcon() async {
    try {
      await tray.show(labels());
      _shown = true;
    } catch (e, st) {
      _shown = false;
      l.e('The tray icon could not be shown', error: e, stackTrace: st);
    }
  }

  Future<void> _hideIcon() async {
    try {
      await tray.hide();
    } catch (e) {
      l.w('The tray icon could not be hidden: $e');
    }
    _shown = false;
  }

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final next = _queue.then((_) => action());
    _queue = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }
}
