// Sends one test notification through org.freedesktop.Notifications, with the same call the SSH agent's Linux notifier
// makes (see lib/ssh_agent/app/ssh_agent_notifier_io.dart). It also asks for an approval-style notification with Approve
// and Deny, and prints which action (if any) the user picked within 20 seconds.
//
// Run from the project root, outside the Bash sandbox (the sandbox blocks the session bus):
//   fvm dart run tool/ssh_agent_spikes/notify_smoke.dart
// It never blocks for long: the bus, the notify call and the wait each have a timeout, and missing services print a line
// and exit 0. Nothing secret is sent.
import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';

const _service = 'org.freedesktop.Notifications';
final _path = DBusObjectPath('/org/freedesktop/Notifications');

Future<void> main() async {
  DBusClient client;
  try {
    client = DBusClient.session();
  } on Object catch (error) {
    stdout.writeln('No session bus (${error.runtimeType}). Nothing was sent.');
    return;
  }
  try {
    final object = DBusRemoteObject(client, name: _service, path: _path);
    final actionsSeen = Completer<String?>();
    final sub = DBusSignalStream(client, interface: _service, name: 'ActionInvoked', path: _path).listen((signal) {
      if (signal.values.length >= 2 && !actionsSeen.isCompleted) {
        actionsSeen.complete(signal.values[1].asString());
      }
    });

    final id = await _notify(
      object,
      'Kee Vault smoke test',
      'The SSH agent notifier can reach this session.',
      const [],
    );
    stdout.writeln('Use-style notification sent (id $id).');

    final approvalId = await _notify(
      object,
      'Kee Vault smoke test: approval',
      'Approve or deny this test request. Nothing is signed.',
      const ['approve', 'Approve once', 'deny', 'Deny'],
    );
    stdout.writeln('Approval-style notification sent (id $approvalId). Waiting up to 20 s for an action.');

    final action = await actionsSeen.future.timeout(const Duration(seconds: 20), onTimeout: () => null);
    stdout.writeln(
      action == null ? 'No action was chosen (or the server sends no actions).' : 'Action chosen: $action',
    );
    await sub.cancel();
    try {
      await object.callMethod(_service, 'CloseNotification', [DBusUint32(approvalId)]);
    } on Object catch (_) {
      // Already closed
    }
  } on Object catch (error) {
    stdout.writeln('No notification service answered (${error.runtimeType}). Nothing was shown.');
  } finally {
    await client.close();
  }
}

Future<int> _notify(DBusRemoteObject object, String summary, String body, List<String> actions) async {
  final reply = await object
      .callMethod(_service, 'Notify', [
        DBusString('Kee Vault'),
        DBusUint32(0),
        DBusString(''),
        DBusString(summary),
        DBusString(body),
        DBusArray.string(actions),
        DBusDict.stringVariant({'urgency': DBusByte(1)}),
        DBusInt32(actions.isEmpty ? -1 : 0),
      ], replySignature: DBusSignature('u'))
      .timeout(const Duration(seconds: 5));
  return reply.returnValues.first.asUint32();
}
