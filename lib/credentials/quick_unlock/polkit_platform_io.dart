// The platform parts of quick unlock on Linux: the polkit authority on the system bus, Flatpak detection and the policy
// installer. Only reached through a conditional import (dart:io, package:dbus).
//
// Log D-Bus error names and reason codes only.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:keevault/logging/logger.dart';

import 'polkit_authority.dart';

const _polkitService = 'org.freedesktop.PolicyKit1';
final _polkitPath = DBusObjectPath('/org/freedesktop/PolicyKit1/Authority');
const _polkitInterface = 'org.freedesktop.PolicyKit1.Authority';

/// True inside a Flatpak sandbox, where the polkit policy must be installed on the host by hand.
bool get isInsideFlatpak => File('/.flatpak-info').existsSync();

/// [PolkitAuthority] over the system bus. A new client per call, closed in finally.
class DBusPolkitAuthority implements PolkitAuthority {
  @override
  Future<bool> isActionRegistered(String actionId) async {
    DBusClient? client;
    try {
      client = DBusClient.system();
      await _connect(client);
      final response = await DBusRemoteObject(client, name: _polkitService, path: _polkitPath).callMethod(
        _polkitInterface,
        'EnumerateActions',
        [DBusString('')],
        replySignature: DBusSignature('a(ssssssuuua{ss})'),
      );
      for (final action in response.returnValues.first.asArray()) {
        if (action.asStruct().first.asString() == actionId) return true;
      }
      return false;
    } catch (e) {
      _logDBusError('isActionRegistered', e);
      return false;
    } finally {
      await client?.close();
    }
  }

  @override
  Future<bool> isAuthorizedWithoutPrompt(String actionId) => _check(actionId, allowUserInteraction: false);

  @override
  Future<bool> checkAuthorization(String actionId) async {
    try {
      return await _check(actionId, allowUserInteraction: true);
    } catch (_) {
      return false;
    }
  }

  Future<bool> _check(String actionId, {required bool allowUserInteraction}) async {
    DBusClient? client;
    try {
      client = DBusClient.system();
      await _connect(client);
      final response = await DBusRemoteObject(client, name: _polkitService, path: _polkitPath).callMethod(
        _polkitInterface,
        'CheckAuthorization',
        [
          _subject(client),
          DBusString(actionId),
          // a{ss}: no details
          DBusDict(DBusSignature('s'), DBusSignature('s')),
          // AllowUserInteraction: polkit may show its prompt
          DBusUint32(allowUserInteraction ? 1 : 0),
          DBusString(''),
        ],
        replySignature: DBusSignature('(bba{ss})'),
      );
      return response.returnValues.first.asStruct().first.asBoolean();
    } catch (e) {
      _logDBusError('CheckAuthorization', e);
      rethrow;
    } finally {
      await client?.close();
    }
  }

  /// The system bus name of this connection. polkit resolves it on the same bus, so this works inside a Flatpak, where
  /// the process id is not the host's. The unix-process form is only the fallback for when the name is unknown.
  DBusStruct _subject(DBusClient client) {
    final uniqueName = client.uniqueName;
    if (uniqueName.isNotEmpty) {
      return DBusStruct([
        DBusString('system-bus-name'),
        DBusDict.stringVariant({'name': DBusString(uniqueName)}),
      ]);
    }
    return DBusStruct([
      DBusString('unix-process'),
      DBusDict(DBusSignature('s'), DBusSignature('v'), {
        DBusString('pid'): DBusVariant(DBusUint32(pid)),
        DBusString('start-time'): DBusVariant(DBusUint64(0)),
      }),
    ]);
  }

  /// Connects [client] (the Hello that sets its unique name runs inside the first call) with GetId, a harmless call.
  /// A system bus policy may refuse Peer.Ping for some processes, so Ping is not used.
  Future<void> _connect(DBusClient client) async {
    await client.getId();
  }

  void _logDBusError(String method, Object error) {
    final name = error is DBusMethodResponseException ? error.errorName : error.runtimeType.toString();
    l.w('polkit $method failed ($name)');
  }
}

/// Installs linux/polkit/com.keevault.keevault.quickunlock.policy into the system action directory, through pkexec.
class PolkitPolicyInstaller {
  // Byte-identical to linux/polkit/com.keevault.keevault.quickunlock.policy (test/credentials/quick_unlock/
  // polkit_policy_test.dart checks it).
  static const policyXml = '''<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE policyconfig PUBLIC "-//freedesktop//DTD PolicyKit Policy Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/PolicyKit/1/policyconfig.dtd">
<policyconfig>
  <vendor>Kee Vault</vendor>
  <vendor_url>https://keevault.pm</vendor_url>
  <action id="com.keevault.keevault.quickunlock">
    <description>Unlock Kee Vault</description>
    <message>Authenticate to unlock Kee Vault</message>
    <defaults>
      <allow_any>no</allow_any>
      <allow_inactive>no</allow_inactive>
      <allow_active>auth_self</allow_active>
    </defaults>
  </action>
</policyconfig>
''';

  static const destination = '/usr/share/polkit-1/actions/com.keevault.keevault.quickunlock.policy';

  /// Absolute, so that a directory the user can write to on the PATH cannot supply another program.
  static const pkexecPath = '/usr/bin/pkexec';
  static const _installPath = '/usr/bin/install';

  /// Reads the policy from standard input. No file that the user could change while the administrator prompt is open is
  /// involved: the policy directory decides what may run as root without a password.
  static const installArguments = [_installPath, '-m', '0644', '/dev/stdin', destination];

  PolkitPolicyInstaller({
    Future<Process> Function(String executable, List<String> arguments) startProcess = Process.start,
    bool Function(String path)? fileExists,
    bool? insideFlatpak,
  }) : // The named parameters cannot be initializing formals for private fields.
       // ignore: prefer_initializing_formals
       _startProcess = startProcess,
       _fileExists = fileExists ?? ((path) => File(path).existsSync()),
       _insideFlatpak = insideFlatpak ?? isInsideFlatpak;

  final Future<Process> Function(String executable, List<String> arguments) _startProcess;
  final bool Function(String path) _fileExists;
  final bool _insideFlatpak;

  /// False inside a Flatpak (the host must install the policy by hand) and when pkexec or install is missing.
  Future<bool> canInstall() async => !_insideFlatpak && _fileExists(pkexecPath) && _fileExists(_installPath);

  /// Runs pkexec, which shows its own administrator prompt. True when the policy was installed.
  Future<bool> install() async {
    try {
      final process = await _startProcess(pkexecPath, installArguments);
      // Drained so that a full pipe cannot block the program. Not logged.
      unawaited(process.stdout.drain<void>().catchError((Object _) {}));
      unawaited(process.stderr.drain<void>().catchError((Object _) {}));
      // When the prompt is dismissed pkexec exits without reading its input, so a broken pipe is expected then. The
      // exit code is what counts.
      unawaited(process.stdin.done.then<void>((_) {}, onError: (Object _) {}));
      process.stdin.add(utf8.encode(policyXml));
      unawaited(process.stdin.close().then<void>((_) {}, onError: (Object _) {}));
      final exitCode = await process.exitCode;
      if (exitCode != 0) l.w('polkit policy not installed (pkexec exit $exitCode)');
      return exitCode == 0;
    } on Object catch (e) {
      l.w('polkit policy install failed (${e.runtimeType})');
      return false;
    }
  }
}
