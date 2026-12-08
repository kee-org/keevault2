@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/credentials/quick_unlock/polkit_platform_io.dart';
import 'package:keevault/credentials/quick_unlock/polkit_releaser.dart';

void main() {
  final policyFile = File('linux/polkit/com.keevault.keevault.quickunlock.policy');

  test('the policy string in the installer is byte-identical to the policy file', () {
    expect(PolkitPolicyInstaller.policyXml, policyFile.readAsStringSync());
  });

  test('the policy file declares the quick unlock action and asks every time', () {
    final xml = policyFile.readAsStringSync();
    expect(xml, contains('<action id="$polkitQuickUnlockActionId">'));
    expect(xml, contains('auth_self<'));
    expect(xml, isNot(contains('auth_self_keep')));
    expect(xml, contains('<allow_any>no</allow_any>'));
    expect(xml, contains('<allow_inactive>no</allow_inactive>'));
  });

  test(
    'the real system bus has the polkit action registry (no prompt)',
    () async {
      final authority = DBusPolkitAuthority();
      expect(await authority.isActionRegistered('org.freedesktop.policykit.exec'), isTrue);
    },
    tags: ['e2e'],
    skip: File('/var/run/dbus/system_bus_socket').existsSync() ? false : 'no system bus on this machine',
  );
}
