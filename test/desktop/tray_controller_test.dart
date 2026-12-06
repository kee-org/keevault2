import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/desktop/tray_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A tray that records what it was asked to do. [gate], when set, holds up [show] until it completes, to test queueing.
class _FakeTray implements DesktopTray {
  bool isAvailable = true;
  bool failShow = false;
  int shows = 0;
  int hides = 0;
  Completer<void>? gate;

  @override
  Future<bool> get available async => isAvailable;

  @override
  Future<void> show(TrayLabels labels) async {
    shows++;
    final g = gate;
    if (g != null) await g.future;
    if (failShow) throw StateError('no tray host');
  }

  @override
  Future<void> hide() async => hides++;

  @override
  set onOpen(Future<void> Function() callback) {}

  @override
  set onLock(Future<void> Function() callback) {}

  @override
  set onQuit(Future<void> Function() callback) {}
}

const _labels = TrayLabels(tooltip: 'tip', open: 'Open', lock: 'Lock', quit: 'Quit');

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('TrayController', () {
    late _FakeTray tray;
    late bool wanted;

    TrayController make() => TrayController(tray: tray, wanted: () => wanted, labels: () => _labels);

    setUp(() {
      tray = _FakeTray();
      wanted = true;
    });

    test('shows the icon when wanted, once, and removes it when no longer wanted', () async {
      final controller = make();
      await controller.sync();
      await controller.sync();
      expect(tray.shows, 1);
      expect(controller.shown, isTrue);
      wanted = false;
      await controller.sync();
      expect(tray.hides, 1);
      expect(controller.shown, isFalse);
      await controller.sync();
      expect(tray.hides, 1, reason: 'nothing to remove the second time');
    });

    test('does nothing while not wanted', () async {
      wanted = false;
      final controller = make();
      await controller.sync();
      expect(tray.shows, 0);
      expect(tray.hides, 0);
    });

    test('a failed show leaves the icon not shown and does not throw', () async {
      tray.failShow = true;
      final controller = make();
      await controller.sync();
      expect(controller.shown, isFalse);
      expect(await controller.canHideWindow(), isFalse);
    });

    test('canHideWindow shows the icon if needed and says whether it can be seen', () async {
      final controller = make();
      expect(await controller.canHideWindow(), isTrue);
      expect(tray.shows, 1);
      tray.isAvailable = false;
      expect(await controller.canHideWindow(), isFalse, reason: 'no host: the window is minimised instead');
      expect(tray.shows, 1);
    });

    test('calls are queued, so a concurrent show and remove never interleave', () async {
      tray.gate = Completer<void>();
      final controller = make();
      final first = controller.sync();
      final second = controller.sync();
      expect(tray.shows, 0, reason: 'the first show waits for the gate');
      tray.gate!.complete();
      await Future.wait([first, second]);
      expect(tray.shows, 1);
    });

    test('polling checks the setting until disposed', () async {
      final controller = make();
      controller.startPolling(const Duration(milliseconds: 5));
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(tray.shows, 1);
      wanted = false;
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(tray.hides, 1);
      controller.dispose();
      wanted = true;
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(tray.shows, 1, reason: 'no polling after dispose');
    });
  });

  group('TrayLabels', () {
    test('compare by value', () {
      expect(_labels, const TrayLabels(tooltip: 'tip', open: 'Open', lock: 'Lock', quit: 'Quit'));
      expect(_labels == const TrayLabels(tooltip: 'tip', open: 'Open', lock: 'Lock', quit: 'Exit'), isFalse);
    });
  });

  group('HideNoticeStore', () {
    test('is not dismissed until dismissed, and stays so', () async {
      final store = HideNoticeStore();
      expect(await store.isDismissed(), isFalse);
      await store.dismiss();
      expect(await HideNoticeStore().isDismissed(), isTrue);
    });
  });
}
