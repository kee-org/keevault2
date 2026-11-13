import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../logging/logger.dart';

Stream<bool> get browserOnlineChanges {
  late final StreamController<bool> controller;
  final onOnline = ((web.Event _) => controller.add(true)).toJS;
  final onOffline = ((web.Event _) => controller.add(false)).toJS;
  controller = StreamController<bool>.broadcast(
    onListen: () {
      web.window.addEventListener('online', onOnline);
      web.window.addEventListener('offline', onOffline);
    },
    onCancel: () {
      web.window.removeEventListener('online', onOnline);
      web.window.removeEventListener('offline', onOffline);
    },
  );
  return controller.stream;
}

Future<bool?> requestPersistentStorage() async {
  try {
    final storage = web.window.navigator.storage;
    if ((await storage.persisted().toDart).toDart) return true;
    return (await storage.persist().toDart).toDart;
  } on Object catch (e) {
    l.i('Persistent storage request failed: $e');
    return null;
  }
}

Future<bool?> isStoragePersistent() async {
  try {
    return (await web.window.navigator.storage.persisted().toDart).toDart;
  } on Object catch (e) {
    l.i('Persistent storage check failed: $e');
    return null;
  }
}

bool get hasWebLocks => (web.window.navigator as JSObject).has('locks');

Future<T> withExclusiveLock<T>(String name, Future<T> Function() action) async {
  if (!hasWebLocks) return await action();
  final completer = Completer<T>();
  final callback = ((JSAny? _) {
    // The lock is held until the promise returned here settles
    return (() async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
      return null;
    })().toJS;
  }).toJS;
  await web.window.navigator.locks.request(name, callback).toDart;
  return completer.future;
}
