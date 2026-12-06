import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/config/environment_config.dart';
import 'package:keevault/desktop/window_bounds.dart';
import 'package:keevault/desktop/tray_controller.dart';
import 'package:keevault/desktop/window_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeWindow implements DesktopWindow {
  @override
  Future<bool> isFocused() async => true;

  List<ScreenArea> screenAreas = const [ScreenArea(0, 0, 1920, 1080)];
  String? title;
  double? minWidth;
  double? minHeight;
  WindowBounds? bounds;
  int destroyed = 0;
  int focused = 0;
  Future<void> Function()? close;
  Future<bool> Function()? quit;
  void Function(WindowBounds)? moved;

  @override
  Future<void> initialize({
    required String title,
    required double minWidth,
    required double minHeight,
    required WindowBounds bounds,
  }) async {
    this.title = title;
    this.minWidth = minWidth;
    this.minHeight = minHeight;
    this.bounds = bounds;
  }

  @override
  Future<List<ScreenArea>> screens() async => screenAreas;

  @override
  set onCloseRequested(Future<void> Function() callback) => close = callback;

  @override
  set onQuitRequested(Future<bool> Function() callback) => quit = callback;

  @override
  set onBoundsChanged(void Function(WindowBounds bounds) callback) => moved = callback;

  @override
  Future<void> destroy() async => destroyed++;

  @override
  Future<void> focus() async => focused++;

  int shown = 0;
  int hidden = 0;
  int minimized = 0;

  @override
  Future<void> show() async => shown++;

  @override
  Future<void> hide() async => hidden++;

  @override
  Future<void> minimize() async => minimized++;
}

class _FakeTray implements DesktopTray {
  bool isAvailable = true;
  int shows = 0;
  int hides = 0;
  TrayLabels? labels;
  Future<void> Function()? open;
  Future<void> Function()? lock;
  Future<void> Function()? quit;

  @override
  Future<bool> get available async => isAvailable;

  @override
  Future<void> show(TrayLabels labels) async {
    shows++;
    this.labels = labels;
  }

  @override
  Future<void> hide() async => hides++;

  @override
  set onOpen(Future<void> Function() callback) => open = callback;

  @override
  set onLock(Future<void> Function() callback) => lock = callback;

  @override
  set onQuit(Future<void> Function() callback) => quit = callback;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('WindowBounds', () {
    const screens = [ScreenArea(0, 0, 1920, 1080)];

    test('round trips through text, with and without a position', () {
      const a = WindowBounds(x: 10, y: 20, width: 900, height: 700);
      expect(WindowBounds.tryParse(a.toString()), a);
      const b = WindowBounds(width: 900, height: 700);
      expect(WindowBounds.tryParse(b.toString()), b);
      expect(WindowBounds.tryParse('garbage'), isNull);
      expect(WindowBounds.tryParse('1,2,-5,10'), isNull);
      expect(WindowBounds.tryParse(null), isNull);
    });

    test('is raised to the minimum size and limited to the biggest screen', () {
      final tiny = const WindowBounds(
        x: 0,
        y: 0,
        width: 100,
        height: 100,
      ).sanitized(minWidth: 400, minHeight: 600, screens: screens);
      expect((tiny.width, tiny.height), (400, 600));
      final huge = const WindowBounds(
        x: 0,
        y: 0,
        width: 9000,
        height: 9000,
      ).sanitized(minWidth: 400, minHeight: 600, screens: screens);
      expect((huge.width, huge.height), (1920, 1080));
    });

    test('loses a position that is no longer on any screen but keeps one that is', () {
      expect(
        const WindowBounds(
          x: 3000,
          y: 100,
          width: 800,
          height: 700,
        ).sanitized(minWidth: 400, minHeight: 600, screens: screens).hasPosition,
        isFalse,
      );
      expect(
        const WindowBounds(
          x: 300,
          y: 100,
          width: 800,
          height: 700,
        ).sanitized(minWidth: 400, minHeight: 600, screens: screens).hasPosition,
        isTrue,
      );
    });
  });

  group('DesktopWindowController', () {
    late _FakeWindow window;
    late int lockCalls;
    late bool lockResult;
    late bool quitAnyway;
    late int confirmCalls;
    late int discards;

    DesktopWindowController make() => DesktopWindowController(
      window: window,
      store: WindowBoundsStore(),
      title: 'Kee Vault (beta)',
      lockAndSave: () async {
        lockCalls++;
        return lockResult;
      },
      confirmQuitAnyway: () async {
        confirmCalls++;
        return quitAnyway;
      },
      discardSecrets: () async => discards++,
      saveDelay: const Duration(milliseconds: 10),
    );

    setUp(() {
      window = _FakeWindow();
      lockCalls = 0;
      confirmCalls = 0;
      discards = 0;
      lockResult = true;
      quitAnyway = false;
    });

    test('starts with the title, minimum 400x600 and default 1200x800', () async {
      await make().start();
      expect(window.title, 'Kee Vault (beta)');
      expect((window.minWidth, window.minHeight), (400, 600));
      expect((window.bounds!.width, window.bounds!.height), (1200, 800));
      expect(window.bounds!.hasPosition, isFalse);
    });

    test('restores the saved size and position', () async {
      SharedPreferences.setMockInitialValues({'desktopWindowBounds': '50.0,60.0,1000.0,700.0'});
      await make().start();
      expect(window.bounds, const WindowBounds(x: 50, y: 60, width: 1000, height: 700));
    });

    test('saves moves and resizes (debounced) and restores them next time', () async {
      final controller = make();
      await controller.start();
      window.moved!(const WindowBounds(x: 1, y: 2, width: 500, height: 650));
      window.moved!(const WindowBounds(x: 5, y: 6, width: 900, height: 700));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      final next = _FakeWindow();
      await DesktopWindowController(
        window: next,
        store: WindowBoundsStore(),
        title: 't',
        lockAndSave: () async => true,
        confirmQuitAnyway: () async => true,
        discardSecrets: () async {},
      ).start();
      expect(next.bounds, const WindowBounds(x: 5, y: 6, width: 900, height: 700));
    });

    test('close saves and locks, then ends the process without asking', () async {
      final controller = make();
      await controller.start();
      await window.close!();
      expect(lockCalls, 1);
      expect(confirmCalls, 0);
      expect(discards, 0);
      expect(window.destroyed, 1);
    });

    test('housekeeping runs before the process ends, but not when the user keeps the window open', () async {
      var housekeeping = 0;
      final controller = DesktopWindowController(
        window: window,
        store: WindowBoundsStore(),
        title: 't',
        lockAndSave: () async => lockResult,
        confirmQuitAnyway: () async => quitAnyway,
        discardSecrets: () async {},
        beforeExit: () async => housekeeping++,
      );
      await controller.start();
      lockResult = false;
      quitAnyway = false;
      await window.close!();
      expect(housekeeping, 0);
      lockResult = true;
      await window.close!();
      expect(housekeeping, 1);
      expect(window.destroyed, 1);
    });

    test('a failed save asks, and keeping the window open leaves everything as it was', () async {
      lockResult = false;
      quitAnyway = false;
      await make().start();
      await window.close!();
      expect(confirmCalls, 1);
      expect(window.destroyed, 0);
      expect(discards, 0);
      // and a later close works normally
      lockResult = true;
      await window.close!();
      expect(window.destroyed, 1);
    });

    test('a failed save can be abandoned: secrets are cleared and the process ends', () async {
      lockResult = false;
      quitAnyway = true;
      await make().start();
      await window.close!();
      expect(discards, 1);
      expect(window.destroyed, 1);
      expect(window.focused, 1);
    });

    test(
      'an operating system quit request answers true after a clean save and does not end the process itself',
      () async {
        await make().start();
        expect(await window.quit!(), isTrue);
        expect(lockCalls, 1);
        expect(confirmCalls, 0);
        expect(window.destroyed, 0, reason: 'the native side ends the process when the answer is true');
      },
    );

    test('a quit request answers false when the user keeps the window open after a failed save', () async {
      lockResult = false;
      quitAnyway = false;
      await make().start();
      expect(await window.quit!(), isFalse);
      expect(confirmCalls, 1);
      expect(discards, 0);
      expect(window.destroyed, 0);
      // Asking again starts over
      lockResult = true;
      expect(await window.quit!(), isTrue);
    });

    test('a quit request answers true after quit anyway, having cleared the secrets', () async {
      lockResult = false;
      quitAnyway = true;
      await make().start();
      expect(await window.quit!(), isTrue);
      expect(discards, 1);
      expect(window.destroyed, 0);
    });

    test('a quit request while another close is being handled answers false and does not save twice', () async {
      await make().start();
      final first = window.close!();
      final second = window.quit!();
      expect(await second, isFalse);
      await first;
      expect(lockCalls, 1);
      expect(window.destroyed, 1);
    });

    test('an exception while locking is treated as a failed save', () async {
      final controller = DesktopWindowController(
        window: window,
        store: WindowBoundsStore(),
        title: 't',
        lockAndSave: () async => throw StateError('boom'),
        confirmQuitAnyway: () async {
          confirmCalls++;
          return false;
        },
        discardSecrets: () async {},
      );
      await controller.start();
      await window.close!();
      expect(confirmCalls, 1);
      expect(window.destroyed, 0);
    });

    test('a second close request while the first is being handled is ignored', () async {
      await make().start();
      final first = window.close!();
      final second = window.close!();
      await Future.wait([first, second]);
      expect(lockCalls, 1);
      expect(window.destroyed, 1);
    });
  });

  group('DesktopWindowController with the tray (closing hides while the SSH agent runs)', () {
    late _FakeWindow window;
    late _FakeTray tray;
    late int lockCalls;
    late bool lockResult;
    late bool quitAnyway;
    late int confirmCalls;
    late int discards;
    late bool closesToTray;
    late int notSavedCalls;
    late int noticeCalls;
    late bool dontShowAgainChoice;

    DesktopWindowController make({bool withTray = true}) => DesktopWindowController(
      window: window,
      store: WindowBoundsStore(),
      title: 'Kee Vault',
      lockAndSave: () async {
        lockCalls++;
        return lockResult;
      },
      confirmQuitAnyway: () async {
        confirmCalls++;
        return quitAnyway;
      },
      discardSecrets: () async => discards++,
      saveDelay: const Duration(milliseconds: 10),
      closeHides: () => closesToTray,
      tray: withTray ? tray : null,
      trayLabels: () => const TrayLabels(tooltip: 'tip', open: 'Open', lock: 'Lock', quit: 'Quit'),
      trayPoll: null,
      showHideNotice: () async {
        noticeCalls++;
        return dontShowAgainChoice;
      },
      notSaved: () async => notSavedCalls++,
    );

    setUp(() {
      window = _FakeWindow();
      tray = _FakeTray();
      lockCalls = 0;
      confirmCalls = 0;
      discards = 0;
      notSavedCalls = 0;
      noticeCalls = 0;
      lockResult = true;
      quitAnyway = false;
      closesToTray = true;
      dontShowAgainChoice = false;
    });

    test('the tray icon is shown on start while closing hides, with its labels', () async {
      await make().start();
      expect(tray.shows, 1);
      expect(tray.labels?.open, 'Open');
      expect(tray.hides, 0);
    });

    test('the tray icon is not shown while closing quits', () async {
      closesToTray = false;
      await make().start();
      expect(tray.shows, 0);
    });

    test('close saves, locks and clears the clipboard, then hides the window and does not quit', () async {
      await make().start();
      await window.close!();
      expect(lockCalls, 1);
      expect(discards, 1);
      expect(window.hidden, 1);
      expect(window.minimized, 0);
      expect(window.destroyed, 0);
      expect(confirmCalls, 0);
    });

    test('close minimises instead of hiding when the tray icon is not available', () async {
      tray.isAvailable = false;
      await make().start();
      await window.close!();
      expect(lockCalls, 1);
      expect(discards, 1);
      expect(window.hidden, 0);
      expect(window.minimized, 1);
      expect(window.destroyed, 0);
    });

    test('close minimises when there is no tray at all', () async {
      await make(withTray: false).start();
      await window.close!();
      expect(window.hidden, 0);
      expect(window.minimized, 1);
      expect(window.destroyed, 0);
    });

    test('close quits, as before, when closing does not hide', () async {
      closesToTray = false;
      await make().start();
      await window.close!();
      expect(lockCalls, 1);
      expect(window.hidden, 0);
      expect(window.minimized, 0);
      expect(window.destroyed, 1);
    });

    test('a failed save on close keeps the window open, says why, and never offers to quit', () async {
      lockResult = false;
      quitAnyway = true;
      await make().start();
      await window.close!();
      expect(notSavedCalls, 1);
      expect(confirmCalls, 0, reason: 'quit anyway is not offered when hiding');
      expect(discards, 0);
      expect(window.hidden, 0);
      expect(window.minimized, 0);
      expect(window.destroyed, 0);
      expect(window.focused, 1);
      // a later close, once the save works, hides
      lockResult = true;
      await window.close!();
      expect(window.hidden, 1);
    });

    test('an operating system quit request still quits and is not turned into a hide', () async {
      await make().start();
      expect(await window.quit!(), isTrue);
      expect(lockCalls, 1);
      expect(window.hidden, 0);
      expect(window.destroyed, 0, reason: 'the native side ends the process when the answer is true');
    });

    test('an operating system quit request after a failed save asks, as before', () async {
      lockResult = false;
      quitAnyway = false;
      await make().start();
      expect(await window.quit!(), isFalse);
      expect(confirmCalls, 1);
      expect(window.hidden, 0);
    });

    test('the tray Quit runs the full quit: save, lock, and end the process', () async {
      await make().start();
      await tray.quit!();
      expect(lockCalls, 1);
      expect(window.hidden, 0);
      expect(window.destroyed, 1);
    });

    test('the tray Quit asks quit anyway after a failed save, and discards only when told to', () async {
      lockResult = false;
      quitAnyway = false;
      await make().start();
      await tray.quit!();
      expect(confirmCalls, 1);
      expect(window.destroyed, 0);
      quitAnyway = true;
      await tray.quit!();
      expect(discards, 1);
      expect(window.destroyed, 1);
    });

    test('the tray Lock saves and locks but leaves the window where it is', () async {
      await make().start();
      await tray.lock!();
      expect(lockCalls, 1);
      expect(window.hidden, 0);
      expect(window.minimized, 0);
      expect(window.destroyed, 0);
      expect(discards, 0);
    });

    test('the tray Lock with a failed save shows the window and says why', () async {
      lockResult = false;
      await make().start();
      await tray.lock!();
      expect(window.focused, 1);
      expect(notSavedCalls, 1);
      expect(window.destroyed, 0);
    });

    test('the tray Open shows the window', () async {
      await make().start();
      await window.close!();
      await tray.open!();
      expect(window.shown, 1);
      expect(window.focused, 1);
    });

    test('the first time the window is shown again after a hide, the explanation is shown once', () async {
      await make().start();
      await window.close!();
      expect(noticeCalls, 0, reason: 'the explanation waits until the window comes back');
      await tray.open!();
      expect(noticeCalls, 1);
      await window.close!();
      await tray.open!();
      expect(noticeCalls, 2, reason: 'without "don\'t show again" it comes back after the next hide');
    });

    test('"don\'t show again" stops the explanation for good', () async {
      dontShowAgainChoice = true;
      await make().start();
      await window.close!();
      await tray.open!();
      expect(noticeCalls, 1);
      await window.close!();
      await tray.open!();
      expect(noticeCalls, 1);
    });

    test('opening the window without a hide shows no explanation', () async {
      await make().start();
      await tray.open!();
      expect(noticeCalls, 0);
    });

    test('a minimised window (no tray) does not trigger the explanation', () async {
      tray.isAvailable = false;
      await make().start();
      await window.close!();
      await tray.open!();
      expect(noticeCalls, 0);
    });

    test('a quit request while a hide is being handled is ignored', () async {
      await make().start();
      final first = window.close!();
      expect(await window.quit!(), isFalse);
      await first;
      expect(lockCalls, 1);
      expect(window.destroyed, 0);
    });
  });

  test('the window title carries the stage suffix', () {
    expect(EnvironmentConfig.windowTitle, 'Kee Vault${EnvironmentConfig.nameSuffix}');
  });
}
