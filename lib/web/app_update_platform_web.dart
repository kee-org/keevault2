import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../logging/logger.dart';
import 'app_update_platform.dart';

AppUpdatePlatform createAppUpdatePlatform() => _WebAppUpdatePlatform();

class _WebAppUpdatePlatform implements AppUpdatePlatform {
  web.BroadcastChannel? _channel;

  /// How long a worker gets to answer. Only Kee Vault 2's worker does, and an installed one is idle, so this is generous.
  static const _answerTimeout = Duration(seconds: 3);

  /// How long an installing worker gets to finish (it downloads the whole build)
  static const _installTimeout = Duration(minutes: 2);

  @override
  Stream<String?> get updateReady {
    late final StreamController<String?> controller;
    controller = StreamController<String?>.broadcast(
      onListen: () {
        final channel = _channel = web.BroadcastChannel('kv2-sw');
        channel.onmessage = ((web.MessageEvent event) {
          final data = event.data;
          if (data.isA<JSObject>()) {
            final object = data as JSObject;
            final type = object.getProperty<JSAny?>('type'.toJS);
            if (type.isA<JSString>() && (type as JSString).toDart == 'updateReady') {
              final buildId = object.getProperty<JSAny?>('buildId'.toJS);
              controller.add(buildId.isA<JSString>() ? (buildId as JSString).toDart : null);
            }
          }
        }).toJS;
      },
      onCancel: () {
        _channel?.close();
        _channel = null;
      },
    );
    return controller.stream;
  }

  @override
  String? get ownBuildId {
    // web/flutter_bootstrap.js sets this from its own location: .../b/<build id>/
    final base = web.window.getProperty<JSAny?>('kvBuildBase'.toJS);
    if (!base.isA<JSString>()) return null;
    return RegExp(r'/b/([^/]+)/$').firstMatch((base as JSString).toDart)?.group(1);
  }

  Future<web.ServiceWorkerRegistration?> _registration() async {
    try {
      return await web.window.navigator.serviceWorker.getRegistration().toDart;
    } on Object catch (e) {
      l.i('No service worker registration: $e');
      return null;
    }
  }

  /// The installed version waiting to take over, once it has finished installing. Null if there is none, or if this is the
  /// first install (no controller), which needs no update prompt.
  Future<web.ServiceWorker?> _waitingWorker() async {
    if (web.window.navigator.serviceWorker.controller == null) return null;
    final registration = await _registration();
    if (registration == null) return null;
    final installing = registration.installing;
    if (registration.waiting == null && installing != null && installing.state != 'redundant') {
      // The worker announces an update from inside its install step, before the browser calls it installed
      final done = Completer<void>();
      final listener = ((web.Event _) {
        if (installing.state == 'installed' || installing.state == 'redundant') {
          if (!done.isCompleted) done.complete();
        }
      }).toJS;
      installing.addEventListener('statechange', listener);
      try {
        if (installing.state != 'installed') await done.future.timeout(_installTimeout, onTimeout: () {});
      } finally {
        installing.removeEventListener('statechange', listener);
      }
    }
    return registration.waiting;
  }

  /// Sends getBuildId and waits for the answer, which only Kee Vault 2's worker gives (the page's other worker, Kee Vault 1's
  /// or the rollback worker, ignore it, so null after the timeout)
  Future<String?> _askBuildId(web.ServiceWorker worker) async {
    final answer = Completer<String?>();
    final container = web.window.navigator.serviceWorker;
    final listener = ((web.MessageEvent event) {
      final data = event.data;
      if (answer.isCompleted || !data.isA<JSObject>() || event.source != worker) return;
      final object = data as JSObject;
      final type = object.getProperty<JSAny?>('type'.toJS);
      final buildId = object.getProperty<JSAny?>('buildId'.toJS);
      if (type.isA<JSString>() && (type as JSString).toDart == 'buildId' && buildId.isA<JSString>()) {
        answer.complete((buildId as JSString).toDart);
      }
    }).toJS;
    container.addEventListener('message', listener);
    try {
      worker.postMessage({'type': 'getBuildId'}.jsify());
      return await answer.future.timeout(_answerTimeout, onTimeout: () => null);
    } on Object catch (e) {
      l.i('Could not ask the waiting service worker for its build: $e');
      return null;
    } finally {
      container.removeEventListener('message', listener);
    }
  }

  @override
  Future<String?> waitingBuildId() async {
    final waiting = await _waitingWorker();
    return waiting == null ? null : _askBuildId(waiting);
  }

  @override
  Future<bool> applyWaitingWorkerIfAlone() async {
    final waiting = await _waitingWorker();
    if (waiting == null) return false;
    final tookOver = Completer<bool>();
    final container = web.window.navigator.serviceWorker;
    final listener = ((web.Event _) {
      if (!tookOver.isCompleted) tookOver.complete(true);
    }).toJS;
    container.addEventListener('controllerchange', listener);
    try {
      // The worker ignores this when other tabs are open. No reload: this page already is the waiting worker's build.
      waiting.postMessage({'type': 'applyIfAlone'}.jsify());
      return await tookOver.future.timeout(_answerTimeout, onTimeout: () => false);
    } finally {
      container.removeEventListener('controllerchange', listener);
    }
  }

  @override
  Future<void> activateWaitingWorkerAndReload() async {
    final registration = await _registration();
    final waiting = registration?.waiting;
    if (waiting == null) return;
    web.window.navigator.serviceWorker.addEventListener(
      'controllerchange',
      ((web.Event _) => web.window.location.reload()).toJS,
    );
    waiting.postMessage({'type': 'skipWaiting'}.jsify());
  }
}
