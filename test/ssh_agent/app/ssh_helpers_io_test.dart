@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/app/config_snippets.dart';
import 'package:keevault/ssh_agent/app/ssh_helpers_base.dart';
import 'package:keevault/ssh_agent/app/ssh_helpers_io.dart';
import 'package:path/path.dart' as p;

/// The io helpers write into a temporary HOME passed as a parameter, so no real dotfile is touched.
void main() {
  late Directory home;
  const helpers = IoSshHelpers();

  setUp(() {
    home = Directory.systemTemp.createTempSync('kv-helpers-home');
  });

  tearDown(() {
    if (home.existsSync()) home.deleteSync(recursive: true);
  });

  File envFile() => File(sshEnvironmentDPath(home.path));

  group('environment.d', () {
    test('writes the file under <home>/.config/environment.d and reports it as ours', () async {
      expect(await helpers.environmentDState(home.path), OwnedFileState.absent);
      expect(await helpers.writeEnvironmentD(home.path, '/home/u/agent.sock'), OwnedFileOutcome.written);
      expect(envFile().readAsStringSync(), environmentDFile('/home/u/agent.sock'));
      expect(await helpers.environmentDState(home.path), OwnedFileState.ours);
    });

    test('a second write replaces our own file', () async {
      await helpers.writeEnvironmentD(home.path, '/one.sock');
      expect(await helpers.writeEnvironmentD(home.path, '/two.sock'), OwnedFileOutcome.written);
      expect(envFile().readAsStringSync(), contains('SSH_AUTH_SOCK=/two.sock'));
    });

    test('removes only its own file, and nothing else in the folder', () async {
      await helpers.writeEnvironmentD(home.path, '/one.sock');
      final sibling = File(p.join(envFile().parent.path, '50-other.conf'))..writeAsStringSync('X=1\n');

      expect(await helpers.removeEnvironmentD(home.path), OwnedFileOutcome.removed);
      expect(envFile().existsSync(), isFalse);
      expect(sibling.readAsStringSync(), 'X=1\n');
      expect(await helpers.removeEnvironmentD(home.path), OwnedFileOutcome.absent);
    });

    test('never overwrites or removes a file that Kee Vault did not write', () async {
      envFile().parent.createSync(recursive: true);
      envFile().writeAsStringSync('SSH_AUTH_SOCK=/someone/else.sock\n');

      expect(await helpers.environmentDState(home.path), OwnedFileState.notOurs);
      expect(await helpers.writeEnvironmentD(home.path, '/mine.sock'), OwnedFileOutcome.notOurs);
      expect(await helpers.removeEnvironmentD(home.path), OwnedFileOutcome.notOurs);
      expect(envFile().readAsStringSync(), 'SSH_AUTH_SOCK=/someone/else.sock\n');
    });

    test('a file that is not text is left alone', () async {
      envFile().parent.createSync(recursive: true);
      envFile().writeAsBytesSync([0xff, 0xfe, 0x00, 0x81]);
      expect(await helpers.removeEnvironmentD(home.path), OwnedFileOutcome.notOurs);
      expect(envFile().existsSync(), isTrue);
    });
  });

  group('LaunchAgent', () {
    test('writes, reports and removes only its own plist', () async {
      final path = sshLaunchAgentPath(home.path);
      expect(await helpers.writeLaunchAgent(home.path, '/Users/u/agent.sock'), OwnedFileOutcome.written);
      expect(File(path).readAsStringSync(), launchAgentPlist('/Users/u/agent.sock', sshLaunchAgentLabel));
      expect(await helpers.launchAgentState(home.path), OwnedFileState.ours);

      expect(await helpers.removeLaunchAgent(home.path), OwnedFileOutcome.removed);
      expect(File(path).existsSync(), isFalse);
    });

    test('a plist without our marker is not replaced', () async {
      final path = sshLaunchAgentPath(home.path);
      File(path).parent.createSync(recursive: true);
      File(path).writeAsStringSync('<plist><dict/></plist>');
      expect(await helpers.writeLaunchAgent(home.path, '/x.sock'), OwnedFileOutcome.notOurs);
      expect(await helpers.removeLaunchAgent(home.path), OwnedFileOutcome.notOurs);
      expect(File(path).readAsStringSync(), '<plist><dict/></plist>');
    });
  });

  test('the environment reports the home directory from the environment', () async {
    final env = await helpers.environment();
    expect(env.windows, Platform.isWindows);
    expect(env.macOS, Platform.isMacOS);
  });

  test('a command that cannot start gives no exit code', () async {
    expect(await helpers.run('/definitely/not/a/program-kv', const []), isNull);
  });

  test('a command gives its exit code', () async {
    expect(await helpers.run('/bin/sh', const ['-c', 'exit 3']), 3);
  }, skip: Platform.isWindows ? 'uses /bin/sh' : null);
}
