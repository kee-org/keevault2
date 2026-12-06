// The desktop notifier. Linux talks to the freedesktop notification service over the session bus (package:dbus).
//
// macOS and Windows have no notifier yet: local_notifier was tried, but it makes every Linux build and package depend
// on libnotify although Linux does not use it. //TODO:f: notifications on macOS (UNUserNotificationCenter) and Windows
// (toast notifications) through the runners' native channels, like os_lock.
import 'dart:async';

import 'package:dbus/dbus.dart';
import 'package:keevault/config/platform.dart';
import 'package:keevault/logging/logger.dart';
import 'package:keevault/ssh_agent/app/ssh_agent_notifier.dart';

/// The notifier for this desktop. [focusWindow] brings the window forward when a notification is clicked.
SshAgentNotifier createSshAgentNotifier({Future<void> Function()? focusWindow}) {
  if (KeeVaultPlatform.isLinux) {
    try {
      return FreedesktopSshAgentNotifier(_DBusNotificationsBus(DBusClient.session()));
    } on Object catch (error) {
      l.i('ssh agent: no session bus for notifications (${error.runtimeType})');
      return const SshAgentNoopNotifier();
    }
  }
  return const SshAgentNoopNotifier();
}

const _notificationsName = 'org.freedesktop.Notifications';
const _notificationsInterface = 'org.freedesktop.Notifications';
final _notificationsPath = DBusObjectPath('/org/freedesktop/Notifications');

/// The freedesktop service through package:dbus. Text is escaped for the server's markup first, since most servers render
/// the body as markup.
final class _DBusNotificationsBus implements SshNotificationsBus {
  _DBusNotificationsBus(this._client)
    : _object = DBusRemoteObject(_client, name: _notificationsName, path: _notificationsPath) {
    _subscriptions = [
      DBusSignalStream(
        _client,
        interface: _notificationsInterface,
        name: 'ActionInvoked',
        path: _notificationsPath,
      ).listen((signal) {
        if (signal.values.length < 2) return;
        _events.add(SshNotificationActionInvoked(signal.values[0].asUint32(), signal.values[1].asString()));
      }, onError: (Object _) {}),
      DBusSignalStream(
        _client,
        interface: _notificationsInterface,
        name: 'NotificationClosed',
        path: _notificationsPath,
      ).listen((signal) {
        if (signal.values.isEmpty) return;
        _events.add(SshNotificationClosed(signal.values[0].asUint32()));
      }, onError: (Object _) {}),
    ];
  }

  final DBusClient _client;
  final DBusRemoteObject _object;
  final _events = StreamController<SshNotificationEvent>.broadcast();
  late final List<StreamSubscription<void>> _subscriptions;

  @override
  Stream<SshNotificationEvent> get events => _events.stream;

  @override
  Future<int> notify({
    required String summary,
    required String body,
    required List<String> actions,
    required bool critical,
    required int expireMs,
  }) async {
    final reply = await _object.callMethod(_notificationsInterface, 'Notify', [
      DBusString('Kee Vault'),
      DBusUint32(0),
      DBusString(''),
      DBusString(_markup(summary)),
      DBusString(_markup(body)),
      DBusArray.string(actions),
      DBusDict.stringVariant({'urgency': DBusByte(critical ? 2 : 1)}),
      DBusInt32(expireMs),
    ], replySignature: DBusSignature('u'));
    return reply.returnValues.first.asUint32();
  }

  @override
  Future<void> close(int id) async {
    await _object.callMethod(_notificationsInterface, 'CloseNotification', [DBusUint32(id)]);
  }

  @override
  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _events.close();
    await _client.close();
  }

  static String _markup(String text) => text.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
}
