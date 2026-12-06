import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/transport/socket_paths.dart';

void main() {
  group('default socket location', () {
    test('Linux: ~/.keevault<suffix>/agent.sock, displayed with ~', () {
      final location = sshAgentSocketLocation(
        facts: const SshAgentHostFacts(os: SshAgentPathOs.linux, home: '/home/u', realHome: '/home/u'),
        idSuffix: '.dev',
      );
      expect(location.path, '/home/u/.keevault.dev/agent.sock');
      expect(location.displayPath, '~/.keevault.dev/agent.sock');
      expect(location.flatpak, isFalse);
    });

    test('production has no suffix', () {
      final location = sshAgentSocketLocation(
        facts: const SshAgentHostFacts(os: SshAgentPathOs.linux, home: '/home/u', realHome: '/home/u'),
        idSuffix: '',
      );
      expect(location.path, '/home/u/.keevault/agent.sock');
    });

    test('Flatpak: ~/.var/app/<app id>/data/ssh-agent.sock', () {
      final location = sshAgentSocketLocation(
        facts: const SshAgentHostFacts(
          os: SshAgentPathOs.linux,
          home: '/home/u',
          realHome: '/home/u',
          flatpakAppId: 'com.keevault.keevault.beta',
        ),
        idSuffix: '.beta',
      );
      expect(location.path, '/home/u/.var/app/com.keevault.keevault.beta/data/ssh-agent.sock');
      expect(location.displayPath, '~/.var/app/com.keevault.keevault.beta/data/ssh-agent.sock');
      expect(location.flatpak, isTrue);
    });

    test('macOS container: the socket is under the container HOME, displayed under the real home', () {
      const container = '/Users/u/Library/Containers/com.keevault.keevault/Data';
      final location = sshAgentSocketLocation(
        facts: const SshAgentHostFacts(os: SshAgentPathOs.macos, home: container, realHome: '/Users/u'),
        idSuffix: '',
      );
      expect(location.path, '$container/.keevault/agent.sock');
      expect(location.displayPath, '~/Library/Containers/com.keevault.keevault/Data/.keevault/agent.sock');
    });

    test('a trailing slash on HOME is ignored', () {
      final location = sshAgentSocketLocation(
        facts: const SshAgentHostFacts(os: SshAgentPathOs.linux, home: '/home/u/', realHome: '/home/u/'),
        idSuffix: '',
      );
      expect(location.path, '/home/u/.keevault/agent.sock');
    });

    test('a relative HOME is refused', () {
      expect(
        () => sshAgentSocketLocation(
          facts: const SshAgentHostFacts(os: SshAgentPathOs.linux, home: 'home/u', realHome: 'home/u'),
          idSuffix: '',
        ),
        throwsArgumentError,
      );
    });
  });

  group('display path', () {
    test('replaces only the real home, at a path boundary', () {
      expect(sshAgentDisplayPath('/home/u/.keevault/agent.sock', '/home/u'), '~/.keevault/agent.sock');
      expect(sshAgentDisplayPath('/home/ux/.keevault/agent.sock', '/home/u'), '/home/ux/.keevault/agent.sock');
      expect(sshAgentDisplayPath('/home/u', '/home/u'), '~');
      expect(sshAgentDisplayPath('/other/agent.sock', '/home/u'), '/other/agent.sock');
    });

    test('an empty or relative real home leaves the path alone', () {
      expect(sshAgentDisplayPath('/home/u/agent.sock', ''), '/home/u/agent.sock');
      expect(sshAgentDisplayPath('/home/u/agent.sock', 'u'), '/home/u/agent.sock');
    });
  });

  group('sun_path limit, counted in UTF-8 bytes', () {
    test('Linux: 107 bytes fit, 108 do not (stage 0A measured this)', () {
      expect(sshAgentMaxPathBytes(SshAgentPathOs.linux), 107);
      expect(sshAgentPathFits('/${'a' * 106}', SshAgentPathOs.linux), isTrue);
      expect(sshAgentPathFits('/${'a' * 107}', SshAgentPathOs.linux), isFalse);
    });

    test('macOS: 103 bytes fit, 104 do not (UNVERIFIED on macOS)', () {
      expect(sshAgentMaxPathBytes(SshAgentPathOs.macos), 103);
      expect(sshAgentPathFits('/${'a' * 102}', SshAgentPathOs.macos), isTrue);
      expect(sshAgentPathFits('/${'a' * 103}', SshAgentPathOs.macos), isFalse);
    });

    test('multi-byte characters count as their UTF-8 length', () {
      // 'é' is two bytes: 54 of them are 108 bytes, 53 plus one ASCII letter are 107.
      expect(sshAgentPathFits('é' * 54, SshAgentPathOs.linux), isFalse);
      expect(sshAgentPathFits('${'é' * 53}a', SshAgentPathOs.linux), isTrue);
    });
  });
}
