// The SSH agent controller over a real in-memory vault and a real key registry: the identities while locked and
// unlocked, the sign path (unknown keys, unlock waits, approvals, remembered approvals, timeouts, lock during an
// approval), the queue of approval dialogs, the listener's start results, and the exit. The listener and the UI are
// fakes. Timers run under fake_async where the test is about a timeout.
import 'dart:async';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/ssh_agent/agent/connection_context.dart';
import 'package:keevault/ssh_agent/app/key_registry.dart';
import 'package:keevault/ssh_agent/app/ssh_agent_settings.dart';
import 'package:keevault/ssh_agent/crypto/dart_ssh_signer.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signature.dart';
import 'package:keevault/ssh_agent/keys/key_type.dart';
import 'package:keevault/ssh_agent/keys/openssh_key.dart';
import 'package:keevault/ssh_agent/policy/approval.dart';
import 'package:keevault/ssh_agent/policy/request_classifier.dart';
import 'package:keevault/ssh_agent/protocol/messages.dart';
import 'package:keevault/ssh_agent/ssh_agent_controller.dart';
import 'package:keevault/ssh_agent/ssh_agent_ui_delegate.dart';
import 'package:keevault/ssh_agent/transport/agent_listener.dart';
import 'package:keevault/ssh_agent/transport/socket_paths.dart';

import '../policy/policy_fixtures.dart';
import 'ssh_agent_app_test_support.dart';

final _data = sshSigData(namespace: 'git');
const _keyTitle = 'ed25519 plain';
const _socketLocation = SshAgentSocketLocation(
  path: '/home/user/.keevault/agent.sock',
  displayPath: '~/.keevault/agent.sock',
  flatpak: false,
);

/// The public key blob of the ed25519 vector, read from its file (no vault needed).
Uint8List get _keyBlob => readOpenSshPublicKey(vectorBytes('openssh/ed25519-256_plain')).blob;

/// A connection from a known program, with no session binding. The start time makes the peer identifiable (a pid alone
/// is not, see SshPeerInfo.isIdentifiable).
SshAgentConnectionContext _ctx({int pid = 4242, String exe = '/usr/bin/git'}) => SshAgentConnectionContext(
  peer: SshPeerInfo(pid: pid, exePath: exe, startTime: 98765, verified: true),
  transportName: 'unix',
);

SshAgentSignRequest _signRequest({Uint8List? data, Uint8List? keyBlob}) =>
    SshAgentSignRequest(keyBlob: keyBlob ?? _keyBlob, data: data ?? _data, flags: 0);

Future<Uint8List?> _signWith(SshAgentController controller, {SshAgentConnectionContext? ctx, Uint8List? data}) {
  final payloadData = data ?? _data;
  return controller.sign(
    ctx ?? _ctx(),
    _signRequest(data: payloadData),
    classifySignPayload(payloadData, keyBlob: _keyBlob),
  );
}

/// A vault with one key that is offered (the ed25519 vector) and one that is not.
KdbxFile _vault() {
  final file = memoryVault();
  addKeyEntry(file, title: _keyTitle, keyFile: 'id_ed25519', keyBytes: vectorBytes('openssh/ed25519-256_plain'));
  addKeyEntry(
    file,
    title: 'not offered',
    keyFile: 'id_ecdsa384',
    keyBytes: vectorBytes('openssh/ecdsa-384_plain'),
    settings: keySettings('id_ecdsa384', addAtOpen: false),
    order: 1,
  );
  return file;
}

/// The settings the agent reads, set by each test.
final class FakeSshAgentSettings implements SshAgentSettingsSource {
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

/// The UI. Each approval prompt stays open until the test answers it, or until it is abandoned (which closes it with
/// deny, as the real dialog does).
final class FakeSshAgentUiDelegate implements SshAgentUiDelegate {
  int unlockRequests = 0;
  final List<SshApprovalRequest> requests = [];
  final List<Completer<SshApprovalDecision>> _answers = [];
  final List<String> conflicts = [];
  final List<SshAgentListenerStartStatus> failures = [];
  final List<(String, SshKeyRegistryReason)> keyProblems = [];
  final List<SshAgentUseNotice> uses = [];

  @override
  void requestUnlock() => unlockRequests++;

  @override
  void focusApp() {}

  @override
  void openEntry(String entryUuid) {}

  @override
  Future<SshApprovalDecision> requestApproval(SshApprovalRequest request) {
    requests.add(request);
    final answer = Completer<SshApprovalDecision>();
    _answers.add(answer);
    unawaited(
      request.abandoned.then((_) {
        if (!answer.isCompleted) answer.complete(SshApprovalDecision.deny);
      }),
    );
    return answer.future;
  }

  /// Answers the prompt number [index] (in the order they were shown).
  void answer(SshApprovalDecision decision, {int index = 0}) {
    if (!_answers[index].isCompleted) _answers[index].complete(decision);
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

/// A listener that reports the start result it was given and records what happened to it.
final class FakeSshAgentListener implements SshAgentListener {
  FakeSshAgentListener(this.result, {required this.path});

  final SshAgentListenerStartResult result;
  int starts = 0;
  int stops = 0;
  bool _running = false;

  @override
  final String path;

  @override
  Future<SshAgentListenerStartResult> start() async {
    starts++;
    if (result.isStarted) _running = true;
    return result;
  }

  @override
  Future<void> stop() async {
    stops++;
    _running = false;
  }

  @override
  bool get running => _running;
}

/// Everything one test needs. [dispose] releases it.
final class _Rig {
  _Rig({
    required this.file,
    required this.port,
    required this.registry,
    required this.settings,
    required this.delegate,
    required this.listeners,
    required this.logs,
  });

  final KdbxFile file;
  final FakeSshAgentVaultPort port;
  final SshKeyRegistry registry;
  final FakeSshAgentSettings settings;
  final FakeSshAgentUiDelegate delegate;

  /// Every listener the controller made, in order.
  final List<FakeSshAgentListener> listeners;
  final List<String> logs;

  /// Set by [_rig] once the controller exists.
  late SshAgentController controller;

  void dispose() {
    controller.dispose();
    registry.dispose();
    port.dispose();
  }
}

/// A rig over the sample vault. The registry and the controller are built now (so a fake-async test builds them inside
/// its zone). [open] false starts the vault locked, with no key list yet.
_Rig _rig({
  bool open = true,
  Duration unlockTimeout = sshAgentUnlockTimeout,
  Duration approvalTimeout = sshAgentApprovalTimeout,
  SshAgentListWhileLocked? listWhileLocked,
  SshApprovalDefault? approvalMode,
  SshAgentListenerStartResult listenerResult = SshAgentListenerStartResult.started,
}) {
  final file = _vault();
  final port = FakeSshAgentVaultPort(file, open: open);
  final registry = SshKeyRegistry(port: port, signer: DartSshSigner());
  final settings = FakeSshAgentSettings();
  if (listWhileLocked != null) settings.listWhileLocked = listWhileLocked;
  if (approvalMode != null) settings.approvalMode = approvalMode;
  final delegate = FakeSshAgentUiDelegate();
  final listeners = <FakeSshAgentListener>[];
  final logs = <String>[];
  final rig = _Rig(
    file: file,
    port: port,
    registry: registry,
    settings: settings,
    delegate: delegate,
    listeners: listeners,
    logs: logs,
  );
  rig.controller = SshAgentController(
    port: port,
    registry: registry,
    delegate: delegate,
    settings: settings,
    listenerFactory:
        ({
          required path,
          required handler,
          int maxConnections = 32,
          void Function(String)? log,
          bool pageantPipe = false,
          bool pageantWindow = false,
        }) {
          expect(handler, same(rig.controller), reason: 'the listener serves the controller');
          final listener = FakeSshAgentListener(listenerResult, path: path);
          listeners.add(listener);
          return listener;
        },
    locateSocket: () => _socketLocation,
    unlockTimeout: unlockTimeout,
    approvalTimeout: approvalTimeout,
    log: logs.add,
  );
  return rig;
}

void main() {
  late PlatformCapabilities originalCapabilities;
  final rigs = <_Rig>[];

  setUp(() {
    originalCapabilities = PlatformCapabilities.current;
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isLinux: true);
  });

  tearDown(() {
    for (final rig in rigs) {
      rig.dispose();
    }
    rigs.clear();
    PlatformCapabilities.current = originalCapabilities;
  });

  _Rig track(_Rig rig) {
    rigs.add(rig);
    return rig;
  }

  group('identities', () {
    test('an unlocked vault lists the offered keys', () async {
      final rig = track(_rig());
      final identities = await rig.controller.identities(_ctx());
      expect(identities.map((i) => i.keyBlob), [_keyBlob]);
      expect(rig.delegate.unlockRequests, 0);
    });

    test('a locked vault with a cached list lists the cached keys', () async {
      final rig = track(_rig());
      rig.port.close();
      final identities = await rig.controller.identities(_ctx());
      expect(identities.map((i) => i.keyBlob), [_keyBlob]);
      expect(rig.delegate.unlockRequests, 0);
    });

    test('a locked vault that was never unlocked lists nothing, and asks for nothing', () async {
      final rig = track(_rig(open: false));
      expect(await rig.controller.identities(_ctx()), isEmpty);
      expect(rig.delegate.unlockRequests, 0);
    });

    test('prompt-unlock mode asks for an unlock and answers with the keys once unlocked', () async {
      final rig = track(_rig(open: false, listWhileLocked: SshAgentListWhileLocked.promptUnlock));
      final pending = rig.controller.identities(_ctx());
      await pumpEventQueue();
      expect(rig.delegate.unlockRequests, 1);
      rig.port.open();
      final identities = await pending;
      expect(identities.map((i) => i.keyBlob), [_keyBlob]);
    });

    test('prompt-unlock mode answers nothing when the vault does not unlock in time', () {
      fakeAsync((async) {
        final rig = _rig(open: false, listWhileLocked: SshAgentListWhileLocked.promptUnlock);
        rigs.add(rig);
        List<SshAgentIdentity>? answer;
        unawaited(rig.controller.identities(_ctx()).then((list) => answer = list));
        async.flushMicrotasks();
        expect(rig.delegate.unlockRequests, 1);
        async.elapse(sshAgentUnlockTimeout);
        expect(answer, isEmpty);
      });
    });
  });

  group('sign', () {
    test('an unknown key is refused at once, with no prompt and no unlock', () async {
      final rig = track(_rig(open: false));
      final result = await _signWith(rig.controller);
      expect(result, isNull);
      expect(rig.delegate.unlockRequests, 0);
      expect(rig.delegate.requests, isEmpty);

      rig.port.open();
      final unknown = await rig.controller.sign(
        _ctx(),
        _signRequest(keyBlob: Uint8List.fromList([1, 2, 3])),
        classifySignPayload(_data, keyBlob: Uint8List.fromList([1, 2, 3])),
      );
      expect(unknown, isNull);
      expect(rig.delegate.requests, isEmpty);
    });

    test('a remembered approval signs without asking, and the signature verifies', () async {
      final rig = track(_rig());
      rig.registry.approvals.remember(
        ApprovalCacheKey(
          entryUuid: rig.registry.offeredKeys.single.entryUuid,
          keyFingerprint: rig.registry.offeredKeys.single.fingerprint!,
          peerIdentity: _ctx().peer.programIdentity,
          scope: const ApprovalScopeUnknown(),
          payloadKind: 'sshsig:git',
        ),
      );
      final signature = await _signWith(rig.controller);
      expect(signature, isNotNull);
      expect(rig.delegate.requests, isEmpty);
      expect(await verifySshSignature(_keyBlob, _data, signature!), isTrue);
    });

    test('allow and remember: the first request asks, the second is allowed from the cache', () async {
      final rig = track(_rig());
      final first = _signWith(rig.controller);
      await pumpEventQueue();
      expect(rig.delegate.requests, hasLength(1));
      rig.delegate.answer(SshApprovalDecision.allowAndRemember);
      final signature = await first;
      expect(await verifySshSignature(_keyBlob, _data, signature!), isTrue);

      final second = await _signWith(rig.controller);
      expect(second, isNotNull);
      expect(rig.delegate.requests, hasLength(1), reason: 'the second request is allowed without asking');
      expect(rig.delegate.uses.map((u) => u.authorisation), [
        SshAgentUseAuthorisation.prompted,
        SshAgentUseAuthorisation.remembered,
      ]);
    });

    test('a remembered approval covers a new process of the same program', () async {
      final rig = track(_rig());
      final first = _signWith(rig.controller);
      await pumpEventQueue();
      rig.delegate.answer(SshApprovalDecision.allowAndRemember);
      await first;

      expect(await _signWith(rig.controller, ctx: _ctx(pid: 5555)), isNotNull);
      expect(rig.delegate.requests, hasLength(1), reason: 'a new git process from the same place is the same program');
    });

    test('a remembered approval does not cover another program', () async {
      final rig = track(_rig());
      final first = _signWith(rig.controller);
      await pumpEventQueue();
      rig.delegate.answer(SshApprovalDecision.allowAndRemember);
      await first;

      final other = _signWith(rig.controller, ctx: _ctx(pid: 9999, exe: '/usr/bin/ssh-keygen'));
      await pumpEventQueue();
      expect(rig.delegate.requests, hasLength(2));
      rig.delegate.answer(SshApprovalDecision.deny, index: 1);
      expect(await other, isNull);
    });

    test('deny refuses the request and remembers nothing', () async {
      final rig = track(_rig());
      final pending = _signWith(rig.controller);
      await pumpEventQueue();
      rig.delegate.answer(SshApprovalDecision.deny);
      expect(await pending, isNull);
      expect(rig.registry.approvals.length, 0);
      expect(rig.delegate.uses, isEmpty);
    });

    test('allow once signs without remembering', () async {
      final rig = track(_rig());
      final pending = _signWith(rig.controller);
      await pumpEventQueue();
      rig.delegate.answer(SshApprovalDecision.allowOnce);
      expect(await verifySshSignature(_keyBlob, _data, (await pending)!), isTrue);
      expect(rig.registry.approvals.length, 0);
    });

    test('a peer that cannot be identified is asked, cannot be remembered, and is asked again', () async {
      final rig = track(_rig());
      // No start time (as for a Flatpak peer whose pid is not visible): the identity is unknown.
      final unknown = SshAgentConnectionContext(
        peer: const SshPeerInfo(pid: 4242, exePath: '/usr/bin/git', verified: true),
        transportName: 'unix',
      );
      final first = _signWith(rig.controller, ctx: unknown);
      await pumpEventQueue();
      final request = rig.delegate.requests.single;
      expect(request.peer.identity, 'unknown');
      expect(request.canRemember, isFalse);
      rig.delegate.answer(SshApprovalDecision.allowAndRemember);
      expect(await verifySshSignature(_keyBlob, _data, (await first)!), isTrue);
      expect(rig.registry.approvals.length, 0, reason: 'nothing is remembered for an unknown peer');

      final second = _signWith(rig.controller, ctx: unknown);
      await pumpEventQueue();
      expect(rig.delegate.requests.length, 2, reason: 'the second request prompts again');
      rig.delegate.answer(SshApprovalDecision.deny, index: 1);
      expect(await second, isNull);
    });

    test('the approval prompt carries the request fields and the reasons', () async {
      final rig = track(_rig(approvalMode: SshApprovalDefault.askEveryTime));
      final pending = _signWith(rig.controller);
      await pumpEventQueue();
      final request = rig.delegate.requests.single;
      final key = rig.registry.offeredKeys.single;
      expect(request.entryUuid, key.entryUuid);
      expect(request.title, _keyTitle);
      expect(request.fingerprint, key.fingerprint);
      expect(request.keyType, SshKeyType.ed25519);
      expect(request.payloadKind, SshApprovalPayloadKind.sshSig);
      expect(request.namespace, 'git');
      expect(request.user, isNull);
      expect(request.forwarded, isFalse);
      expect(request.hostFingerprint, isNull);
      expect(request.peer.pid, 4242);
      expect(request.peer.exePath, '/usr/bin/git');
      expect(request.peer.verified, isTrue);
      expect(request.reasons, [ApprovalAskReason.askEveryTime]);
      expect(request.canRemember, isFalse, reason: 'ask-every-time keys are never remembered');
      rig.delegate.answer(SshApprovalDecision.deny);
      await pending;
    });

    test('a login request names the user and the reason for the first prompt', () async {
      final rig = track(_rig());
      final data = userAuthData(sessionId: sessionIdFor(1), user: 'alice', keyBlob: _keyBlob, algorithm: 'ssh-ed25519');
      final pending = _signWith(rig.controller, data: data);
      await pumpEventQueue();
      final request = rig.delegate.requests.single;
      expect(request.payloadKind, SshApprovalPayloadKind.userAuth);
      expect(request.user, 'alice');
      expect(request.namespace, isNull);
      expect(request.reasons, [ApprovalAskReason.notYetApproved]);
      expect(request.canRemember, isTrue);
      rig.delegate.answer(SshApprovalDecision.deny);
      await pending;
    });

    test('a locked vault asks for an unlock, and signs once the vault unlocks in time', () async {
      final rig = track(_rig());
      rig.port.close();
      final pending = _signWith(rig.controller);
      await pumpEventQueue();
      expect(rig.delegate.unlockRequests, 1);
      rig.port.open();
      // Remembered from the first unlock, so there is no prompt.
      rig.registry.approvals.remember(
        ApprovalCacheKey(
          entryUuid: rig.registry.offeredKeys.single.entryUuid,
          keyFingerprint: rig.registry.offeredKeys.single.fingerprint!,
          peerIdentity: _ctx().peer.programIdentity,
          scope: const ApprovalScopeUnknown(),
          payloadKind: 'sshsig:git',
        ),
      );
      final signature = await pending;
      expect(await verifySshSignature(_keyBlob, _data, signature!), isTrue);
    });

    test('no unlock within 60 s fails the request', () {
      fakeAsync((async) {
        final rig = _rig();
        rigs.add(rig);
        rig.port.close();
        Uint8List? answer;
        var answered = false;
        unawaited(
          _signWith(rig.controller).then((result) {
            answer = result;
            answered = true;
          }),
        );
        async.flushMicrotasks();
        expect(rig.delegate.unlockRequests, 1);
        async.elapse(const Duration(seconds: 59));
        expect(answered, isFalse);
        async.elapse(const Duration(seconds: 1));
        expect(answered, isTrue);
        expect(answer, isNull);
        expect(rig.delegate.requests, isEmpty);
      });
    });

    test('a lock while the approval is pending fails the request and abandons the prompt', () async {
      final rig = track(_rig(approvalMode: SshApprovalDefault.askEveryTime));
      final pending = _signWith(rig.controller);
      await pumpEventQueue();
      final request = rig.delegate.requests.single;
      var abandoned = false;
      unawaited(request.abandoned.then((_) => abandoned = true));

      rig.port.close();
      expect(await pending, isNull);
      await pumpEventQueue();
      expect(abandoned, isTrue);
    });

    test('two concurrent asks: the second dialog opens only after the first finishes', () async {
      final rig = track(_rig(approvalMode: SshApprovalDefault.askEveryTime));
      final first = _signWith(rig.controller);
      final second = _signWith(rig.controller, ctx: _ctx(pid: 5555));
      await pumpEventQueue();
      expect(rig.delegate.requests, hasLength(1), reason: 'one dialog at a time');

      rig.delegate.answer(SshApprovalDecision.allowOnce, index: 0);
      expect(await first, isNotNull);
      await pumpEventQueue();
      expect(rig.delegate.requests, hasLength(2));
      expect(rig.delegate.requests[1].peer.pid, 5555);

      rig.delegate.answer(SshApprovalDecision.deny, index: 1);
      expect(await second, isNull);
    });

    test('an approval that is not answered in time fails the request and abandons the prompt', () {
      fakeAsync((async) {
        final rig = _rig(approvalMode: SshApprovalDefault.askEveryTime);
        rigs.add(rig);
        Uint8List? answer;
        var answered = false;
        unawaited(
          _signWith(rig.controller).then((result) {
            answer = result;
            answered = true;
          }),
        );
        async.flushMicrotasks();
        expect(rig.delegate.requests, hasLength(1));
        var abandoned = false;
        unawaited(rig.delegate.requests.single.abandoned.then((_) => abandoned = true));

        async.elapse(sshAgentApprovalTimeout - const Duration(seconds: 1));
        expect(answered, isFalse);
        async.elapse(const Duration(seconds: 1));
        async.flushMicrotasks();
        expect(answered, isTrue);
        expect(answer, isNull);
        expect(abandoned, isTrue);
      });
    });

    test('a key problem is reported once per entry and vault session', () async {
      final file = memoryVault();
      addKeyEntry(
        file,
        title: 'encrypted',
        keyFile: 'id_ed25519_enc',
        keyBytes: vectorBytes('openssh/ed25519-256_aes256-gcm'),
        passphrase: 'wrong horse',
      );
      final port = FakeSshAgentVaultPort(file);
      final registry = SshKeyRegistry(port: port, signer: DartSshSigner());
      final delegate = FakeSshAgentUiDelegate();
      final settings = FakeSshAgentSettings()..approvalMode = SshApprovalDefault.neverAsk;
      final controller = SshAgentController(
        port: port,
        registry: registry,
        delegate: delegate,
        settings: settings,
        listenerFactory: ({
          required path,
          required handler,
          int maxConnections = 32,
          void Function(String)? log,
          bool pageantPipe = false,
          bool pageantWindow = false,
        }) => FakeSshAgentListener(SshAgentListenerStartResult.started, path: path),
        locateSocket: () => _socketLocation,
        log: (_) {},
      );
      final blob = readOpenSshPublicKey(vectorBytes('openssh/ed25519-256_aes256-gcm')).blob;
      final data = sshSigData();
      final request = SshAgentSignRequest(keyBlob: blob, data: data, flags: 0);
      final payload = classifySignPayload(data, keyBlob: blob);
      expect(registry.offeredKeys, hasLength(1));

      expect(await controller.sign(_ctx(), request, payload), isNull);
      expect(await controller.sign(_ctx(), request, payload), isNull);
      expect(delegate.keyProblems.map((p) => p.$2), [SshKeyRegistryReason.wrongPassphrase]);

      controller.dispose();
      registry.dispose();
      port.dispose();
    });
  });

  group('listener', () {
    test('a started listener on the default path reports running with the display path', () async {
      final rig = track(_rig());
      await rig.controller.start();
      expect(rig.listeners.single.path, _socketLocation.path);
      final status = rig.controller.status.value;
      expect(status, isA<SshAgentStatusRunning>());
      expect((status as SshAgentStatusRunning).displayPath, _socketLocation.displayPath);
      expect(rig.delegate.conflicts, isEmpty);
    });

    test('a settings override replaces the default path', () async {
      final rig = track(_rig());
      rig.settings.socketPath = '/run/user/1000/custom.sock';
      await rig.controller.start();
      expect(rig.listeners.single.path, '/run/user/1000/custom.sock');
    });

    test('a conflict reports the path to the delegate and leaves the path alone', () async {
      final rig = track(_rig(listenerResult: const SshAgentListenerStartResult(SshAgentListenerStartStatus.conflict)));
      await rig.controller.start();
      expect(rig.controller.status.value, isA<SshAgentStatusConflict>());
      expect(rig.delegate.conflicts, [_socketLocation.path]);
      expect(rig.delegate.failures, isEmpty);
      expect(rig.listeners.single.stops, 0, reason: 'a conflicting path is not ours to stop');
    });

    for (final status in [
      SshAgentListenerStartStatus.pathTooLong,
      SshAgentListenerStartStatus.notASocket,
      SshAgentListenerStartStatus.failed,
    ]) {
      test('${status.name} reports a failure with the status', () async {
        final rig = track(_rig(listenerResult: SshAgentListenerStartResult(status)));
        await rig.controller.start();
        final current = rig.controller.status.value;
        expect(current, isA<SshAgentStatusFailed>());
        expect((current as SshAgentStatusFailed).reason, status);
        expect(rig.delegate.failures, [status]);
      });
    }

    test('a listener that throws on start is reported as a failure, not left as off', () async {
      final port = FakeSshAgentVaultPort(_vault());
      final registry = SshKeyRegistry(port: port, signer: DartSshSigner());
      final delegate = FakeSshAgentUiDelegate();
      final settings = FakeSshAgentSettings()..pageantPipe = true;
      bool? pageantPipeSeen;
      final controller = SshAgentController(
        port: port,
        registry: registry,
        delegate: delegate,
        settings: settings,
        listenerFactory:
            ({
              required path,
              required handler,
              int maxConnections = 32,
              void Function(String)? log,
              bool pageantPipe = false,
              bool pageantWindow = false,
            }) {
              pageantPipeSeen = pageantPipe;
              throw StateError('cannot listen');
            },
        locateSocket: () => _socketLocation,
        log: (_) {},
      );
      addTearDown(() {
        controller.dispose();
        registry.dispose();
      });
      await controller.start();
      expect(pageantPipeSeen, isTrue, reason: 'the Pageant settings come from the settings source');
      final current = controller.status.value;
      expect(current, isA<SshAgentStatusFailed>());
      expect((current as SshAgentStatusFailed).reason, SshAgentListenerStartStatus.failed);
      expect(delegate.failures, [SshAgentListenerStartStatus.failed]);
    });

    test('a platform without a socket is unsupported, and nothing is reported', () async {
      final rig = track(
        _rig(listenerResult: const SshAgentListenerStartResult(SshAgentListenerStartStatus.unsupported)),
      );
      await rig.controller.start();
      expect(rig.controller.status.value, isA<SshAgentStatusUnsupported>());
      expect(rig.delegate.failures, isEmpty);
    });

    test('a disabled agent starts no listener', () async {
      final rig = track(_rig());
      rig.settings.enabled = false;
      await rig.controller.start();
      expect(rig.listeners, isEmpty);
      expect(rig.controller.status.value, isA<SshAgentStatusOff>());
    });

    test('a platform without the agent is unsupported and starts no listener', () async {
      PlatformCapabilities.current = PlatformCapabilities.forPlatform(isWeb: true);
      final rig = track(_rig());
      await rig.controller.start();
      expect(rig.listeners, isEmpty);
      expect(rig.controller.status.value, isA<SshAgentStatusUnsupported>());
    });

    test('restart stops the listener and starts a new one', () async {
      final rig = track(_rig());
      await rig.controller.start();
      await rig.controller.restart();
      expect(rig.listeners, hasLength(2));
      expect(rig.listeners.first.stops, 1);
      expect(rig.listeners.last.running, isTrue);
    });

    test('notifyExiting stops the listener, may be called twice, and prevents a later start', () async {
      final rig = track(_rig());
      await rig.controller.start();
      final listener = rig.listeners.single;
      expect(listener.running, isTrue);

      await rig.controller.notifyExiting();
      expect(listener.stops, 1);
      expect(listener.running, isFalse);
      expect(rig.controller.status.value, isA<SshAgentStatusOff>());

      await rig.controller.notifyExiting();
      await rig.controller.start();
      expect(rig.listeners, hasLength(1), reason: 'no listener after exit');
    });

    test('a pending sign is refused when the agent stops', () {
      fakeAsync((async) {
        final rig = _rig(approvalMode: SshApprovalDefault.askEveryTime);
        rigs.add(rig);
        unawaited(rig.controller.start());
        async.flushMicrotasks();
        Uint8List? answer;
        var answered = false;
        unawaited(
          _signWith(rig.controller).then((result) {
            answer = result;
            answered = true;
          }),
        );
        async.flushMicrotasks();
        expect(rig.delegate.requests, hasLength(1));
        unawaited(rig.controller.stop());
        async.flushMicrotasks();
        expect(answered, isTrue);
        expect(answer, isNull);
      });
    });
  });
}
