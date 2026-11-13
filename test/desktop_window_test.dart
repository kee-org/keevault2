import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/config/environment_config.dart';
import 'package:keevault/desktop/window_bounds.dart';
import 'package:keevault/desktop/window_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeWindow implements DesktopWindow {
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

  test('the window title carries the stage suffix', () {
    expect(EnvironmentConfig.windowTitle, 'Kee Vault${EnvironmentConfig.nameSuffix}');
  });
}
