@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/lock/os_lock_signal_linux.dart';

class _Emitter extends DBusObject {
  _Emitter(String path) : super(DBusObjectPath(path));
}

// Uses a private message bus so nothing is sent to the real session. Skipped if dbus-daemon is not installed.
Future<bool> _hasDbusDaemon() async {
  try {
    return (await Process.run('dbus-daemon', ['--version'])).exitCode == 0;
  } on ProcessException {
    return false;
  }
}

void main() {
  late bool available;
  Process? daemon;
  late DBusAddress address;
  late DBusClient listenerBus;
  late DBusClient emitterBus;

  setUpAll(() async {
    available = await _hasDbusDaemon();
    if (!available) return;
    daemon = await Process.start('dbus-daemon', ['--session', '--nofork', '--print-address']);
    final printed = await daemon!.stdout.transform(utf8.decoder).transform(const LineSplitter()).first;
    address = DBusAddress(printed.trim());
  });
  tearDownAll(() async {
    daemon?.kill();
  });
  setUp(() {
    if (!available) return;
    listenerBus = DBusClient(address);
    emitterBus = DBusClient(address);
  });
  tearDown(() async {
    if (!available) return;
    await listenerBus.close();
    await emitterBus.close();
  });

  Future<void> emit(String path, String interface, String name, List<DBusValue> values) async {
    final object = _Emitter(path);
    await emitterBus.registerObject(object);
    await object.emitSignal(interface, name, values);
  }

  Future<int> countLocks(Future<void> Function() trigger) async {
    var count = 0;
    final sub = linuxOsLockSignal(systemBus: listenerBus, sessionBus: listenerBus).listen((_) => count++);
    // Give the subscriptions time to be registered with the bus
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await trigger();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await sub.cancel();
    return count;
  }

  test('a logind Lock signal is reported', () async {
    if (!available) {
      markTestSkipped('dbus-daemon not installed');
      return;
    }
    final count = await countLocks(
      () => emit('/org/freedesktop/login1/session/c1', 'org.freedesktop.login1.Session', 'Lock', []),
    );
    expect(count, 1);
  }, skip: !Platform.isLinux);

  test('the freedesktop screensaver becoming active is reported but becoming inactive is not', () async {
    if (!available) {
      markTestSkipped('dbus-daemon not installed');
      return;
    }
    final count = await countLocks(() async {
      await emit('/org/freedesktop/ScreenSaver', 'org.freedesktop.ScreenSaver', 'ActiveChanged', [DBusBoolean(false)]);
      await emit('/org/freedesktop/ScreenSaver', 'org.freedesktop.ScreenSaver', 'ActiveChanged', [DBusBoolean(true)]);
    });
    expect(count, 1);
  }, skip: !Platform.isLinux);

  test('the GNOME screensaver becoming active is reported', () async {
    if (!available) {
      markTestSkipped('dbus-daemon not installed');
      return;
    }
    final count = await countLocks(
      () => emit('/org/gnome/ScreenSaver', 'org.gnome.ScreenSaver', 'ActiveChanged', [DBusBoolean(true)]),
    );
    expect(count, 1);
  }, skip: !Platform.isLinux);

  test('unrelated signals are ignored', () async {
    if (!available) {
      markTestSkipped('dbus-daemon not installed');
      return;
    }
    final count = await countLocks(
      () => emit('/org/freedesktop/login1/session/c1', 'org.freedesktop.login1.Session', 'Unlock', []),
    );
    expect(count, 0);
  }, skip: !Platform.isLinux);
}
