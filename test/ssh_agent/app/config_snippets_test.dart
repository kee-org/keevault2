import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/app/config_snippets.dart';

void main() {
  group('host patterns', () {
    test('plain names, wildcards and negation are accepted', () {
      for (final host in ['github.com', '*.example.com', 'host?', '!internal.example.com', '10.0.0.1']) {
        expect(isValidSshHostPattern(host), isTrue, reason: host);
      }
    });

    test('empty, whitespace, quotes, backslashes, # , and = are refused', () {
      for (final host in ['', 'a b', ' a', '"a"', "a'b", r'a\b', 'a#', 'a,b', 'a=b', 'a\tb', 'a\nb']) {
        expect(isValidSshHostPattern(host), isFalse, reason: host);
      }
    });
  });

  group('ssh_config block', () {
    test('one host, with the public key file, IdentitiesOnly and the agent', () {
      final block = sshConfigBlockForKey(
        hosts: ['github.com'],
        publicKeyPath: '~/.ssh/id_ed25519.pub',
        agentPath: '~/.keevault/agent.sock',
      );
      expect(
        block,
        'Host github.com\n'
        '  IdentityFile "~/.ssh/id_ed25519.pub"\n'
        '  IdentitiesOnly yes\n'
        '  IdentityAgent "~/.keevault/agent.sock"',
      );
    });

    test('several hosts go on one Host line', () {
      final block = sshConfigBlockForKey(hosts: ['github.com', '*.example.com'], publicKeyPath: '~/.ssh/k.pub');
      expect(block.split('\n').first, 'Host github.com *.example.com');
    });

    test('without an agent path there is no IdentityAgent line', () {
      final block = sshConfigBlockForKey(hosts: ['a.example'], publicKeyPath: '~/.ssh/k.pub');
      expect(block, isNot(contains('IdentityAgent')));
      expect(block, contains('IdentitiesOnly yes'));
    });

    test('a path with spaces stays inside the quotes', () {
      final block = sshConfigBlockForKey(
        hosts: ['h'],
        publicKeyPath: '/home/a b/.ssh/id ed.pub',
        agentPath: '/home/a b/agent.sock',
      );
      expect(block, contains('IdentityFile "/home/a b/.ssh/id ed.pub"'));
      expect(block, contains('IdentityAgent "/home/a b/agent.sock"'));
    });

    test('a double quote and a backslash in a path are escaped for ssh_config', () {
      final block = sshConfigBlockForKey(hosts: ['h'], publicKeyPath: r'/x"y\z.pub');
      expect(block, contains(r'IdentityFile "/x\"y\\z.pub"'));
    });

    test('a Windows pipe is written in the //./pipe/ form', () {
      final block = sshConfigBlockForKey(
        hosts: ['h'],
        publicKeyPath: '~/.ssh/k.pub',
        agentPath: r'\\.\pipe\keevault.luckyrat.ssh-agent',
      );
      expect(block, contains('IdentityAgent "//./pipe/keevault.luckyrat.ssh-agent"'));
    });

    test('user adds a User line', () {
      final block = sshConfigBlockForKey(hosts: ['h'], publicKeyPath: '~/.ssh/k.pub', user: 'git');
      expect(block.split('\n')[1], '  User "git"');
    });

    test('no hosts, or an invalid host, is refused', () {
      expect(() => sshConfigBlockForKey(hosts: [], publicKeyPath: '~/.ssh/k.pub'), throwsArgumentError);
      expect(() => sshConfigBlockForKey(hosts: ['a b'], publicKeyPath: '~/.ssh/k.pub'), throwsArgumentError);
    });

    test('sshAgentPathForConfig only rewrites named pipes', () {
      expect(sshAgentPathForConfig(r'\\.\pipe\x'), '//./pipe/x');
      expect(sshAgentPathForConfig('/tmp/agent.sock'), '/tmp/agent.sock');
    });
  });

  group('git signing commands', () {
    test('Linux: format, signing key and allowed signers, all global', () {
      final commands = gitSigningCommands(
        publicKeyPath: '/home/u/.ssh/id_ed25519.pub',
        allowedSignersPath: '/home/u/.ssh/allowed_signers',
        windowsSystemOpenSsh: false,
      );
      expect(commands.map((c) => c.arguments).toList(), [
        ['config', '--global', 'gpg.format', 'ssh'],
        ['config', '--global', 'user.signingkey', '/home/u/.ssh/id_ed25519.pub'],
        ['config', '--global', 'gpg.ssh.allowedSignersFile', '/home/u/.ssh/allowed_signers'],
      ]);
      expect(commands.map((c) => c.display).toList(), [
        'git config --global gpg.format ssh',
        'git config --global user.signingkey /home/u/.ssh/id_ed25519.pub',
        'git config --global gpg.ssh.allowedSignersFile /home/u/.ssh/allowed_signers',
      ]);
    });

    test('Windows adds core.sshCommand and gpg.ssh.program at System32', () {
      final commands = gitSigningCommands(
        publicKeyPath: 'C:/Users/u/.ssh/k.pub',
        allowedSignersPath: 'C:/Users/u/.ssh/allowed_signers',
        windowsSystemOpenSsh: true,
      );
      expect(
        commands.map((c) => c.display),
        containsAllInOrder([
          'git config --global core.sshCommand C:/Windows/System32/OpenSSH/ssh.exe',
          'git config --global gpg.ssh.program C:/Windows/System32/OpenSSH/ssh-keygen.exe',
        ]),
      );
      expect(commands, hasLength(5));
    });

    test('a path with spaces is quoted in the display but passed as one argument', () {
      final command = GitConfigCommand('user.signingkey', '/home/a b/k.pub');
      expect(command.display, 'git config --global user.signingkey "/home/a b/k.pub"');
      expect(command.arguments.last, '/home/a b/k.pub');
    });

    test('unset arguments undo each command', () {
      final command = GitConfigCommand('gpg.format', 'ssh');
      expect(command.unsetArguments, ['config', '--global', '--unset', 'gpg.format']);
      expect(command.unsetDisplay, 'git config --global --unset gpg.format');
    });

    test('commit signing is a separate command, not in the list', () {
      final commands = gitSigningCommands(
        publicKeyPath: '/k.pub',
        allowedSignersPath: '/s',
        windowsSystemOpenSsh: false,
      );
      expect(commands.map((c) => c.key), isNot(contains('commit.gpgsign')));
      expect(gitCommitSignCommand().arguments, ['config', '--global', 'commit.gpgsign', 'true']);
    });
  });

  group('allowed signers', () {
    test('email, then the authorized_keys line', () {
      expect(
        allowedSignersLine(email: 'me@example.com', publicKeyLine: 'ssh-ed25519 AAAAC3 comment\n'),
        'me@example.com ssh-ed25519 AAAAC3 comment',
      );
    });

    test('emails with spaces, quotes or pattern characters are refused', () {
      expect(isValidSigningEmail('me@example.com'), isTrue);
      for (final email in ['me example@x.y', 'a"b@c.d', 'nope', '*@example.com', 'a@b@c', '']) {
        expect(isValidSigningEmail(email), isFalse, reason: email);
      }
    });
  });

  group('environment.d', () {
    test('the file is the marker line and SSH_AUTH_SOCK', () {
      final content = environmentDFile('/home/u/.keevault/agent.sock');
      expect(content, startsWith('# Kee Vault SSH agent'));
      expect(content, contains('\nSSH_AUTH_SOCK=/home/u/.keevault/agent.sock\n'));
      expect(isKeeVaultEnvironmentDFile(content), isTrue);
    });

    test('a path with spaces is double quoted', () {
      expect(environmentDFile('/home/a b/agent.sock'), contains('SSH_AUTH_SOCK="/home/a b/agent.sock"\n'));
    });

    test('a file that is not ours is recognised as not ours', () {
      expect(isKeeVaultEnvironmentDFile('SSH_AUTH_SOCK=/x\n'), isFalse);
    });

    test('the path is <home>/.config/environment.d/60-keevault-ssh-agent.conf', () {
      expect(sshEnvironmentDPath('/h'), '/h/.config/environment.d/60-keevault-ssh-agent.conf');
    });
  });

  group('LaunchAgent plist', () {
    test('runs launchctl setenv at load, with the path as one argument', () {
      final plist = launchAgentPlist('/Users/a/.keevault/agent.sock', sshLaunchAgentLabel);
      expect(plist, contains('<string>$sshLaunchAgentLabel</string>'));
      expect(
        plist,
        contains(
          '  <array>\n'
          '    <string>/bin/launchctl</string>\n'
          '    <string>setenv</string>\n'
          '    <string>SSH_AUTH_SOCK</string>\n'
          '    <string>/Users/a/.keevault/agent.sock</string>\n'
          '  </array>',
        ),
      );
      expect(plist, contains('<key>RunAtLoad</key>\n  <true/>'));
      expect(isKeeVaultLaunchAgentPlist(plist), isTrue);
    });

    test('the path is XML escaped', () {
      final plist = launchAgentPlist('/Users/a&b/<x>.sock', 'l');
      expect(plist, contains('<string>/Users/a&amp;b/&lt;x&gt;.sock</string>'));
    });

    test('the plist path is <home>/Library/LaunchAgents/<label>.plist', () {
      expect(sshLaunchAgentPath('/Users/a'), '/Users/a/Library/LaunchAgents/$sshLaunchAgentLabel.plist');
    });
  });

  test('shellWord quotes only when needed', () {
    expect(shellWord('/tmp/a.sock'), '/tmp/a.sock');
    expect(shellWord(r'/a b$c'), r'"/a b\$c"');
  });
}
