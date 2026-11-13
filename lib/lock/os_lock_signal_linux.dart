import 'dart:async';
import 'dart:io' as io;

import 'package:dbus/dbus.dart';

import '../logging/logger.dart';

/// Linux has no single API for "the screen was locked", so this listens to the two things that desktops use:
/// - systemd-logind's `Lock` signal for our session (system bus), emitted by `loginctl lock-session` and by many
///   desktops and lock buttons, and
/// - `ActiveChanged(true)` from the screensaver services that GNOME, KDE and others provide (session bus).
///
/// Failure to reach either bus (for example in a sandbox without the permissions) is logged and the stream simply
/// stays quiet.
Stream<void> linuxOsLockSignal({DBusClient? systemBus, DBusClient? sessionBus}) {
  late final StreamController<void> controller;
  final subscriptions = <StreamSubscription<DBusSignal>>[];
  DBusClient? system;
  DBusClient? session;

  Future<void> start() async {
    try {
      system = systemBus ?? DBusClient.system();
      final sessionPath = await _ownSessionPath(system!);
      subscriptions.add(
        DBusSignalStream(
          system!,
          interface: 'org.freedesktop.login1.Session',
          name: 'Lock',
          path: sessionPath,
        ).listen((_) => controller.add(null), onError: (Object e) => l.w('logind Lock signal error: $e')),
      );
    } catch (e) {
      l.i('Could not listen for logind Lock signals: $e');
    }
    try {
      session = sessionBus ?? DBusClient.session();
      for (final entry in const {
        'org.freedesktop.ScreenSaver': '/org/freedesktop/ScreenSaver',
        'org.gnome.ScreenSaver': '/org/gnome/ScreenSaver',
      }.entries) {
        subscriptions.add(
          DBusSignalStream(
            session!,
            interface: entry.key,
            name: 'ActiveChanged',
            path: DBusObjectPath(entry.value),
          ).listen((signal) {
            if (signal.values.isNotEmpty && signal.values.first.asBoolean()) controller.add(null);
          }, onError: (Object e) => l.w('Screensaver signal error: $e')),
        );
      }
    } catch (e) {
      l.i('Could not listen for screensaver signals: $e');
    }
  }

  Future<void> stop() async {
    for (final s in subscriptions) {
      await s.cancel();
    }
    subscriptions.clear();
    // Clients we were given are the caller's to close
    if (systemBus == null) await system?.close();
    if (sessionBus == null) await session?.close();
    system = null;
    session = null;
  }

  controller = StreamController<void>.broadcast(onListen: () => unawaited(start()), onCancel: stop);
  return controller.stream;
}

/// The object path of the login session that this process belongs to, or null (listen to every session) if logind
/// will not say.
Future<DBusObjectPath?> _ownSessionPath(DBusClient bus) async {
  final manager = DBusRemoteObject(
    bus,
    name: 'org.freedesktop.login1',
    path: DBusObjectPath('/org/freedesktop/login1'),
  );
  for (final attempt in <Future<DBusMethodSuccessResponse> Function()>[
    () => manager.callMethod('org.freedesktop.login1.Manager', 'GetSessionByPID', [
      DBusUint32(io.pid),
    ], replySignature: DBusSignature('o')),
    // Inside a sandbox the process id is not the host's, but logind understands "auto" as the caller's session
    () => manager.callMethod('org.freedesktop.login1.Manager', 'GetSession', [
      DBusString('auto'),
    ], replySignature: DBusSignature('o')),
  ]) {
    try {
      return (await attempt()).returnValues.first.asObjectPath();
    } catch (_) {
      // try the next way
    }
  }
  l.i('Could not identify our login session so any session Lock signal will lock the vault');
  return null;
}
