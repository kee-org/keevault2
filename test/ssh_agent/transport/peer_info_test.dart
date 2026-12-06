import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/agent/connection_context.dart';
import 'package:keevault/ssh_agent/transport/peer_info.dart';

Uint8List _u32s(List<int> values) {
  final out = ByteData(values.length * 4);
  for (var i = 0; i < values.length; i++) {
    out.setUint32(i * 4, values[i], Endian.host);
  }
  return out.buffer.asUint8List();
}

void main() {
  group('program identity (remembered approvals)', () {
    SshPeerInfo peer({int pid = 100, int? start = 5, String? exe = '/usr/bin/ssh', List<String>? parents}) =>
        SshPeerInfo(
          pid: pid,
          exePath: exe,
          startTime: start,
          verified: true,
          parentChain: parents ?? const ['/usr/bin/bash', '/usr/bin/gnome-terminal-server'],
        );

    test('a new process of the same program, started from the same place, is the same program', () {
      final first = peer(pid: 100, start: 5);
      final next = peer(pid: 200, start: 9);
      expect(first.identity, isNot(next.identity));
      expect(first.programIdentity, next.programIdentity);
      expect(first.programIdentity, '/usr/bin/ssh</usr/bin/bash</usr/bin/gnome-terminal-server');
    });

    test('another program, or the same program under other parents, is a different program', () {
      expect(peer().programIdentity, isNot(peer(exe: '/usr/bin/ssh-keygen').programIdentity));
      expect(peer().programIdentity, isNot(peer(parents: ['/usr/bin/git', '/usr/bin/bash']).programIdentity));
    });

    test('a peer that cannot be identified has the unknown program identity', () {
      expect(peer(start: null).programIdentity, kUnknownPeerIdentity);
      expect(peer(pid: 0).programIdentity, kUnknownPeerIdentity);
      expect(peer(exe: null).programIdentity, kUnknownPeerIdentity);
    });
  });

  group('/proc/<pid>/stat start time (field 22)', () {
    test('reads field 22 when the command name has spaces and parentheses', () {
      const stat = '1234 (kee (vault) x) S 1 1234 1234 0 -1 4194560 100 0 0 0 5 3 0 0 20 0 1 0 987654 0 0';
      expect(parseProcStatStartTime(stat), 987654);
    });

    test('reads a plain command name', () {
      const stat = '42 (ssh-add) S 1 42 42 0 -1 4194560 1 0 0 0 0 0 0 0 20 0 1 0 55 0 0';
      expect(parseProcStatStartTime(stat), 55);
    });

    test('malformed lines give null', () {
      expect(parseProcStatStartTime('garbage'), isNull);
      expect(parseProcStatStartTime('1 (x'), isNull);
      expect(parseProcStatStartTime('1 (x) S 1'), isNull);
      expect(parseProcStatStartTime('1 (x)'), isNull);
    });
  });

  group('/proc/<pid>/status PPid', () {
    test('finds the PPid line', () {
      const status = 'Name:\tssh-add\nState:\tS (sleeping)\nPPid:\t42\nUid:\t1000\t1000\t1000\t1000\n';
      expect(parseProcStatusPpid(status), 42);
    });

    test('a missing or non-numeric PPid gives null', () {
      expect(parseProcStatusPpid('Name:\tx\n'), isNull);
      expect(parseProcStatusPpid('PPid:\tnot-a-number\n'), isNull);
    });
  });

  group('kernel credential values', () {
    test('SO_PEERCRED: pid, uid and gid are native-endian 32-bit values', () {
      final creds = parseLinuxPeerCredentials(_u32s([123, 1000, 1001]));
      expect(creds, isNotNull);
      expect(creds!.pid, 123);
      expect(creds.uid, 1000);
      expect(creds.gid, 1001);
    });

    test('SO_PEERCRED: a short buffer gives null', () {
      expect(parseLinuxPeerCredentials(Uint8List(8)), isNull);
    });

    test('LOCAL_PEERPID: the pid is read from 4 bytes', () {
      expect(parseMacPeerPid(_u32s([777])), 777);
      expect(parseMacPeerPid(Uint8List(2)), isNull);
    });

    test('LOCAL_PEERCRED: struct xucred version 0 carries the uid at offset 4', () {
      expect(parseMacPeerUid(_u32s([0, 501, 1, 20])), 501);
      expect(parseMacPeerUid(_u32s([1, 501])), isNull, reason: 'unknown struct version');
      expect(parseMacPeerUid(Uint8List(4)), isNull);
    });
  });

  group('buildPeerInfo', () {
    test('verified only when the uid matches and a pid and an executable were read', () {
      final peer = buildPeerInfo(ownUid: 1000, pid: 5, uid: 1000, exePath: '/usr/bin/ssh-add', startTime: 9);
      expect(peer.verified, isTrue);
      expect(peer.pid, 5);
      expect(peer.exePath, '/usr/bin/ssh-add');
      expect(peer.startTime, 9);
    });

    test('a different uid is not verified (the listener refuses it anyway)', () {
      expect(buildPeerInfo(ownUid: 1000, pid: 5, uid: 1001, exePath: '/x').verified, isFalse);
    });

    test('pid 0 (Flatpak, another PID namespace) is not verified', () {
      expect(buildPeerInfo(ownUid: 1000, pid: 0, uid: 1000, exePath: '/x').verified, isFalse);
    });

    test('a missing executable is not verified', () {
      expect(buildPeerInfo(ownUid: 1000, pid: 5, uid: 1000).verified, isFalse);
    });

    test('an unknown uid is not verified and is null', () {
      final peer = buildPeerInfo(ownUid: 1000, pid: 5, exePath: '/x');
      expect(peer.uid, isNull);
      expect(peer.verified, isFalse);
    });

    test('the parent chain is kept as given and cannot be changed', () {
      final peer = buildPeerInfo(ownUid: 1, parentChain: ['/bin/sh']);
      expect(peer.parentChain, ['/bin/sh']);
      expect(() => peer.parentChain.add('/x'), throwsUnsupportedError);
    });
  });

  group('peer identity and the re-check', () {
    const captured = SshPeerInfo(pid: 4242, exePath: '/usr/bin/ssh-add', startTime: 123456, verified: true);

    test('identity is exe|pid|startTime when all three are known', () {
      expect(captured.identity, '/usr/bin/ssh-add|4242|123456');
      expect(captured.isIdentifiable, isTrue);
    });

    test('identity is unknown when the pid, the start time or the executable is missing, or the pid is 0', () {
      const noStart = SshPeerInfo(pid: 4242, exePath: '/usr/bin/ssh-add', verified: true);
      const noExe = SshPeerInfo(pid: 4242, startTime: 1, verified: true);
      const noPid = SshPeerInfo(exePath: '/usr/bin/ssh-add', startTime: 1, verified: true);
      const pidZero = SshPeerInfo(pid: 0, exePath: '/usr/bin/ssh-add', startTime: 1, verified: true);
      for (final peer in [SshPeerInfo.unknown, noStart, noExe, noPid, pidZero]) {
        expect(peer.identity, kUnknownPeerIdentity);
        expect(peer.isIdentifiable, isFalse);
      }
    });

    test('same pid with a different start time gives a different identity', () {
      const reused = SshPeerInfo(pid: 4242, exePath: '/usr/bin/ssh-add', startTime: 123457, verified: true);
      expect(reused.identity, isNot(captured.identity));
    });

    test('the comparison: the same process is the same; a reused pid, a changed exe or a gone process is not', () {
      expect(isSamePeerProcess(captured: captured, current: captured), isTrue);

      const fabricatedStart = SshPeerInfo(pid: 4242, exePath: '/usr/bin/ssh-add', startTime: 999, verified: true);
      expect(isSamePeerProcess(captured: captured, current: fabricatedStart), isFalse);

      const otherExe = SshPeerInfo(pid: 4242, exePath: '/usr/bin/ssh', startTime: 123456, verified: true);
      expect(isSamePeerProcess(captured: captured, current: otherExe), isFalse);

      expect(
        isSamePeerProcess(captured: captured, current: SshPeerInfo.unknown),
        isFalse,
        reason: 'process gone',
      );
    });

    test('a peer that was never identifiable is never the same process', () {
      const noStart = SshPeerInfo(pid: 4242, exePath: '/usr/bin/ssh-add', verified: true);
      expect(isSamePeerProcess(captured: noStart, current: noStart), isFalse);
    });
  });
}
