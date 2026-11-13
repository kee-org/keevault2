import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/web/app_update_controller.dart';
import 'package:keevault/web/app_update_platform.dart';

/// The browser's service worker state, as the controller sees it
class _FakePlatform implements AppUpdatePlatform {
  _FakePlatform({this.ownBuildId});

  final controller = StreamController<String?>.broadcast();

  /// The waiting worker's answer to getBuildId; null when there is none or it does not answer (Kee Vault 1, rollback)
  String? waiting;

  /// Whether the waiting worker would take over when asked (it is the only tab)
  bool alone = true;
  int activations = 0;
  int applyRequests = 0;
  int questions = 0;

  @override
  final String? ownBuildId;

  @override
  Stream<String?> get updateReady => controller.stream;

  @override
  Future<String?> waitingBuildId() async {
    questions++;
    return waiting;
  }

  @override
  Future<bool> applyWaitingWorkerIfAlone() async {
    applyRequests++;
    if (waiting == null || !alone) return false;
    waiting = null;
    return true;
  }

  @override
  Future<void> activateWaitingWorkerAndReload() async => activations++;
}

Future<void> settle() => Future<void>.delayed(Duration.zero);

void main() {
  group('a newer version of the app', () {
    test('becomes ready when the worker says so, or when an update is already waiting at startup', () async {
      final platform = _FakePlatform(ownBuildId: 'a');
      final controller = AppUpdateController(platform);
      await controller.start();
      expect(controller.updateReady.value, isFalse);
      platform.controller.add('b');
      await settle();
      expect(controller.updateReady.value, isTrue);
      expect(platform.applyRequests, 0);

      final waitingPlatform = _FakePlatform(ownBuildId: 'a')..waiting = 'b';
      final second = AppUpdateController(waitingPlatform);
      await second.start();
      expect(second.updateReady.value, isTrue);
      expect(waitingPlatform.applyRequests, 0);
    });

    test('is still offered when this page does not know its own build', () async {
      final platform = _FakePlatform()..waiting = 'b';
      final controller = AppUpdateController(platform);
      await controller.start();
      expect(controller.updateReady.value, isTrue);
      expect(platform.applyRequests, 0);
    });

    test('applying saves and locks first; nothing is applied if that fails (no data loss)', () async {
      final platform = _FakePlatform(ownBuildId: 'a')..waiting = 'b';
      final controller = AppUpdateController(platform);
      await controller.start();
      var prepared = 0;
      expect(await controller.apply(() async => ++prepared == 0), isFalse); // prepare fails
      expect(platform.activations, 0);
      expect(await controller.apply(() async => true), isTrue);
      expect(platform.activations, 1);
    });

    test('nothing happens when no update is ready', () async {
      final platform = _FakePlatform(ownBuildId: 'a');
      final controller = AppUpdateController(platform);
      await controller.start();
      var prepared = false;
      expect(await controller.apply(() async => prepared = true), isFalse);
      expect(prepared, isFalse);
    });
  });

  group('the build that is already running', () {
    test('installed before startup: asked to take over, with no banner', () async {
      final platform = _FakePlatform(ownBuildId: 'a')..waiting = 'a';
      final controller = AppUpdateController(platform);
      await controller.start();
      await settle();
      expect(controller.updateReady.value, isFalse);
      expect(platform.applyRequests, 1);
      expect(platform.waiting, isNull);
    });

    test('announced after startup (the page started under Kee Vault 1): asked to take over, with no banner', () async {
      final platform = _FakePlatform(ownBuildId: 'a');
      final controller = AppUpdateController(platform);
      await controller.start();
      platform.waiting = 'a';
      platform.controller.add('a');
      await settle();
      await settle();
      expect(controller.updateReady.value, isFalse);
      expect(platform.applyRequests, 1);
      expect(platform.activations, 0);
    });

    test('with other tabs open it keeps asking, quietly, until it is the only one', () {
      fakeAsync((async) {
        final platform = _FakePlatform(ownBuildId: 'a')
          ..waiting = 'a'
          ..alone = false;
        final controller = AppUpdateController(platform, retryInterval: const Duration(seconds: 30));
        unawaited(controller.start());
        async.flushMicrotasks();
        expect(platform.applyRequests, 1);
        async.elapse(const Duration(seconds: 65));
        expect(platform.applyRequests, 3);
        expect(controller.updateReady.value, isFalse);
        platform.alone = true;
        async.elapse(const Duration(seconds: 30));
        expect(platform.applyRequests, 4);
        expect(platform.waiting, isNull);
        async.elapse(const Duration(minutes: 5));
        expect(platform.applyRequests, 4);
        expect(controller.updateReady.value, isFalse);
        controller.dispose();
      });
    });

    test('asking stops when the waiting worker goes, or is replaced by a newer build which is then offered', () {
      fakeAsync((async) {
        final platform = _FakePlatform(ownBuildId: 'a')
          ..waiting = 'a'
          ..alone = false;
        final controller = AppUpdateController(platform, retryInterval: const Duration(seconds: 30));
        unawaited(controller.start());
        async.flushMicrotasks();
        platform.waiting = 'b';
        platform.controller.add('b');
        async.flushMicrotasks();
        expect(controller.updateReady.value, isTrue);
        async.elapse(const Duration(minutes: 5));
        expect(platform.applyRequests, 1);
        controller.dispose();
      });
    });

    test('a controller disposed while waiting stops asking', () {
      fakeAsync((async) {
        final platform = _FakePlatform(ownBuildId: 'a')
          ..waiting = 'a'
          ..alone = false;
        final controller = AppUpdateController(platform, retryInterval: const Duration(seconds: 30));
        unawaited(controller.start());
        async.flushMicrotasks();
        controller.dispose();
        async.elapse(const Duration(minutes: 5));
        expect(platform.applyRequests, 1);
      });
    });
  });

  group('a worker that is not Kee Vault 2', () {
    test('a waiting worker that does not answer (Kee Vault 1, the rollback worker) is no update', () async {
      final platform = _FakePlatform(ownBuildId: 'a'); // waiting == null: no answer
      final controller = AppUpdateController(platform);
      await controller.start();
      expect(controller.updateReady.value, isFalse);
      expect(platform.questions, 1);
      expect(platform.applyRequests, 0);
    });

    test('an announcement from another build is believed without asking, an unanswered question never blocks', () async {
      final platform = _FakePlatform(ownBuildId: 'a');
      final controller = AppUpdateController(platform);
      final started = controller.start();
      await started.timeout(const Duration(seconds: 1));
      platform.controller.add('c');
      await settle();
      expect(controller.updateReady.value, isTrue);
      expect(platform.questions, 1); // only at startup
    });
  });
}
