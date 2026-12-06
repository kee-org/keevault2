import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/widgets/ssh_agent/snippets.dart';

void main() {
  group('ssh_config quoting', () {
    test('a plain path is only wrapped in double quotes', () {
      expect(sshConfigQuoted('~/.keevault/agent.sock'), '"~/.keevault/agent.sock"');
    });

    test('spaces stay inside the quotes', () {
      expect(sshConfigQuoted('/home/a b/agent.sock'), '"/home/a b/agent.sock"');
    });

    test('a double quote and a backslash are escaped with a backslash', () {
      expect(sshConfigQuoted(r'/x"y\z'), r'"/x\"y\\z"');
    });
  });

  group('shell quoting', () {
    test('a plain path is wrapped in double quotes', () {
      expect(shellQuoted('/home/a/agent.sock'), '"/home/a/agent.sock"');
    });

    test(r'$, backtick, double quote and backslash are escaped', () {
      expect(shellQuoted(r'/a$b`c"d\e'), r'"/a\$b\`c\"d\\e"');
    });
  });

  group('snippets', () {
    test('all hosts', () {
      expect(sshAllHostsSnippet('~/.keevault/agent.sock'), 'Host *\n  IdentityAgent "~/.keevault/agent.sock"');
    });

    test('one host uses the placeholder host by default and takes another', () {
      expect(
        sshHostSnippet('~/.keevault/agent.sock'),
        'Host example.com\n  IdentityAgent "~/.keevault/agent.sock"\n  IdentitiesOnly yes',
      );
      expect(sshHostSnippet('~/a b.sock', host: 'git.example.org'), startsWith('Host git.example.org\n'));
    });

    test('the shell line uses the real path, quoted for the shell', () {
      expect(
        shellExportSnippet('/home/a b/.keevault/agent.sock'),
        'export SSH_AUTH_SOCK="/home/a b/.keevault/agent.sock"',
      );
    });
  });

  // The quoting is only right if the consumers read it back unchanged, so run the shell line through a real shell
  group('read back by a real shell', () {
    final hostile = ['/tmp/a b/agent.sock', r'/tmp/$HOME/agent "quoted" `date`.sock', r"/tmp/it's\back.sock"];

    for (final path in hostile) {
      test('the export sets SSH_AUTH_SOCK to exactly $path', () {
        final result = Process.runSync(
          'sh',
          ['-c', '${shellExportSnippet(path)}\nprintf %s "\$SSH_AUTH_SOCK"'],
          environment: {'HOME': '/home/nobody'},
        );
        expect(result.exitCode, 0);
        expect(result.stdout, path);
      }, skip: Process.runSync('sh', ['-c', 'true']).exitCode == 0 ? false : 'no sh');
    }
  });
}
