import 'dart:async';
import 'dart:io';

import 'package:tray_manager/tray_manager.dart';

import '../config/platform.dart';
import '../logging/logger.dart';
import 'tray_controller.dart';

/// The tray icon on desktop (plan D11), built on `tray_manager` (nativeapi): a StatusNotifierItem on Linux, a status item on
/// macOS and a notification area icon on Windows. Returns null off desktop.
DesktopTray? createDesktopTray() => KeeVaultPlatform.isDesktop ? _ManagedTray() : null;

/// The icon file for this platform, from `assets/tray/` (declared in pubspec.yaml). Windows takes the multi-size .ico, macOS a
/// black template image (the system tints it), Linux a colour PNG.
String get _iconAsset {
  if (KeeVaultPlatform.isWindows) return 'assets/tray/tray_windows.ico';
  if (KeeVaultPlatform.isMacOS) return 'assets/tray/tray_macos_template.png';
  return 'assets/tray/tray_linux.png';
}

class _ManagedTray implements DesktopTray {
  TrayIcon? _icon;
  TrayLabels? _menuLabels;

  // The native objects are kept here: a wrapper that is garbage collected releases its handle, and that removes the icon or
  // the menu item.
  final List<Menu> _menus = [];
  final List<MenuItem> _items = [];
  final List<ListenerId> _listeners = [];

  Future<void> Function()? _onOpen;
  Future<void> Function()? _onLock;
  Future<void> Function()? _onQuit;

  @override
  set onOpen(Future<void> Function() callback) => _onOpen = callback;

  @override
  set onLock(Future<void> Function() callback) => _onLock = callback;

  @override
  set onQuit(Future<void> Function() callback) => _onQuit = callback;

  @override
  Future<bool> get available async {
    if (!TrayManager.instance.isSupported()) return false;
    // A StatusNotifierItem is only visible where something hosts them. GNOME hosts none without its AppIndicator extension,
    // so there the window is minimised instead of hidden.
    if (!KeeVaultPlatform.isLinux) return true;
    return _linuxStatusNotifierHostPresent();
  }

  @override
  Future<void> show(TrayLabels labels) async {
    final icon = _icon ??= _create();
    if (_menuLabels != labels) {
      _buildMenu(icon, labels);
      _menuLabels = labels;
    }
    icon.setTooltip(labels.tooltip);
    if (!icon.setVisible(true)) throw StateError('The desktop would not show the tray icon');
  }

  @override
  Future<void> hide() async {
    _icon?.setVisible(false);
  }

  TrayIcon _create() {
    final image = ImageAsset.fromAsset(_iconAsset);
    if (image == null) throw StateError('The tray icon image is missing: $_iconAsset');
    final icon = TrayIcon.create();
    if (icon == null) throw StateError('The desktop refused to create a tray icon');
    icon.isIconTemplate = KeeVaultPlatform.isMacOS;
    icon.icon = image;
    // Windows reports a left click; Linux panels keep their clicks and open the menu themselves; on macOS the menu opens on
    // a click (see _buildMenu), so the click is not an "open".
    _listeners.add(
      icon.addListener((event) {
        if (event is TrayIconClickedEvent && !KeeVaultPlatform.isMacOS) _fire(() => _onOpen);
      }),
    );
    return icon;
  }

  void _buildMenu(TrayIcon icon, TrayLabels labels) {
    final menu = Menu.create();
    if (menu == null) throw StateError('The desktop refused to create the tray menu');
    _menus.add(menu);
    _addItem(menu, labels.open, () => _onOpen);
    menu.addSeparator();
    _addItem(menu, labels.lock, () => _onLock);
    _addItem(menu, labels.quit, () => _onQuit);
    icon.setContextMenu(menu);
    // Windows: right click opens the menu, a left click opens the window. macOS: a click opens the menu. Linux: the panel
    // decides (the trigger only makes the menu available to it).
    icon.setContextMenuTrigger(KeeVaultPlatform.isMacOS ? ContextMenuTrigger.clicked : ContextMenuTrigger.rightClicked);
  }

  void _addItem(Menu menu, String label, Future<void> Function()? Function() callback) {
    final item = MenuItem.createWithLabelAndType(label, MenuItemType.normal);
    if (item == null) throw StateError('The desktop refused to create a tray menu item');
    _items.add(item);
    _listeners.add(
      item.addListener((event) {
        if (event is MenuItemClickedEvent) _fire(callback);
      }),
    );
    menu.addItem(item);
  }

  /// Runs the callback picked at click time (so a callback set after the menu was built still runs). Errors are logged; the
  /// native click has no one to report them to.
  void _fire(Future<void> Function()? Function() pick) {
    final callback = pick();
    if (callback == null) return;
    unawaited(callback().catchError((Object e, StackTrace st) => l.e('Tray action failed', error: e, stackTrace: st)));
  }

  /// Asks D-Bus whether anything owns the StatusNotifierWatcher name (KDE, or GNOME with the AppIndicator extension). Without
  /// gdbus, or with an error, the answer is no: minimising is the safe fallback.
  Future<bool> _linuxStatusNotifierHostPresent() async {
    try {
      final result = await Process.run('gdbus', [
        'call',
        '--session',
        '--dest',
        'org.freedesktop.DBus',
        '--object-path',
        '/org/freedesktop/DBus',
        '--method',
        'org.freedesktop.DBus.NameHasOwner',
        'org.kde.StatusNotifierWatcher',
      ]);
      return result.exitCode == 0 && '${result.stdout}'.contains('true');
    } catch (e) {
      l.w('Could not ask D-Bus for a StatusNotifierItem host: $e');
      return false;
    }
  }
}
