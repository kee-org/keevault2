// End to end on Linux (stage 2G, with the 4A policy cases): the real SshAgentController, the real SshKeyRegistry and the
// real Unix listener, over an in-memory unlocked vault with three keys, driven by the OpenSSH and PuTTY clients on this
// machine. ssh, ssh-add, ssh-keygen and git are found on PATH. sshd comes from SSHD (or PATH) and plink from PLINK (or
// PATH). A throwaway sshd runs as the current user on 127.0.0.1 on a free port, with its own host key.
//
// Run with tool/e2e_ssh_agent/run.sh, or: flutter test -t e2e test/ssh_agent/e2e/. The group skips with a reason when a
// tool is missing. Every process has a timeout and is killed, and every temporary directory is removed, in tear down.
// The agent's log lines (data-free) are included in the failure messages.
@TestOn('vm')
@Tags(['e2e'])
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/ssh_agent/app/key_registry.dart';
import 'package:keevault/ssh_agent/app/ssh_agent_settings.dart';
import 'package:keevault/ssh_agent/crypto/native_ssh_signer.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signer.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signer_factory.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_settings.dart';
import 'package:keevault/ssh_agent/keeagent/keevault_ssh_policy.dart';
import 'package:keevault/ssh_agent/keeagent/ssh_key_entry.dart';
import 'package:keevault/ssh_agent/keeagent/ssh_key_entry_builder.dart';
import 'package:keevault/ssh_agent/keys/key_generator.dart';
import 'package:keevault/ssh_agent/policy/approval.dart';
import 'package:keevault/ssh_agent/ssh_agent_controller.dart';
import 'package:keevault/ssh_agent/ssh_agent_ui_delegate.dart';
import 'package:keevault/ssh_agent/agent/request_handler.dart';
import 'package:keevault/ssh_agent/transport/agent_listener.dart';

import '../app/ssh_agent_app_test_support.dart';

const Duration _processTimeout = Duration(seconds: 30);
const Timeout _testTimeout = Timeout(Duration(minutes: 3));

/// Short, so that the lock case does not wait for the default 60 s.
const Duration _unlockTimeout = Duration(seconds: 2);

const String _email = 'kv-e2e@example.invalid';

// ---- Tools -------------------------------------------------------------------------------------------------------------

/// The first regular file called [name] on PATH, or null.
String? _onPath(String name) {
  for (final dir in (Platform.environment['PATH'] ?? '').split(':')) {
    if (dir.isEmpty) continue;
    final candidate = '$dir/$name';
    if (FileSystemEntity.typeSync(candidate) == FileSystemEntityType.file) return candidate;
  }
  return null;
}

/// The tool named by [envName] (which must exist), else [fallback] on PATH, else null.
String? _toolPath(String envName, String fallback) {
  final fromEnv = Platform.environment[envName];
  if (fromEnv != null && fromEnv.isNotEmpty) {
    return FileSystemEntity.typeSync(fromEnv) == FileSystemEntityType.file ? fromEnv : null;
  }
  return _onPath(fallback);
}

final String? _sshdPath = _toolPath('SSHD', 'sshd');
final String? _plinkPath = _toolPath('PLINK', 'plink');

/// Why the whole group cannot run, or null.
String? _groupSkipReason() {
  for (final tool in ['ssh', 'ssh-add', 'ssh-keygen', 'git']) {
    if (_onPath(tool) == null) return '$tool is not on PATH';
  }
  if (_sshdPath == null) return 'sshd not found (set SSHD to its path, or put sshd on PATH)';
  return null;
}

// ---- Processes ---------------------------------------------------------------------------------------------------------

final class _Run {
  const _Run(this.exitCode, this.stdout, this.stderr, {required this.timedOut});

  final int exitCode;
  final String stdout;
  final String stderr;
  final bool timedOut;

  String describe() => '${timedOut ? 'timed out' : 'exit $exitCode'}\n--- stdout\n$stdout\n--- stderr\n$stderr';
}

/// Runs [exe] until it exits or [timeout] passes (then it is killed). [stdin] is written and closed.
Future<_Run> _run(
  String exe,
  List<String> args, {
  Map<String, String>? env,
  String stdin = '',
  Duration timeout = _processTimeout,
}) async {
  final process = await Process.start(exe, args, environment: env);
  final out = StringBuffer();
  final err = StringBuffer();
  final outDone = process.stdout.transform(utf8.decoder).forEach(out.write);
  final errDone = process.stderr.transform(utf8.decoder).forEach(err.write);
  process.stdin.add(utf8.encode(stdin));
  unawaited(process.stdin.close().then<void>((_) {}, onError: (Object _) {}));

  var timedOut = false;
  final code = await process.exitCode.timeout(
    timeout,
    onTimeout: () {
      timedOut = true;
      process.kill(ProcessSignal.sigkill);
      return -1;
    },
  );
  await Future.wait<void>([outDone, errDone]).timeout(const Duration(seconds: 5), onTimeout: () => <void>[]);
  return _Run(code, out.toString(), err.toString(), timedOut: timedOut);
}

Future<String> _currentUser() async {
  final r = await _run('id', ['-un']);
  expect(r.exitCode, 0, reason: r.describe());
  return r.stdout.trim();
}

/// A TCP port that was free a moment ago, on 127.0.0.1.
Future<int> _freePort() async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = server.port;
  await server.close();
  return port;
}

Future<void> _waitForPort(int port) async {
  final deadline = DateTime.now().add(const Duration(seconds: 10));
  while (true) {
    try {
      final socket = await Socket.connect('127.0.0.1', port, timeout: const Duration(seconds: 1));
      socket.destroy();
      return;
    } on SocketException {
      if (DateTime.now().isAfter(deadline)) rethrow;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }
}

List<String> _lines(String text) => text.split('\n').where((l) => l.trim().isNotEmpty).toList();

// ---- Keys --------------------------------------------------------------------------------------------------------------

/// One key for the vault, generated once for the whole group: its KeeAgent attachments, its public line and its
/// fingerprint.
final class _KeyFixture {
  const _KeyFixture({
    required this.name,
    required this.attachment,
    required this.privateBytes,
    required this.publicBytes,
    required this.fingerprint,
    this.passphrase,
  });

  /// A short name: `ed25519`, `ecdsa`, `rsa`. Used for file names.
  final String name;

  /// The protected attachment name (`id_ed25519` and so on).
  final String attachment;
  final Uint8List privateBytes;

  /// The `.pub` attachment (one authorized_keys line with a newline).
  final Uint8List publicBytes;
  final String fingerprint;
  final String? passphrase;

  String get publicLine => utf8.decode(publicBytes).trim();

  static Future<_KeyFixture> generate(String name, SshKeyGenerationType type, {String? passphrase}) async {
    final key = await generateSshKey(type, comment: 'kv-e2e-$name');
    try {
      final built = buildNewSshKeyEntry(key, passphrase: passphrase, baseName: 'id_$name');
      return _KeyFixture(
        name: name,
        attachment: built.privateName,
        privateBytes: built.privateBytes,
        publicBytes: built.publicBytes,
        fingerprint: key.publicKey.fingerprintSha256(),
        passphrase: passphrase,
      );
    } finally {
      key.wipe();
    }
  }
}

/// The keys, generated once for the group. The ECDSA key is encrypted with the test passphrase (the Password field).
late List<_KeyFixture> _fixtures;

// ---- Fakes -------------------------------------------------------------------------------------------------------------

final class _TestSettings implements SshAgentSettingsSource {
  @override
  bool enabled = true;

  @override
  SshAgentListWhileLocked listWhileLocked = SshAgentListWhileLocked.empty;

  @override
  String socketPath = '';

  @override
  bool closeHides = true;

  @override
  SshApprovalDefault approvalMode = SshApprovalDefault.rememberUntilLock;

  @override
  bool pageantPipe = false;

  @override
  bool pageantWindow = false;
}

/// The UI. Direct and forwarded requests have their own answers. Every prompt and every signature is recorded.
final class _TestDelegate implements SshAgentUiDelegate {
  SshApprovalDecision directAnswer = SshApprovalDecision.allowOnce;
  SshApprovalDecision forwardedAnswer = SshApprovalDecision.allowOnce;
  int unlockRequests = 0;
  final List<SshApprovalRequest> requests = [];
  final List<SshAgentUseNotice> uses = [];
  final List<String> conflicts = [];
  final List<SshAgentListenerStartStatus> failures = [];
  final List<(String, SshKeyRegistryReason)> keyProblems = [];

  @override
  void requestUnlock() => unlockRequests++;

  @override
  void focusApp() {}

  @override
  void openEntry(String entryUuid) {}

  @override
  Future<SshApprovalDecision> requestApproval(SshApprovalRequest request) async {
    requests.add(request);
    return request.forwarded ? forwardedAnswer : directAnswer;
  }

  @override
  void reportConflict(String path) => conflicts.add(path);

  @override
  void reportFailure(SshAgentListenerStartStatus status) => failures.add(status);

  @override
  void reportKeyProblem(String entryUuid, SshKeyRegistryReason reason) => keyProblems.add((entryUuid, reason));

  @override
  void notifyUse(SshAgentUseNotice notice) => uses.add(notice);
}

// ---- Harness -----------------------------------------------------------------------------------------------------------

SshAgentListener _unixListenerFactory({
  required String path,
  required SshAgentRequestHandler handler,
  int maxConnections = 32,
  void Function(String)? log,
  bool pageantPipe = false,
  bool pageantWindow = false,
}) => createSshAgentListener(path: path, handler: handler, maxConnections: maxConnections, log: log);

/// The agent under test in one temporary directory: an in-memory vault with the three keys, the real registry and
/// controller, and the fakes for the port, settings and UI.
final class _Harness {
  _Harness(this.dir) : sockPath = '${dir.path}/agent.sock' {
    settings.socketPath = sockPath;
  }

  final Directory dir;
  final String sockPath;
  final KdbxFile file = memoryVault();
  late final FakeSshAgentVaultPort port = FakeSshAgentVaultPort(file);
  final _TestSettings settings = _TestSettings();
  final _TestDelegate delegate = _TestDelegate();
  final List<String> logs = [];
  final Map<String, KdbxEntry> entries = {};

  SshSigner? signer;
  SshKeyRegistry? registry;
  SshAgentController? controller;

  Map<String, String> get agentEnv => {'SSH_AUTH_SOCK': sockPath};

  String get logText => logs.join('\n');

  String pubPath(_KeyFixture f) => '${dir.path}/${f.name}.pub';

  _KeyFixture fixture(String name) => _fixtures.firstWhere((f) => f.name == name);

  /// Adds one entry per fixture to the vault (default KeeAgent settings unless [settingsByName] has one) and writes the
  /// `.pub` files beside the harness.
  void addKeys({Map<String, KeeAgentSettings>? settingsByName}) {
    for (final (index, f) in _fixtures.indexed) {
      entries[f.name] = addKeyEntry(
        file,
        title: 'kv-e2e ${f.name}',
        keyFile: f.attachment,
        keyBytes: f.privateBytes,
        passphrase: f.passphrase,
        publicKeyFile: f.publicBytes,
        settings: settingsByName?[f.name],
        order: index,
      );
      File(pubPath(f)).writeAsBytesSync(f.publicBytes);
    }
  }

  /// Creates the signer, registry, controller and listener. The vault is open.
  Future<void> start() async {
    final signer = await createSshSigner(log: logs.add);
    this.signer = signer;
    final registry = SshKeyRegistry(port: port, signer: signer, log: logs.add);
    this.registry = registry;
    final controller = SshAgentController(
      port: port,
      registry: registry,
      delegate: delegate,
      settings: settings,
      // The real Unix listener. The default factory also reads the Windows-only Pageant settings from `Settings`,
      // which is not initialised here, so the factory is given directly.
      listenerFactory: _unixListenerFactory,
      unlockTimeout: _unlockTimeout,
      log: logs.add,
    );
    this.controller = controller;
    await controller.start();
    expect(controller.status.value, isA<SshAgentStatusRunning>(), reason: 'the agent did not start\n$logText');
  }

  Future<void> close() async {
    final controller = this.controller;
    if (controller != null) {
      await controller.stop();
      controller.dispose();
    }
    registry?.dispose();
    signer?.releaseAll();
    port.dispose();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }
}

/// A fresh harness with the keys in the vault, not yet started. Its directory and agent are removed at tear down.
_Harness _prepare({Map<String, KeeAgentSettings>? settingsByName}) {
  final dir = Directory.systemTemp.createTempSync('kv-e2e-');
  final harness = _Harness(dir);
  addTearDown(harness.close);
  harness.addKeys(settingsByName: settingsByName);
  return harness;
}

/// A fresh harness, started.
Future<_Harness> _open() async {
  final harness = _prepare();
  await harness.start();
  return harness;
}

/// Sets the policy of one key, then saves the vault so the registry reads it again.
void _setPolicy(_Harness h, String name, KeeVaultSshPolicy policy) {
  SshKeyEntryWriter.setPolicy(h.entries[name]!, policy);
  h.port.save();
}

// ---- sshd --------------------------------------------------------------------------------------------------------------

final class _Sshd {
  _Sshd({
    required this.port,
    required this.user,
    required this.hostFingerprint,
    required this.hostPublicLine,
    required this.knownHosts,
    required this.process,
    required this.log,
  });

  final int port;
  final String user;

  /// `SHA256:...` of the host key, as `ssh-keygen -lf` prints it.
  final String hostFingerprint;

  /// The host key as an authorized_keys line (for KeeAgent destination constraints).
  final String hostPublicLine;
  final String knownHosts;
  final Process process;
  final StringBuffer log;

  Future<void> stop() async {
    process.kill(ProcessSignal.sigterm);
    await process.exitCode.timeout(
      const Duration(seconds: 5),
      onTimeout: () {
        process.kill(ProcessSignal.sigkill);
        return -1;
      },
    );
  }
}

/// Starts a non-root sshd on 127.0.0.1 with its own host key and an AuthorizedKeysFile holding [authorizedLines]. It is
/// stopped at tear down (before the harness directory is removed).
Future<_Sshd> _startSshd(_Harness h, {required String name, required List<String> authorizedLines}) async {
  final dir = Directory('${h.dir.path}/$name')..createSync();
  final user = await _currentUser();
  final port = await _freePort();

  final hostKey = '${dir.path}/hostkey';
  final keygen = await _run('ssh-keygen', ['-q', '-t', 'ed25519', '-N', '', '-C', 'kv-e2e-host', '-f', hostKey]);
  expect(keygen.exitCode, 0, reason: keygen.describe());
  final hostPublicLine = File('$hostKey.pub').readAsStringSync().trim();
  final fingerprint = await _run('ssh-keygen', ['-lf', '$hostKey.pub']);
  expect(fingerprint.exitCode, 0, reason: fingerprint.describe());
  final hostFingerprint = fingerprint.stdout.trim().split(' ')[1];

  final authorized = '${dir.path}/authorized_keys';
  File(authorized).writeAsStringSync('${authorizedLines.join('\n')}\n');
  final config = '${dir.path}/sshd_config';
  File(config).writeAsStringSync(
    [
      'Port $port',
      'ListenAddress 127.0.0.1',
      'HostKey $hostKey',
      'PidFile ${dir.path}/sshd.pid',
      'UsePAM no',
      'StrictModes no',
      'AuthorizedKeysFile $authorized',
      'PubkeyAuthentication yes',
      'PasswordAuthentication no',
      'KbdInteractiveAuthentication no',
      'AllowAgentForwarding yes',
      'LogLevel VERBOSE',
      '',
    ].join('\n'),
  );

  final process = await Process.start(_sshdPath!, ['-D', '-e', '-f', config]);
  final log = StringBuffer();
  unawaited(process.stdout.transform(utf8.decoder).forEach(log.write));
  unawaited(process.stderr.transform(utf8.decoder).forEach(log.write));
  final sshd = _Sshd(
    port: port,
    user: user,
    hostFingerprint: hostFingerprint,
    hostPublicLine: hostPublicLine,
    knownHosts: '${dir.path}/known_hosts',
    process: process,
    log: log,
  );
  addTearDown(sshd.stop);
  try {
    await _waitForPort(port);
  } on SocketException {
    fail('sshd did not listen on port $port\n${log.toString()}');
  }
  return sshd;
}

/// ssh options that use the harness agent and offer exactly the key in [pubPath].
List<String> _sshArgs(_Harness h, _Sshd d, String pubPath, {bool forwardAgent = false}) => [
  '-F',
  '/dev/null',
  '-o',
  'BatchMode=yes',
  '-o',
  'ConnectTimeout=10',
  '-o',
  'IdentityAgent=${h.sockPath}',
  '-o',
  'IdentitiesOnly=yes',
  '-o',
  'IdentityFile=$pubPath',
  '-o',
  'StrictHostKeyChecking=no',
  '-o',
  'UserKnownHostsFile=${d.knownHosts}',
  if (forwardAgent) '-A',
  '-p',
  '${d.port}',
];

Future<_Run> _login(_Harness h, _Sshd d, _KeyFixture key) =>
    _run('ssh', [..._sshArgs(h, d, h.pubPath(key)), '${d.user}@127.0.0.1', 'true']);

/// `ssh -A` into the sshd, then, from inside it: `ssh-add -l` through the forwarded socket, and a login back to the same
/// sshd with the ed25519 key (`nested/ed25519.pub`) from the forwarded agent. Prints `list-rc=` and `nested-rc=` lines.
Future<_Run> _forwardedSession(_Harness h, _Sshd d) {
  final nestedKey = '${h.dir.path}/nested/ed25519.pub';
  final remote = [
    'ssh-add -l',
    'echo list-rc=\$?',
    'ssh -F /dev/null -o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=no '
        '-o UserKnownHostsFile=${d.knownHosts} -o IdentitiesOnly=yes -o IdentityFile=$nestedKey '
        '-p ${d.port} ${d.user}@127.0.0.1 true',
    'echo nested-rc=\$?',
  ].join('; ');
  return _run('ssh', [
    ..._sshArgs(h, d, h.pubPath(h.fixture('ed25519')), forwardAgent: true),
    '${d.user}@127.0.0.1',
    remote,
  ]);
}

/// Copies the ed25519 public key to where the nested login in [_forwardedSession] reads it.
void _prepareNestedKey(_Harness h) {
  Directory('${h.dir.path}/nested').createSync();
  File(h.pubPath(h.fixture('ed25519'))).copySync('${h.dir.path}/nested/ed25519.pub');
}

List<String> _allKeyLines() => [for (final f in _fixtures) f.publicLine];

// ---- Tests -------------------------------------------------------------------------------------------------------------

void main() {
  late PlatformCapabilities originalCapabilities;

  setUp(() {
    originalCapabilities = PlatformCapabilities.current;
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isLinux: true);
  });

  tearDown(() {
    PlatformCapabilities.current = originalCapabilities;
  });

  group('SSH agent end to end (Linux)', () {
    setUpAll(() async {
      _fixtures = [
        await _KeyFixture.generate('ed25519', SshKeyGenerationType.ed25519),
        await _KeyFixture.generate('ecdsa', SshKeyGenerationType.ecdsaP256, passphrase: testPassphrase),
        await _KeyFixture.generate('rsa', SshKeyGenerationType.rsa3072),
      ];
    });

    test('the native signer is in use when KV_SSH_CRYPTO_LIB is set', () async {
      final h = await _open();
      if (Platform.environment['KV_SSH_CRYPTO_LIB']?.isNotEmpty ?? false) {
        expect(h.signer, isA<NativeSshSigner>(), reason: h.logText);
      }
    }, timeout: _testTimeout);

    test('1: ssh-add -l lists the three vault keys', () async {
      final h = await _open();
      final r = await _run('ssh-add', ['-l'], env: h.agentEnv);
      expect(r.exitCode, 0, reason: '${r.describe()}\n${h.logText}');
      expect(_lines(r.stdout), hasLength(3));
      for (final f in _fixtures) {
        expect(r.stdout, contains(f.fingerprint), reason: f.name);
      }
    }, timeout: _testTimeout);

    test('2: ssh-keygen -Y sign through the agent, and the signature checks', () async {
      final h = await _open();
      final allowed = File('${h.dir.path}/allowed_signers')
        ..writeAsStringSync('${[for (final f in _fixtures) '$_email ${f.publicLine}'].join('\n')}\n');
      for (final f in _fixtures) {
        final data = File('${h.dir.path}/sign-${f.name}.txt')..writeAsStringSync('kee vault ${f.name}\n');
        final sign = await _run('ssh-keygen', [
          '-Y',
          'sign',
          '-n',
          'file',
          '-U',
          '-f',
          h.pubPath(f),
          data.path,
        ], env: h.agentEnv);
        expect(sign.exitCode, 0, reason: '${f.name}: ${sign.describe()}\n${h.logText}');
        final sig = '${data.path}.sig';
        final check = await _run(
          'ssh-keygen',
          ['-Y', 'check-novalidate', '-n', 'file', '-s', sig],
          env: h.agentEnv,
          stdin: data.readAsStringSync(),
        );
        expect(check.exitCode, 0, reason: '${f.name}: ${check.describe()}');
        final verify = await _run(
          'ssh-keygen',
          ['-Y', 'verify', '-f', allowed.path, '-I', _email, '-n', 'file', '-s', sig],
          env: h.agentEnv,
          stdin: data.readAsStringSync(),
        );
        expect(verify.exitCode, 0, reason: '${f.name}: ${verify.describe()}');
      }
    }, timeout: _testTimeout);

    test('3: ssh logs in with each key on its own, with the session bound to the sshd host key', () async {
      final h = _prepare();
      await h.start();
      // Every login prompts, so the binding of each one is visible in its prompt.
      h.settings.approvalMode = SshApprovalDefault.askEveryTime;
      final d = await _startSshd(h, name: 'sshd', authorizedLines: _allKeyLines());

      for (final f in _fixtures) {
        final before = h.delegate.requests.length;
        final r = await _login(h, d, f);
        expect(r.exitCode, 0, reason: '${f.name}: ${r.describe()}\nsshd:\n${d.log}\n${h.logText}');
        final logins = h.delegate.requests
            .skip(before)
            .where((q) => q.payloadKind == SshApprovalPayloadKind.userAuth)
            .toList();
        expect(logins, isNotEmpty, reason: f.name);
        for (final q in logins) {
          expect(q.forwarded, isFalse, reason: f.name);
          expect(q.hostFingerprint, d.hostFingerprint, reason: '${f.name}: session binding');
          expect(q.user, d.user, reason: f.name);
          expect(q.fingerprint, f.fingerprint, reason: f.name);
        }
      }
    }, timeout: _testTimeout);

    test(
      '4: plink logs in with the agent (no session binding, so the scope is unknown)',
      () async {
        final h = _prepare();
        await h.start();
        final d = await _startSshd(h, name: 'sshd', authorizedLines: _allKeyLines());
        final before = h.delegate.requests.length;

        final r = await _run(_plinkPath!, [
          '-agent',
          '-ssh',
          '-batch',
          '-P',
          '${d.port}',
          '-hostkey',
          d.hostFingerprint,
          '${d.user}@127.0.0.1',
          'true',
        ], env: h.agentEnv);
        expect(r.exitCode, 0, reason: '${r.describe()}\nsshd:\n${d.log}\n${h.logText}');
        final logins = h.delegate.requests
            .skip(before)
            .where((q) => q.payloadKind == SshApprovalPayloadKind.userAuth)
            .toList();
        expect(logins, isNotEmpty);
        for (final q in logins) {
          expect(q.hostFingerprint, isNull, reason: 'plink sends no session-bind');
          expect(q.forwarded, isFalse);
        }
      },
      timeout: _testTimeout,
      skip: _plinkPath == null ? 'plink not found (set PLINK to its path, or put plink on PATH)' : null,
    );

    test('5: git commit with gpg.format=ssh signs through the agent, and verify-commit passes', () async {
      final h = await _open();
      final ed = h.fixture('ed25519');
      final home = Directory('${h.dir.path}/home')..createSync();
      final repo = '${h.dir.path}/repo';
      // Isolated from the user's git configuration.
      final gitEnv = {
        ...h.agentEnv,
        'HOME': home.path,
        'GIT_CONFIG_NOSYSTEM': '1',
        'GIT_CONFIG_GLOBAL': '${home.path}/gitconfig',
      };
      final init = await _run('git', ['init', '-q', repo], env: gitEnv);
      expect(init.exitCode, 0, reason: init.describe());
      for (final args in [
        ['config', 'user.name', 'Kee Vault e2e'],
        ['config', 'user.email', _email],
      ]) {
        final r = await _run('git', ['-C', repo, ...args], env: gitEnv);
        expect(r.exitCode, 0, reason: r.describe());
      }

      final commit = await _run('git', [
        '-C',
        repo,
        '-c',
        'gpg.format=ssh',
        '-c',
        'user.signingkey=${h.pubPath(ed)}',
        '-c',
        'commit.gpgsign=true',
        'commit',
        '--allow-empty',
        '-m',
        'test',
      ], env: gitEnv);
      expect(commit.exitCode, 0, reason: '${commit.describe()}\n${h.logText}');

      final allowed = File('${h.dir.path}/git_allowed_signers')..writeAsStringSync('$_email ${ed.publicLine}\n');
      final verify = await _run('git', [
        '-C',
        repo,
        '-c',
        'gpg.format=ssh',
        '-c',
        'gpg.ssh.allowedSignersFile=${allowed.path}',
        'verify-commit',
        'HEAD',
      ], env: gitEnv);
      expect(verify.exitCode, 0, reason: verify.describe());
      expect('${verify.stdout}${verify.stderr}', contains('Good "git" signature'));
    }, timeout: _testTimeout);

    test('6: a locked vault keeps the cached list, and a signature fails within the unlock timeout', () async {
      final h = await _open();
      final ed = h.fixture('ed25519');
      final data = File('${h.dir.path}/lock.txt')..writeAsStringSync('locked\n');
      final sign = ['-Y', 'sign', '-n', 'file', '-U', '-f', h.pubPath(ed), data.path];

      h.port.close();

      final list = await _run('ssh-add', ['-l'], env: h.agentEnv);
      expect(list.exitCode, 0, reason: list.describe());
      expect(_lines(list.stdout), hasLength(3), reason: 'the cached list is offered while locked');

      final unlockRequestsBefore = h.delegate.unlockRequests;
      final watch = Stopwatch()..start();
      final failed = await _run('ssh-keygen', sign, env: h.agentEnv);
      watch.stop();
      expect(failed.timedOut, isFalse, reason: failed.describe());
      expect(failed.exitCode, isNot(0), reason: 'a signature while locked must fail');
      expect(failed.stderr, contains('agent refused operation'), reason: failed.describe());
      expect(h.delegate.unlockRequests, greaterThan(unlockRequestsBefore));
      expect(watch.elapsed, greaterThanOrEqualTo(_unlockTimeout - const Duration(milliseconds: 200)));
      expect(watch.elapsed, lessThan(const Duration(seconds: 20)));

      h.port.open();
      final after = await _run('ssh-keygen', sign, env: h.agentEnv);
      expect(after.exitCode, 0, reason: 'after unlock: ${after.describe()}\n${h.logText}');
    }, timeout: _testTimeout);

    test('7a: a forwarded login is refused by policy when the key does not allow forwarding', () async {
      final h = await _open();
      final d = await _startSshd(h, name: 'sshd', authorizedLines: _allKeyLines());
      _prepareNestedKey(h);
      h.delegate.forwardedAnswer = SshApprovalDecision.allowOnce;

      final r = await _forwardedSession(h, d);
      expect(r.exitCode, 0, reason: '${r.describe()}\nsshd:\n${d.log}\n${h.logText}');
      expect(r.stdout, contains('list-rc=0'));
      for (final f in _fixtures) {
        expect(r.stdout, contains(f.fingerprint), reason: 'ssh-add -l through the forwarded socket');
      }
      expect(r.stdout, isNot(contains('nested-rc=0')), reason: 'the forwarded login must be refused');
      expect(r.stderr, contains('Permission denied'), reason: r.describe());
      expect(h.delegate.requests.where((q) => q.forwarded), isEmpty, reason: 'policy refuses without a prompt');
    }, timeout: _testTimeout);

    test('7b: a forwarded login is refused when the user denies the prompt', () async {
      final h = await _open();
      final d = await _startSshd(h, name: 'sshd', authorizedLines: _allKeyLines());
      _prepareNestedKey(h);
      _setPolicy(h, 'ed25519', const KeeVaultSshPolicy(allowForwarded: true));
      h.delegate.forwardedAnswer = SshApprovalDecision.deny;

      final r = await _forwardedSession(h, d);
      expect(r.exitCode, 0, reason: '${r.describe()}\nsshd:\n${d.log}\n${h.logText}');
      expect(r.stdout, contains('list-rc=0'));
      expect(r.stdout, isNot(contains('nested-rc=0')), reason: 'a denied forwarded login must fail');
      expect(r.stderr, contains('Permission denied'), reason: r.describe());
      final forwarded = h.delegate.requests.where((q) => q.forwarded).toList();
      expect(forwarded, hasLength(1));
      expect(forwarded.single.hostFingerprint, d.hostFingerprint);
    }, timeout: _testTimeout);

    test('7c: an approved forwarded login succeeds, and a remembered approval never applies to it', () async {
      final h = await _open();
      final d = await _startSshd(h, name: 'sshd', authorizedLines: _allKeyLines());
      _prepareNestedKey(h);
      _setPolicy(h, 'ed25519', const KeeVaultSshPolicy(allowForwarded: true));

      h.delegate.forwardedAnswer = SshApprovalDecision.allowOnce;
      final first = await _forwardedSession(h, d);
      expect(first.exitCode, 0, reason: '${first.describe()}\nsshd:\n${d.log}\n${h.logText}');
      expect(first.stdout, contains('nested-rc=0'));
      expect(h.delegate.requests.where((q) => q.forwarded), hasLength(1));

      // "Allow and remember" is answered to a forwarded request, but the agent must ask again next time.
      h.delegate.forwardedAnswer = SshApprovalDecision.allowAndRemember;
      for (var round = 2; round <= 3; round++) {
        final r = await _forwardedSession(h, d);
        expect(r.exitCode, 0, reason: '${r.describe()}\n${h.logText}');
        expect(r.stdout, contains('nested-rc=0'), reason: 'round $round');
        expect(
          h.delegate.requests.where((q) => q.forwarded),
          hasLength(round),
          reason: 'round $round: a forwarded request is prompted every time',
        );
      }
    }, timeout: _testTimeout);

    test('8: a destination constraint allows the bound host key and refuses another without a prompt', () async {
      final h = _prepare();
      final d = await _startSshd(h, name: 'sshd', authorizedLines: _allKeyLines());
      final ed = h.fixture('ed25519');

      KeeAgentSettings constrainedTo(String hostKeyLine) => KeeAgentSettings(
        allowUseOfSshKey: true,
        addAtDatabaseOpen: true,
        useDestinationConstraintWhenAdding: true,
        destinationConstraints: [
          KeeAgentDestinationConstraint(toHostKeys: [KeeAgentHostKey(hostKey: hostKeyLine)]),
        ],
        location: KeeAgentLocation(selectedType: KeeAgentLocationType.attachment, attachmentName: ed.attachment),
      );

      // Set on the entry before the agent starts, so the registry reads it on open.
      SshKeyEntryWriter.setSettings(h.entries['ed25519']!, constrainedTo(d.hostPublicLine));
      await h.start();
      h.settings.approvalMode = SshApprovalDefault.askEveryTime;

      final allowed = await _login(h, d, ed);
      expect(allowed.exitCode, 0, reason: '${allowed.describe()}\nsshd:\n${d.log}\n${h.logText}');
      final prompts = h.delegate.requests.where((q) => q.fingerprint == ed.fingerprint).toList();
      expect(prompts, isNotEmpty);
      expect(prompts.last.hostFingerprint, d.hostFingerprint);

      // The constraint now names another key. The login must fail, and the agent must not prompt for it.
      SshKeyEntryWriter.setSettings(h.entries['ed25519']!, constrainedTo(h.fixture('rsa').publicLine));
      h.port.save();
      final promptsBefore = h.delegate.requests.length;
      final refused = await _login(h, d, ed);
      expect(refused.exitCode, isNot(0), reason: 'the constraint must refuse the other host\n${refused.describe()}');
      expect(refused.stderr, contains('Permission denied'), reason: refused.describe());
      expect(h.delegate.requests.length, promptsBefore, reason: 'no prompt for a refused destination');
    }, timeout: _testTimeout);
  }, skip: _groupSkipReason());
}
