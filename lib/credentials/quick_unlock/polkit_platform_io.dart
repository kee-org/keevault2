// The platform parts of the polkit quick unlock: the polkit authority on the system bus, the Secret Service store, Flatpak
// detection and the policy installer. Only reached through a conditional import (dart:io, package:dbus).
//
// PRESENCE CHECK, NOT A CRYPTOGRAPHIC GATE: polkit asks the user to authenticate, then the Secret Service releases a
// random secret. Any unsandboxed program running as the same user can read the Secret Service item without polkit.
//
// Never log the secret, the stored value or the payloads. Log D-Bus error names and reason codes only.

import 'dart:async';
import 'dart:io';

import 'package:biometric_storage/biometric_storage.dart';
import 'package:dbus/dbus.dart';
import 'package:keevault/config/environment_config.dart';
import 'package:keevault/logging/logger.dart';

import 'polkit_releaser.dart';

const _polkitService = 'org.freedesktop.PolicyKit1';
final _polkitPath = DBusObjectPath('/org/freedesktop/PolicyKit1/Authority');
const _polkitInterface = 'org.freedesktop.PolicyKit1.Authority';

/// How long one Secret Service call may take before it is given up (libsecret can wait a long time for D-Bus activation
/// when there is no secret service).
const Duration _secretStoreTimeout = Duration(seconds: 5);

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
  Future<bool> checkAuthorization(String actionId) async {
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
          DBusUint32(1),
          DBusString(''),
        ],
        replySignature: DBusSignature('(bba{ss})'),
      );
      return response.returnValues.first.asStruct().first.asBoolean();
    } catch (e) {
      _logDBusError('checkAuthorization', e);
      return false;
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

/// [QuickUnlockSecretStore] in the Secret Service, through biometric_storage (the kee-org fork). The item is named by
/// stage, so dev, beta and prod keep separate secrets. `authenticationRequired: false` means no biometric prompt here:
/// the polkit prompt is the only check, as for the paired keys in paired_key_store_secure_io.dart.
class SecretServiceQuickUnlockSecretStore implements QuickUnlockSecretStore {
  static String get _name => 'KeeVaultQuickUnlockKey_${EnvironmentConfig.stage}';

  Future<BiometricStorageFile> _open() {
    final pending = BiometricStorage().getStorage(
      _name,
      options: StorageFileInitOptions(authenticationRequired: false),
    );
    // Subscribed here, so that an error after the timeout is not reported as unhandled.
    unawaited(pending.then<void>((_) {}, onError: (Object _) {}));
    return pending.timeout(_secretStoreTimeout);
  }

  @override
  Future<bool> isAvailable() async {
    // biometric_storage does not report a missing secret service from canAuthenticate on Linux, so availability is
    // decided by trying to open the store (as paired_key_store_secure_io.dart does).
    try {
      await _open();
      return true;
    } on Object catch (e) {
      l.w('Secret Service not available for quick unlock (${e.runtimeType})');
      return false;
    }
  }

  @override
  Future<String?> read() async => (await _open()).read();

  @override
  Future<void> write(String value) async => (await _open()).write(value);

  @override
  Future<void> delete() async => (await _open()).delete();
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

  /// False inside a Flatpak (the host must install the policy by hand) and when pkexec is not on the PATH.
  Future<bool> canInstall() async {
    if (isInsideFlatpak) return false;
    try {
      final result = await Process.run('which', ['pkexec']);
      return result.exitCode == 0;
    } on Object catch (_) {
      return false;
    }
  }

  /// Runs pkexec, which shows its own administrator prompt. True when the policy was installed.
  Future<bool> install() async {
    Directory? dir;
    try {
      dir = await Directory.systemTemp.createTemp('keevault-polkit');
      final file = File('${dir.path}/com.keevault.keevault.quickunlock.policy');
      await file.writeAsString(policyXml, flush: true);
      final result = await Process.run('pkexec', ['install', '-m', '0644', file.path, destination]);
      if (result.exitCode != 0) l.w('polkit policy not installed (pkexec exit ${result.exitCode})');
      return result.exitCode == 0;
    } on Object catch (e) {
      l.w('polkit policy install failed (${e.runtimeType})');
      return false;
    } finally {
      try {
        await dir?.delete(recursive: true);
      } on Object catch (_) {
        // a leftover temp file holds only the public policy text
      }
    }
  }
}

/// The releaser wired to the real system bus, Secret Service and Flatpak check.
PolkitReleaser createPolkitReleaser() => PolkitReleaser(
  authority: DBusPolkitAuthority(),
  secrets: SecretServiceQuickUnlockSecretStore(),
  insideFlatpak: isInsideFlatpak,
);
