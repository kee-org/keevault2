// VM-only tests of the Unix socket listener: real sockets in a temporary directory, real ssh-add and ssh-keygen.
// The tests that need ssh tools are skipped when they are not installed.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/agent/connection_context.dart';
import 'package:keevault/ssh_agent/agent/request_handler.dart';
import 'package:keevault/ssh_agent/crypto/dart_ssh_signer.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signer.dart';
import 'package:keevault/ssh_agent/keys/public_key.dart';
import 'package:keevault/ssh_agent/policy/request_classifier.dart';
import 'package:keevault/ssh_agent/protocol/messages.dart';
import 'package:keevault/ssh_agent/transport/agent_listener.dart';
import 'package:keevault/ssh_agent/transport/libc_ffi.dart';
import 'package:keevault/ssh_agent/transport/peer_info.dart';
import 'package:keevault/ssh_agent/transport/socket_paths.dart';

import '../crypto/test_key_loader.dart';

const String _keyName = 'openssh/ed25519-256_plain';
const String _comment = 'kee-vault-test-key';

bool _hasTool(String name) => Process.runSync('sh', ['-c', 'command -v $name']).exitCode == 0;

final bool _sshToolsAvailable = _hasTool('ssh-add') && _hasTool('ssh-keygen');

/// Serves one Ed25519 key, signing with [DartSshSigner]. Records the peer of every identities request.
final class _OneKeyHandler implements SshAgentRequestHandler {
  _OneKeyHandler(this._signer, this._handle, this.blob);

  final DartSshSigner _signer;
  final SshKeyHandle _handle;
  final Uint8List blob;
  final List<SshPeerInfo> peers = [];

  @override
  Future<List<SshAgentIdentity>> identities(SshAgentConnectionContext ctx) async {
    peers.add(ctx.peer);
    return [SshAgentIdentity(keyBlob: blob, comment: _comment)];
  }

  @override
  Future<Uint8List?> sign(SshAgentConnectionContext ctx, SshAgentSignRequest request, SshSignPayload payload) async {
    if (!_sameBytes(request.keyBlob, blob)) return null;
    return _signer.sign(_handle, request.data, flags: request.flags);
  }
}

bool _sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// A path under [dir] whose UTF-8 length is exactly [bytes].
String _pathOfLength(String dir, int bytes) => '$dir/${'a' * (bytes - dir.length - 1)}';

void main() {
  late Directory tmp;
  late String dir;
  final listeners = <SshAgentListener>[];

  setUp(() {
    // Short names keep the paths far below the sun_path limit.
    tmp = Directory.systemTemp.createTempSync('kvl');
    dir = tmp.path;
  });

  tearDown(() async {
    for (final listener in listeners) {
      await listener.stop();
    }
    listeners.clear();
    tmp.deleteSync(recursive: true);
  });

  SshAgentListener listenerAt(String path, {SshAgentRequestHandler? handler, int maxConnections = 32}) {
    final listener = createSshAgentListener(
      path: path,
      handler: handler ?? _NullHandler(),
      maxConnections: maxConnections,
    );
    listeners.add(listener);
    return listener;
  }

  test('stale socket file is replaced; directory 0700 and socket 0600 after start; stop removes the file', () async {
    final sockDir = '$dir/stale';
    Directory(sockDir).createSync();
    final path = '$sockDir/agent.sock';
    // A socket file whose listener has gone: python3 binds and exits without unlinking.
    final made = await Process.run('python3', [
      '-c',
      'import socket,sys; s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1]); s.close()',
      path,
    ]);
    if (made.exitCode != 0) {
      markTestSkipped('python3 is not available to make a stale socket');
      return;
    }
    expect(FileSystemEntity.typeSync(path, followLinks: false), FileSystemEntityType.unixDomainSock);

    final listener = listenerAt(path);
    final result = await listener.start();
    expect(result.status, SshAgentListenerStartStatus.started, reason: result.detail);
    expect(listener.running, isTrue);
    expect(FileStat.statSync(sockDir).mode & 0x1FF, 0x1C0, reason: 'directory must be 0700');
    expect(FileStat.statSync(path).mode & 0x1FF, 0x180, reason: 'socket must be 0600');

    await listener.stop();
    expect(listener.running, isFalse);
    expect(FileSystemEntity.typeSync(path, followLinks: false), FileSystemEntityType.notFound);
  });

  test('a live listener at the path gives a conflict and keeps the first one working', () async {
    final path = '$dir/agent.sock';
    final first = listenerAt(path);
    expect((await first.start()).isStarted, isTrue);

    final second = listenerAt(path);
    final result = await second.start();
    expect(result.status, SshAgentListenerStartStatus.conflict);
    expect(second.running, isFalse);

    // The first listener still accepts connections.
    final client = await Socket.connect(InternetAddress(path, type: InternetAddressType.unix), 0);
    client.destroy();
    await first.stop();
    // The conflicting start must not have removed the first listener's socket before its own stop.
    expect(FileSystemEntity.typeSync(path, followLinks: false), FileSystemEntityType.notFound);
  });

  test('a regular file at the path gives notASocket and is left alone', () async {
    final path = '$dir/agent.sock';
    File(path).writeAsStringSync('not a socket');
    final listener = listenerAt(path);
    final result = await listener.start();
    expect(result.status, SshAgentListenerStartStatus.notASocket);
    expect(File(path).readAsStringSync(), 'not a socket');
  });

  test('a path longer than sun_path gives pathTooLong and creates nothing', () async {
    final path = _pathOfLength('$dir/x', sshAgentMaxPathBytes(SshAgentPathOs.linux) + 1);
    final listener = listenerAt(path);
    final result = await listener.start();
    expect(result.status, SshAgentListenerStartStatus.pathTooLong);
    expect(Directory('$dir/x').existsSync(), isFalse);
  });

  test('a path of exactly the Linux limit binds (107 bytes)', () async {
    if (!Platform.isLinux) {
      markTestSkipped('the 107-byte limit is measured on Linux only');
      return;
    }
    final path = _pathOfLength(dir, 107);
    expect(utf8.encode(path).length, 107);
    final listener = listenerAt(path);
    expect((await listener.start()).isStarted, isTrue);
  });

  test('a socket directory that is a symbolic link is refused', () async {
    final real = Directory('$dir/real')..createSync();
    Link('$dir/link').createSync(real.path);
    final listener = listenerAt('$dir/link/agent.sock');
    final result = await listener.start();
    expect(result.status, SshAgentListenerStartStatus.failed);
    expect(FileSystemEntity.typeSync('${real.path}/agent.sock', followLinks: false), FileSystemEntityType.notFound);
  });

  test('the owner of the socket directory is ours (matches stat -c %u)', () async {
    if (!Platform.isLinux || !_hasTool('stat')) {
      markTestSkipped('needs Linux and stat');
      return;
    }
    final owner = ownerUidOfPath(dir);
    expect(owner, currentUid());
    final statOut = Process.runSync('stat', ['-c', '%u', dir]).stdout.toString().trim();
    expect(owner, int.parse(statOut), reason: 'the stat offset in libc_ffi.dart must match this ABI');
  });

  test('the default location is in the home directory and fits the limit', () {
    final location = defaultSshAgentSocketLocation();
    if (Platform.isWindows) {
      expect(location, isNotNull);
      expect(location!.path.startsWith(r'\\.\pipe\keevault.'), isTrue);
      expect(location.displayPath.startsWith('//./pipe/keevault.'), isTrue);
      return;
    }
    if (!Platform.isLinux && !Platform.isMacOS) {
      expect(location, isNull);
      return;
    }
    expect(location, isNotNull);
    expect(location!.path.endsWith('/agent.sock'), isTrue);
    expect(location.path.contains('/.keevault'), isTrue);
    expect(sshAgentPathFits(location.path, Platform.isLinux ? SshAgentPathOs.linux : SshAgentPathOs.macos), isTrue);
    expect(location.displayPath.startsWith('~') || !location.path.startsWith('/'), isTrue);
  });

  test('connections over the limit are closed at once', () async {
    final path = '$dir/agent.sock';
    final listener = listenerAt(path, maxConnections: 1);
    expect((await listener.start()).isStarted, isTrue);

    final first = await Socket.connect(InternetAddress(path, type: InternetAddressType.unix), 0);
    final second = await Socket.connect(InternetAddress(path, type: InternetAddressType.unix), 0);
    final closed = Completer<void>();
    second.listen((_) {}, onDone: closed.complete, onError: (Object _) => closed.complete());
    await closed.future.timeout(const Duration(seconds: 5));
    first.destroy();
    second.destroy();
  });

  group('with ssh tools', () {
    test(
      'ssh-add lists the served key, peer info is ours, and ssh-keygen signs and verifies through the agent',
      () async {
        if (!_sshToolsAvailable) {
          markTestSkipped('ssh-add or ssh-keygen is not installed');
          return;
        }
        final path = '$dir/agent.sock';
        final key = loadPlainOpensshKeyFile('test/ssh_agent/vectors/$_keyName');
        final signer = DartSshSigner();
        final handle = await signer.load(key);
        final pubLine = File('test/ssh_agent/vectors/$_keyName.pub').readAsStringSync().trim();
        final blob = SshPublicKey.parseAuthorizedKeysLine(pubLine).blob;
        final expectedFingerprint = SshPublicKey.parseAuthorizedKeysLine(pubLine).fingerprintSha256();
        final handler = _OneKeyHandler(signer, handle, blob);
        final listener = listenerAt(path, handler: handler);
        expect((await listener.start()).isStarted, isTrue);
        final env = {'SSH_AUTH_SOCK': path};

        // ssh-add -l
        final list = await Process.run('ssh-add', ['-l'], environment: env);
        expect(list.exitCode, 0, reason: 'ssh-add -l: ${list.stderr}');
        expect(list.stdout.toString(), contains(expectedFingerprint));
        expect(list.stdout.toString(), contains(_comment));
        final fromTool = Process.runSync('ssh-keygen', ['-lf', 'test/ssh_agent/vectors/$_keyName.pub']).stdout;
        expect(fromTool.toString(), contains(expectedFingerprint), reason: 'our fingerprint matches ssh-keygen');

        // Peer of the ssh-add connection: our uid, a verified peer, and the ssh-add executable.
        expect(handler.peers, isNotEmpty);
        final peer = handler.peers.last;
        expect(peer.uid, currentUid());
        expect(peer.pid, isNotNull);
        expect(peer.exePath, isNotNull, reason: 'the peer executable is readable for a local client');
        expect(peer.exePath!.endsWith('ssh-add'), isTrue);
        expect(peer.verified, isTrue);

        // ssh-keygen -Y sign through the agent, then check the signature without any allowed-signers file.
        final message = File('$dir/message.txt')..writeAsStringSync('kee vault agent test\n');
        final sign = await Process.run('ssh-keygen', [
          '-Y',
          'sign',
          '-n',
          'file',
          '-U',
          '-f',
          'test/ssh_agent/vectors/$_keyName.pub',
          message.path,
        ], environment: env);
        expect(sign.exitCode, 0, reason: 'ssh-keygen -Y sign: ${sign.stderr}');
        final sig = '${message.path}.sig';
        expect(File(sig).existsSync(), isTrue);

        final check = await Process.start('ssh-keygen', ['-Y', 'check-novalidate', '-n', 'file', '-s', sig]);
        check.stdin.add(message.readAsBytesSync());
        await check.stdin.close();
        final checkOut = await check.stdout.transform(const SystemEncoding().decoder).join();
        final checkErr = await check.stderr.transform(const SystemEncoding().decoder).join();
        expect(await check.exitCode, 0, reason: 'check-novalidate: $checkErr');
        expect(checkOut + checkErr, contains('Good'));
      },
      timeout: const Timeout(Duration(seconds: 60)),
    );

    test('the peer re-check holds for a live ssh-add and fails for a changed start time', () async {
      if (!_sshToolsAvailable) {
        markTestSkipped('ssh-add is not installed');
        return;
      }
      // A plain listening socket, so the accepted socket is in reach: ssh-add connects, sends its request and waits.
      final path = '$dir/recheck.sock';
      final server = await ServerSocket.bind(InternetAddress(path, type: InternetAddressType.unix), 0);
      addTearDown(server.close);
      final accepted = server.first;
      final ssh = await Process.start('ssh-add', ['-l'], environment: {'SSH_AUTH_SOCK': path});
      addTearDown(() => ssh.kill());
      final socket = await accepted.timeout(const Duration(seconds: 20));
      addTearDown(socket.destroy);

      final ownUid = currentUid();
      final captured = readUnixPeerInfo(socket, ownUid: ownUid);
      expect(captured.isIdentifiable, isTrue, reason: 'pid, start time and executable are readable for ssh-add');
      expect(captured.exePath!.endsWith('ssh-add'), isTrue);

      // The live ssh-add is still the process that connected.
      final hook = unixPeerStillValidHook(socket, captured, ownUid: ownUid);
      expect(hook, isNotNull);
      expect(hook!(), isTrue);

      // A captured start time that does not match the live process (as after pid reuse) fails the comparison.
      final fabricated = SshPeerInfo(
        pid: captured.pid,
        uid: captured.uid,
        exePath: captured.exePath,
        startTime: captured.startTime! + 1,
        verified: true,
      );
      expect(
        isSamePeerProcess(
          captured: fabricated,
          current: readUnixPeerInfo(socket, ownUid: ownUid),
        ),
        isFalse,
      );
      expect(unixPeerStillValidHook(socket, fabricated, ownUid: ownUid)!(), isFalse);
    }, timeout: const Timeout(Duration(seconds: 60)));
  });
}

final class _NullHandler implements SshAgentRequestHandler {
  @override
  Future<List<SshAgentIdentity>> identities(SshAgentConnectionContext ctx) async => const [];

  @override
  Future<Uint8List?> sign(SshAgentConnectionContext ctx, SshAgentSignRequest request, SshSignPayload payload) async =>
      null;
}
