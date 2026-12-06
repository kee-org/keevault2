import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/agent/connection_context.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_settings.dart';
import 'package:keevault/ssh_agent/keeagent/keevault_ssh_policy.dart';
import 'package:keevault/ssh_agent/policy/approval.dart';
import 'package:keevault/ssh_agent/policy/request_classifier.dart';
import 'package:keevault/ssh_agent/policy/session_bind.dart';

import 'policy_fixtures.dart';

const _peer = 'pid:100:start:5';

void main() {
  final keys = PolicyKeys();
  late TestKey client; // the key held in the entry (Ed25519)
  late TestKey hostB; // a bound host (ECDSA P-256)
  late TestKey hostA; // another bound host (Ed25519)

  setUpAll(() async {
    client = await keys.load(ed25519Vector);
    hostA = client;
    hostB = await keys.load(ecdsaVector);
  });

  tearDownAll(keys.wipe);

  // Bindings for the three connection states. Local and forwarded use session id 1 for their only hop.
  Future<ConnectionBindings> stateOf(String state) async => switch (state) {
    'unbound' => ConnectionBindings(),
    'local' => await bindingsFor(keys, [(hostB, false)]),
    'forwarded' => await bindingsFor(keys, [(hostB, true)]),
    _ => throw ArgumentError(state),
  };

  UserAuthPayload userAuth({int sessionSeed = 1}) => UserAuthPayload(
    sessionId: sessionIdFor(sessionSeed),
    user: 'alice',
    method: 'publickey',
    algorithm: 'ssh-ed25519',
    keyBlob: client.blob,
  );

  const sshSig = SshSigPayload(namespace: 'git', hashAlgorithm: 'sha512');
  const other = OtherPayload();

  SshKeyApprovalInput keyInput({
    SshApprovalMode approval = SshApprovalMode.inherit,
    SshKeyUse use = SshKeyUse.both,
    bool allowForwarded = false,
    bool allowOther = false,
    bool keeAgentConfirm = false,
    List<KeeAgentDestinationConstraint> constraints = const [],
  }) => SshKeyApprovalInput(
    entryUuid: 'entry-1',
    keyFingerprint: client.fingerprint,
    policy: KeeVaultSshPolicy(approval: approval, use: use, allowForwarded: allowForwarded, allowOther: allowOther),
    keeAgentConfirm: keeAgentConfirm,
    destinationConstraints: constraints,
  );

  /// Remembers an approval for the scope [bindings] currently has, as the UI does after the user says yes.
  void rememberFor(ApprovalCache cache, ConnectionBindings bindings, {String peer = _peer, String kind = 'userauth'}) {
    // Forwarded scopes are refused by the cache; the matrix rows then check that they still ask.
    cache.remember(
      ApprovalCacheKey(
        entryUuid: 'entry-1',
        keyFingerprint: client.fingerprint,
        peerIdentity: peer,
        scope: approvalScopeFor(bindings),
        payloadKind: kind,
      ),
    );
  }

  SshSignPayload payloadOf(String kind) => switch (kind) {
    'userauth' => userAuth(),
    'sshsig' => sshSig,
    _ => other,
  };

  String kindOf(ApprovalDecision decision) => switch (decision) {
    ApprovalAllow() => 'allow',
    ApprovalAsk() => 'ask',
    ApprovalDeny() => 'deny',
  };

  group('decision matrix', () {
    // Each row: name, connection state, payload, vault default, entry mode, use, allowForwarded, allowOther, cached
    // (remembered for this scope before the request), alwaysConfirm, expected outcome.
    final rows =
        <
          ({
            String name,
            String state,
            String payload,
            SshApprovalDefault vault,
            SshApprovalMode entry,
            SshKeyUse use,
            bool allowForwarded,
            bool allowOther,
            bool cached,
            bool alwaysConfirm,
            String expected,
          })
        >[
          (
            name: 'local userauth, remember, not cached',
            state: 'local',
            payload: 'userauth',
            vault: SshApprovalDefault.rememberUntilLock,
            entry: SshApprovalMode.inherit,
            use: SshKeyUse.both,
            allowForwarded: false,
            allowOther: false,
            cached: false,
            alwaysConfirm: false,
            expected: 'ask',
          ),
          (
            name: 'local userauth, remember, cached',
            state: 'local',
            payload: 'userauth',
            vault: SshApprovalDefault.rememberUntilLock,
            entry: SshApprovalMode.inherit,
            use: SshKeyUse.both,
            allowForwarded: false,
            allowOther: false,
            cached: true,
            alwaysConfirm: false,
            expected: 'allow',
          ),
          (
            name: 'local SSHSIG, remember, cached by a userauth approval',
            state: 'local',
            payload: 'sshsig',
            vault: SshApprovalDefault.rememberUntilLock,
            entry: SshApprovalMode.inherit,
            use: SshKeyUse.both,
            allowForwarded: false,
            allowOther: false,
            cached: true,
            alwaysConfirm: false,
            expected: 'allow',
          ),
          (
            name: 'local userauth, ask every time, cached',
            state: 'local',
            payload: 'userauth',
            vault: SshApprovalDefault.askEveryTime,
            entry: SshApprovalMode.inherit,
            use: SshKeyUse.both,
            allowForwarded: false,
            allowOther: false,
            cached: true,
            alwaysConfirm: false,
            expected: 'ask',
          ),
          (
            name: 'local userauth, never ask',
            state: 'local',
            payload: 'userauth',
            vault: SshApprovalDefault.neverAsk,
            entry: SshApprovalMode.inherit,
            use: SshKeyUse.both,
            allowForwarded: false,
            allowOther: false,
            cached: false,
            alwaysConfirm: false,
            expected: 'allow',
          ),
          (
            name: 'local SSHSIG, never ask',
            state: 'local',
            payload: 'sshsig',
            vault: SshApprovalDefault.neverAsk,
            entry: SshApprovalMode.inherit,
            use: SshKeyUse.both,
            allowForwarded: false,
            allowOther: false,
            cached: false,
            alwaysConfirm: false,
            expected: 'allow',
          ),
          (
            name: 'unbound userauth, remember, not cached',
            state: 'unbound',
            payload: 'userauth',
            vault: SshApprovalDefault.rememberUntilLock,
            entry: SshApprovalMode.inherit,
            use: SshKeyUse.both,
            allowForwarded: false,
            allowOther: false,
            cached: false,
            alwaysConfirm: false,
            expected: 'ask',
          ),
          (
            name: 'unbound userauth, remember, cached',
            state: 'unbound',
            payload: 'userauth',
            vault: SshApprovalDefault.rememberUntilLock,
            entry: SshApprovalMode.inherit,
            use: SshKeyUse.both,
            allowForwarded: false,
            allowOther: false,
            cached: true,
            alwaysConfirm: false,
            expected: 'allow',
          ),
          (
            name: 'unbound userauth, never ask',
            state: 'unbound',
            payload: 'userauth',
            vault: SshApprovalDefault.neverAsk,
            entry: SshApprovalMode.inherit,
            use: SshKeyUse.both,
            allowForwarded: false,
            allowOther: false,
            cached: false,
            alwaysConfirm: false,
            expected: 'allow',
          ),
          (
            name: 'forwarded userauth, allowed, remember, cached',
            state: 'forwarded',
            payload: 'userauth',
            vault: SshApprovalDefault.rememberUntilLock,
            entry: SshApprovalMode.inherit,
            use: SshKeyUse.both,
            allowForwarded: true,
            allowOther: false,
            cached: true,
            alwaysConfirm: false,
            expected: 'ask',
          ),
          (
            name: 'forwarded userauth, allowed, never ask',
            state: 'forwarded',
            payload: 'userauth',
            vault: SshApprovalDefault.neverAsk,
            entry: SshApprovalMode.inherit,
            use: SshKeyUse.both,
            allowForwarded: true,
            allowOther: false,
            cached: false,
            alwaysConfirm: false,
            expected: 'ask',
          ),
          (
            name: 'forwarded SSHSIG, allowed, remember, cached',
            state: 'forwarded',
            payload: 'sshsig',
            vault: SshApprovalDefault.rememberUntilLock,
            entry: SshApprovalMode.inherit,
            use: SshKeyUse.both,
            allowForwarded: true,
            allowOther: false,
            cached: true,
            alwaysConfirm: false,
            expected: 'ask',
          ),
          (
            name: 'forwarded userauth, not allowed',
            state: 'forwarded',
            payload: 'userauth',
            vault: SshApprovalDefault.neverAsk,
            entry: SshApprovalMode.inherit,
            use: SshKeyUse.both,
            allowForwarded: false,
            allowOther: false,
            cached: false,
            alwaysConfirm: false,
            expected: 'deny',
          ),
          (
            name: 'other, allowed, never ask',
            state: 'local',
            payload: 'other',
            vault: SshApprovalDefault.neverAsk,
            entry: SshApprovalMode.inherit,
            use: SshKeyUse.both,
            allowForwarded: false,
            allowOther: true,
            cached: false,
            alwaysConfirm: false,
            expected: 'ask',
          ),
          (
            name: 'other, allowed, cached userauth approval',
            state: 'local',
            payload: 'other',
            vault: SshApprovalDefault.rememberUntilLock,
            entry: SshApprovalMode.inherit,
            use: SshKeyUse.both,
            allowForwarded: false,
            allowOther: true,
            cached: true,
            alwaysConfirm: false,
            expected: 'ask',
          ),
          (
            name: 'other, not allowed',
            state: 'local',
            payload: 'other',
            vault: SshApprovalDefault.neverAsk,
            entry: SshApprovalMode.inherit,
            use: SshKeyUse.both,
            allowForwarded: false,
            allowOther: false,
            cached: false,
            alwaysConfirm: false,
            expected: 'deny',
          ),
          (
            name: 'other, allowed, but key restricted to auth',
            state: 'local',
            payload: 'other',
            vault: SshApprovalDefault.neverAsk,
            entry: SshApprovalMode.inherit,
            use: SshKeyUse.auth,
            allowForwarded: false,
            allowOther: true,
            cached: false,
            alwaysConfirm: false,
            expected: 'deny',
          ),
          (
            name: 'SSHSIG on an auth-only key',
            state: 'local',
            payload: 'sshsig',
            vault: SshApprovalDefault.neverAsk,
            entry: SshApprovalMode.inherit,
            use: SshKeyUse.auth,
            allowForwarded: false,
            allowOther: false,
            cached: false,
            alwaysConfirm: false,
            expected: 'deny',
          ),
          (
            name: 'userauth on a sign-only key',
            state: 'local',
            payload: 'userauth',
            vault: SshApprovalDefault.neverAsk,
            entry: SshApprovalMode.inherit,
            use: SshKeyUse.sign,
            allowForwarded: false,
            allowOther: false,
            cached: false,
            alwaysConfirm: false,
            expected: 'deny',
          ),
          (
            name: 'SSHSIG on a sign-only key, never ask',
            state: 'local',
            payload: 'sshsig',
            vault: SshApprovalDefault.neverAsk,
            entry: SshApprovalMode.inherit,
            use: SshKeyUse.sign,
            allowForwarded: false,
            allowOther: false,
            cached: false,
            alwaysConfirm: false,
            expected: 'allow',
          ),
          (
            name: 'entry ask overrides a vault never-ask',
            state: 'local',
            payload: 'userauth',
            vault: SshApprovalDefault.neverAsk,
            entry: SshApprovalMode.ask,
            use: SshKeyUse.both,
            allowForwarded: false,
            allowOther: false,
            cached: false,
            alwaysConfirm: false,
            expected: 'ask',
          ),
          (
            name: 'entry remember overrides a vault ask-every-time',
            state: 'local',
            payload: 'userauth',
            vault: SshApprovalDefault.askEveryTime,
            entry: SshApprovalMode.remember,
            use: SshKeyUse.both,
            allowForwarded: false,
            allowOther: false,
            cached: true,
            alwaysConfirm: false,
            expected: 'allow',
          ),
          (
            name: 'always confirm beats a cached approval',
            state: 'local',
            payload: 'userauth',
            vault: SshApprovalDefault.rememberUntilLock,
            entry: SshApprovalMode.inherit,
            use: SshKeyUse.both,
            allowForwarded: false,
            allowOther: false,
            cached: true,
            alwaysConfirm: true,
            expected: 'ask',
          ),
          (
            name: 'always confirm beats never ask',
            state: 'unbound',
            payload: 'sshsig',
            vault: SshApprovalDefault.neverAsk,
            entry: SshApprovalMode.inherit,
            use: SshKeyUse.both,
            allowForwarded: false,
            allowOther: false,
            cached: false,
            alwaysConfirm: true,
            expected: 'ask',
          ),
        ];

    for (final row in rows) {
      test(row.name, () async {
        final bindings = await stateOf(row.state);
        final cache = ApprovalCache();
        if (row.cached) rememberFor(cache, bindings, kind: approvalKindFor(payloadOf(row.payload)));
        final policy = SshApprovalPolicy(
          settings: SshApprovalSettings(defaultMode: row.vault, alwaysConfirm: row.alwaysConfirm),
        );
        final decision = policy.decide(
          key: keyInput(
            approval: row.entry,
            use: row.use,
            allowForwarded: row.allowForwarded,
            allowOther: row.allowOther,
          ),
          payload: payloadOf(row.payload),
          bindings: bindings,
          peerIdentity: _peer,
          cache: cache,
        );
        expect(kindOf(decision), row.expected, reason: decision is ApprovalDeny ? decision.reason : null);
      });
    }
  });

  group('rules', () {
    test('remembering a local approval never approves a forwarded request', () async {
      final local = await stateOf('local');
      final forwarded = await stateOf('forwarded');
      final cache = ApprovalCache();
      rememberFor(cache, local);
      final decision = SshApprovalPolicy().decide(
        key: keyInput(allowForwarded: true),
        payload: sshSig,
        bindings: forwarded,
        peerIdentity: _peer,
        cache: cache,
      );
      expect(decision, isA<ApprovalAsk>());
    });

    test('a remembered login does not approve a signature, nor one namespace another', () async {
      final local = await stateOf('local');
      final cache = ApprovalCache();
      rememberFor(cache, local);
      ApprovalDecision decideSig(String namespace) => SshApprovalPolicy().decide(
        key: keyInput(),
        payload: SshSigPayload(namespace: namespace, hashAlgorithm: 'sha512'),
        bindings: local,
        peerIdentity: _peer,
        cache: cache,
      );
      expect(decideSig('git'), isA<ApprovalAsk>());
      rememberFor(cache, local, kind: 'sshsig:git');
      expect(decideSig('git'), isA<ApprovalAllow>());
      expect(decideSig('file'), isA<ApprovalAsk>());
    });

    test('a forwarded approval is never stored', () async {
      final forwarded = await stateOf('forwarded');
      final cache = ApprovalCache();
      final key = ApprovalCacheKey(
        entryUuid: 'entry-1',
        keyFingerprint: client.fingerprint,
        peerIdentity: _peer,
        scope: approvalScopeFor(forwarded),
        payloadKind: 'userauth',
      );
      expect(cache.remember(key), isFalse);
      expect(cache.contains(key), isFalse);
      expect(cache.length, 0);
    });

    test('an ask in remember mode offers a cache key, and ask-every-time and forwarded asks do not', () async {
      final local = await stateOf('local');
      final forwarded = await stateOf('forwarded');
      final policy = SshApprovalPolicy();
      final remember = policy.decide(
        key: keyInput(),
        payload: userAuth(),
        bindings: local,
        peerIdentity: _peer,
        cache: ApprovalCache(),
      );
      expect(remember, isA<ApprovalAsk>());
      expect((remember as ApprovalAsk).rememberKey, isNotNull);
      expect(remember.reasons, [ApprovalAskReason.notYetApproved]);

      final everyTime = SshApprovalPolicy(
        settings: const SshApprovalSettings(defaultMode: SshApprovalDefault.askEveryTime),
      ).decide(key: keyInput(), payload: userAuth(), bindings: local, peerIdentity: _peer, cache: ApprovalCache());
      expect((everyTime as ApprovalAsk).rememberKey, isNull);

      final fwd = policy.decide(
        key: keyInput(allowForwarded: true),
        payload: userAuth(),
        bindings: forwarded,
        peerIdentity: _peer,
        cache: ApprovalCache(),
      );
      expect((fwd as ApprovalAsk).rememberKey, isNull);
      expect(fwd.reasons, contains(ApprovalAskReason.forwardedUse));

      final otherAsk = policy.decide(
        key: keyInput(allowOther: true),
        payload: other,
        bindings: local,
        peerIdentity: _peer,
        cache: ApprovalCache(),
      );
      expect((otherAsk as ApprovalAsk).rememberKey, isNull);
      expect(otherAsk.reasons, [ApprovalAskReason.unrecognisedRequest]);
    });

    test('a different peer identity does not use the approval', () async {
      final local = await stateOf('local');
      final cache = ApprovalCache();
      rememberFor(cache, local);
      final decision = SshApprovalPolicy().decide(
        key: keyInput(),
        payload: userAuth(),
        bindings: local,
        peerIdentity: 'pid:101:start:9',
        cache: cache,
      );
      expect(decision, isA<ApprovalAsk>());
    });

    test('a different scope (other host fingerprint) does not use the approval', () async {
      final local = await stateOf('local');
      final otherHost = await bindingsFor(keys, [(hostA, false)]);
      final cache = ApprovalCache();
      rememberFor(cache, local);
      expect(
        SshApprovalPolicy().decide(
          key: keyInput(),
          payload: userAuth(),
          bindings: otherHost,
          peerIdentity: _peer,
          cache: cache,
        ),
        isA<ApprovalAsk>(),
      );
    });

    test('ApprovalCache.clear forgets every approval', () async {
      final local = await stateOf('local');
      final cache = ApprovalCache();
      rememberFor(cache, local);
      expect(cache.length, 1);
      cache.clear();
      expect(cache.length, 0);
      expect(
        SshApprovalPolicy().decide(
          key: keyInput(),
          payload: userAuth(),
          bindings: local,
          peerIdentity: _peer,
          cache: cache,
        ),
        isA<ApprovalAsk>(),
      );
    });

    test('a userauth request that is refused for use still ends binding on the connection', () async {
      final bindings = await stateOf('local');
      final denied = SshApprovalPolicy().decide(
        key: keyInput(use: SshKeyUse.sign),
        payload: userAuth(),
        bindings: bindings,
        peerIdentity: _peer,
        cache: ApprovalCache(),
      );
      expect(denied, isA<ApprovalDeny>());
      expect(bindings.userAuthSeen, isTrue);
      final late = await bindings.addSessionBind(await signedBind(keys, hostA, sessionIdFor(77), isForwarding: true));
      expect(late, isA<SessionBindRejected>());
    });

    test('userauth that does not match the bound session is denied', () async {
      final local = await stateOf('local');
      final decision = SshApprovalPolicy().decide(
        key: keyInput(),
        payload: userAuth(sessionSeed: 99),
        bindings: local,
        peerIdentity: _peer,
        cache: ApprovalCache(),
      );
      expect((decision as ApprovalDeny).reason, contains('bound session'));
    });

    test('a destination-constrained key is denied for a host the constraint does not name', () async {
      final local = await stateOf('local');
      final decision = SshApprovalPolicy().decide(
        key: keyInput(
          constraints: [
            KeeAgentDestinationConstraint(toHostKeys: [KeeAgentHostKey(hostKey: hostA.fingerprint)]),
          ],
        ),
        payload: userAuth(),
        bindings: local,
        peerIdentity: _peer,
        cache: ApprovalCache(),
      );
      expect(decision, isA<ApprovalDeny>());
    });

    test('KeeAgent confirm forces the prompt and is reported', () async {
      final local = await stateOf('local');
      final cache = ApprovalCache();
      rememberFor(cache, local);
      final decision = SshApprovalPolicy().decide(
        key: keyInput(keeAgentConfirm: true),
        payload: userAuth(),
        bindings: local,
        peerIdentity: _peer,
        cache: cache,
      );
      expect((decision as ApprovalAsk).reasons, contains(ApprovalAskReason.confirmationRequired));
    });

    test('effectiveMode: confirm settings beat the entry, the entry beats the vault default', () {
      SshApprovalDefault mode(
        SshApprovalMode entry,
        SshApprovalDefault vault, {
        bool always = false,
        bool confirm = false,
      }) => SshApprovalPolicy(
        settings: SshApprovalSettings(defaultMode: vault, alwaysConfirm: always),
      ).effectiveMode(keyInput(approval: entry, keeAgentConfirm: confirm));

      expect(mode(SshApprovalMode.inherit, SshApprovalDefault.neverAsk), SshApprovalDefault.neverAsk);
      expect(mode(SshApprovalMode.ask, SshApprovalDefault.neverAsk), SshApprovalDefault.askEveryTime);
      expect(mode(SshApprovalMode.remember, SshApprovalDefault.askEveryTime), SshApprovalDefault.rememberUntilLock);
      expect(
        mode(SshApprovalMode.remember, SshApprovalDefault.neverAsk, always: true),
        SshApprovalDefault.askEveryTime,
      );
      expect(
        mode(SshApprovalMode.inherit, SshApprovalDefault.neverAsk, confirm: true),
        SshApprovalDefault.askEveryTime,
      );
    });

    test('approval scopes are unknown, local:<fp> and forwarded:<fp>', () async {
      expect(approvalScopeFor(ConnectionBindings()).value, 'unknown');
      expect(approvalScopeFor(await stateOf('local')).value, 'local:${hostB.fingerprint}');
      expect(approvalScopeFor(await stateOf('forwarded')).value, 'forwarded:${hostB.fingerprint}');
    });
  });

  group('peer identity: pid reuse and unknown peers', () {
    String identityOf({int? pid = 100, String? exe = '/usr/bin/ssh-add', int? start = 5}) =>
        SshPeerInfo(pid: pid, exePath: exe, startTime: start, verified: true).identity;

    test('same pid with a different start time is a different peer: a remembered approval does not apply', () async {
      final local = await stateOf('local');
      final cache = ApprovalCache();
      final original = identityOf(start: 5);
      final reused = identityOf(start: 6); // the same pid, a new process
      expect(original, isNot(reused));
      rememberFor(cache, local, peer: original);

      expect(
        SshApprovalPolicy().decide(
          key: keyInput(),
          payload: userAuth(),
          bindings: local,
          peerIdentity: original,
          cache: cache,
        ),
        isA<ApprovalAllow>(),
        reason: 'the original process is still approved',
      );
      final decision = SshApprovalPolicy().decide(
        key: keyInput(),
        payload: userAuth(),
        bindings: local,
        peerIdentity: reused,
        cache: cache,
      );
      expect(decision, isA<ApprovalAsk>(), reason: 'the reused pid must prompt again');
      expect((decision as ApprovalAsk).rememberKey?.peerIdentity, reused);
    });

    test('a peer with no start time, or pid 0 (Flatpak), has the unknown identity and is never remembered', () async {
      final local = await stateOf('local');
      final cache = ApprovalCache();
      for (final unknown in [identityOf(start: null), identityOf(pid: 0), identityOf(pid: null, exe: null)]) {
        expect(unknown, 'unknown');
        final decision = SshApprovalPolicy().decide(
          key: keyInput(),
          payload: userAuth(),
          bindings: local,
          peerIdentity: unknown,
          cache: cache,
        );
        expect(decision, isA<ApprovalAsk>());
        expect((decision as ApprovalAsk).rememberKey, isNull, reason: 'no remember key for an unknown peer');
      }
    });

    test('ApprovalCache.remember refuses an unknown peer even when handed a key for it', () async {
      final local = await stateOf('local');
      final cache = ApprovalCache();
      final key = ApprovalCacheKey(
        entryUuid: 'entry-1',
        keyFingerprint: client.fingerprint,
        peerIdentity: 'unknown',
        scope: approvalScopeFor(local),
        payloadKind: 'userauth',
      );
      expect(cache.remember(key), isFalse);
      expect(cache.contains(key), isFalse);
      expect(cache.length, 0);
    });
  });
}
