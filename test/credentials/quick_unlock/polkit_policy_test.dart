@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/credentials/quick_unlock/polkit_platform_io.dart';
import 'package:keevault/credentials/quick_unlock/polkit_authority.dart';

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

  group('installer', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('polkit_installer_test'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('runs fixed absolute programs that read the policy from standard input', () async {
      final output = File('${dir.path}/received');
      late String executable;
      late List<String> arguments;
      final installer = PolkitPolicyInstaller(
        insideFlatpak: false,
        startProcess: (e, a) {
          executable = e;
          arguments = a;
          // Stands in for pkexec: keeps what it is sent.
          return Process.start('/bin/sh', ['-c', 'cat > "\$0"', output.path]);
        },
      );
      expect(await installer.install(), isTrue);
      expect(executable, '/usr/bin/pkexec');
      expect(arguments, ['/usr/bin/install', '-m', '0644', '/dev/stdin', PolkitPolicyInstaller.destination]);
      expect(output.readAsStringSync(), policyFile.readAsStringSync());
    });

    test('install itself accepts the policy on standard input', () async {
      // The same arguments without pkexec, into a directory of our own.
      final target = '${dir.path}/installed.policy';
      final installer = PolkitPolicyInstaller(
        insideFlatpak: false,
        startProcess: (_, a) => Process.start(a.first, [...a.sublist(1, a.length - 1), target]),
      );
      expect(await installer.install(), isTrue);
      expect(File(target).readAsStringSync(), PolkitPolicyInstaller.policyXml);
      expect(File(target).statSync().modeString(), 'rw-r--r--');
    }, skip: File('/usr/bin/install').existsSync() ? false : 'no /usr/bin/install on this machine');

    test('a dismissed prompt (exit without reading the input) is reported as not installed', () async {
      final installer = PolkitPolicyInstaller(
        insideFlatpak: false,
        startProcess: (_, _) => Process.start('/bin/sh', ['-c', 'exec 0<&-; exit 126']),
      );
      expect(await installer.install(), isFalse);
    });

    test('a program that cannot be started is reported as not installed', () async {
      final installer = PolkitPolicyInstaller(
        insideFlatpak: false,
        startProcess: (_, _) => throw const ProcessException('pkexec', []),
      );
      expect(await installer.install(), isFalse);
    });

    test('can install only outside Flatpak and with both programs present', () async {
      Future<bool> can({bool flatpak = false, String? missing}) =>
          PolkitPolicyInstaller(insideFlatpak: flatpak, fileExists: (path) => path != missing).canInstall();
      expect(await can(), isTrue);
      expect(await can(flatpak: true), isFalse);
      expect(await can(missing: '/usr/bin/pkexec'), isFalse);
      expect(await can(missing: '/usr/bin/install'), isFalse);
    });
  });

  test(
    'the real system bus has the polkit action registry (no prompt)',
    () async {
      final authority = DBusPolkitAuthority();
      expect(await authority.isActionRegistered('org.freedesktop.policykit.exec'), isTrue);
      expect(
        await authority.isAuthorizedWithoutPrompt('org.freedesktop.policykit.exec'),
        isFalse,
        reason: 'it needs an administrator, and asking whether it does shows no prompt',
      );
    },
    tags: ['e2e'],
    skip: File('/var/run/dbus/system_bus_socket').existsSync() ? false : 'no system bus on this machine',
  );
}
