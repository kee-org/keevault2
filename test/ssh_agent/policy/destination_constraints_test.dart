import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_settings.dart';
import 'package:keevault/ssh_agent/policy/destination_constraints.dart';
import 'package:keevault/ssh_agent/policy/request_classifier.dart';
import 'package:keevault/ssh_agent/policy/session_bind.dart';

import '../crypto/test_key_loader.dart';
import 'policy_fixtures.dart';

void main() {
  final keys = PolicyKeys();
  late TestKey hostA; // ed25519
  late TestKey hostB; // ecdsa P-256
  late TestKey hostC; // rsa
  late TestKey client;

  setUpAll(() async {
    hostA = await keys.load(ed25519Vector);
    hostB = await keys.load(ecdsaVector);
    hostC = await keys.load(rsaVector);
    client = hostA;
  });

  tearDownAll(keys.wipe);

  KeeAgentHostKey lineOf(TestKey key, {bool isCA = false}) =>
      KeeAgentHostKey(hostKey: '${key.key.type.wireName} ${_base64(key.blob)}', isCA: isCA);

  KeeAgentHostKey fingerprintOf(TestKey key) => KeeAgentHostKey(hostKey: key.fingerprint);

  UserAuthPayload userAuth(String user, {TestKey? key}) => UserAuthPayload(
    sessionId: sessionIdFor(1),
    user: user,
    method: 'publickey',
    algorithm: 'ssh-ed25519',
    keyBlob: (key ?? client).blob,
  );

  KeeAgentDestinationConstraint toHost(TestKey host, {String? toUser}) =>
      KeeAgentDestinationConstraint(toHostKeys: [lineOf(host)], toUser: toUser);

  KeeAgentDestinationConstraint hop({
    required List<KeeAgentHostKey> from,
    required List<KeeAgentHostKey> to,
    String? toUser,
  }) => KeeAgentDestinationConstraint(fromHostKeys: from, toHostKeys: to, toUser: toUser);

  bool allowed(DestinationDecision decision) => decision is DestinationAllowed;

  group('empty constraints and unbound connections', () {
    test('no constraints allows anything, even on an unbound connection', () {
      final decision = checkDestinationForSign(
        constraints: const [],
        bindings: ConnectionBindings(),
        payload: const SshSigPayload(namespace: 'git', hashAlgorithm: 'sha512'),
      );
      expect(allowed(decision), isTrue);
    });

    test('a constrained key on an unbound connection is refused', () {
      final decision = checkDestinationForSign(
        constraints: [toHost(hostA)],
        bindings: ConnectionBindings(),
        payload: userAuth('alice'),
      );
      expect(decision, isA<DestinationDenied>());
    });

    test('a constrained key signing a non-userauth payload is refused', () async {
      final bindings = await bindingsFor(keys, [(hostA, false)]);
      for (final payload in [const SshSigPayload(namespace: 'git', hashAlgorithm: 'sha512'), const OtherPayload()]) {
        expect(
          checkDestinationForSign(constraints: [toHost(hostA)], bindings: bindings, payload: payload),
          isA<DestinationDenied>(),
        );
      }
    });
  });

  group('first hop (local bind)', () {
    test('a constraint naming the bound host key allows that user', () async {
      final bindings = await bindingsFor(keys, [(hostA, false)]);
      expect(
        allowed(checkDestinationForSign(constraints: [toHost(hostA)], bindings: bindings, payload: userAuth('alice'))),
        isTrue,
      );
    });

    test('another host key is refused', () async {
      final bindings = await bindingsFor(keys, [(hostB, false)]);
      expect(
        checkDestinationForSign(constraints: [toHost(hostA)], bindings: bindings, payload: userAuth('alice')),
        isA<DestinationDenied>(),
      );
    });

    test('ToUser must match the userauth user when set', () async {
      final bindings = await bindingsFor(keys, [(hostA, false)]);
      final constraints = [toHost(hostA, toUser: 'alice')];
      expect(
        allowed(checkDestinationForSign(constraints: constraints, bindings: bindings, payload: userAuth('alice'))),
        isTrue,
      );
      expect(
        checkDestinationForSign(constraints: constraints, bindings: bindings, payload: userAuth('bob')),
        isA<DestinationDenied>(),
      );
    });

    test('an empty ToUser means any user', () async {
      final bindings = await bindingsFor(keys, [(hostA, false)]);
      for (final user in ['', 'alice', 'root']) {
        expect(
          allowed(
            checkDestinationForSign(
              constraints: [toHost(hostA, toUser: '')],
              bindings: bindings,
              payload: userAuth(user),
            ),
          ),
          isTrue,
          reason: user,
        );
      }
    });

    test('ToUser is a glob, as OpenSSH match_pattern', () async {
      final bindings = await bindingsFor(keys, [(hostA, false)]);
      expect(
        allowed(
          checkDestinationForSign(
            constraints: [toHost(hostA, toUser: 'ali*')],
            bindings: bindings,
            payload: userAuth('alice'),
          ),
        ),
        isTrue,
      );
      expect(
        checkDestinationForSign(
          constraints: [toHost(hostA, toUser: 'al?ce')],
          bindings: bindings,
          payload: userAuth('alix'),
        ),
        isA<DestinationDenied>(),
      );
    });

    test('a constraint with an origin FromHost is not a first-hop constraint', () async {
      final bindings = await bindingsFor(keys, [(hostA, false)]);
      final constraint = KeeAgentDestinationConstraint(fromHost: 'jump.example', toHostKeys: [lineOf(hostA)]);
      expect(
        checkDestinationForSign(constraints: [constraint], bindings: bindings, payload: userAuth('alice')),
        isA<DestinationDenied>(),
      );
    });

    test('an empty FromHost string counts as no origin', () async {
      final bindings = await bindingsFor(keys, [(hostA, false)]);
      final constraint = KeeAgentDestinationConstraint(fromHost: '', toHostKeys: [lineOf(hostA)]);
      expect(
        allowed(checkDestinationForSign(constraints: [constraint], bindings: bindings, payload: userAuth('alice'))),
        isTrue,
      );
    });

    test('a constraint with no ToHostKeys never matches, even with ToHost set', () async {
      final bindings = await bindingsFor(keys, [(hostA, false)]);
      const constraint = KeeAgentDestinationConstraint(toHost: 'server.example');
      expect(
        checkDestinationForSign(constraints: [constraint], bindings: bindings, payload: userAuth('alice')),
        isA<DestinationDenied>(),
      );
    });
  });

  group('host key text', () {
    test('the SHA256 fingerprint form matches the bound host key', () async {
      final bindings = await bindingsFor(keys, [(hostC, false)]);
      final constraint = KeeAgentDestinationConstraint(toHostKeys: [fingerprintOf(hostC)]);
      expect(
        allowed(checkDestinationForSign(constraints: [constraint], bindings: bindings, payload: userAuth('alice'))),
        isTrue,
      );
    });

    test('a CA entry never matches, even for the CA key itself', () async {
      final bindings = await bindingsFor(keys, [(hostA, false)]);
      final constraint = KeeAgentDestinationConstraint(toHostKeys: [lineOf(hostA, isCA: true)]);
      expect(
        checkDestinationForSign(constraints: [constraint], bindings: bindings, payload: userAuth('alice')),
        isA<DestinationDenied>(),
      );
    });

    test('a certificate line in a constraint never matches, even for the certified key', () async {
      final bindings = await bindingsFor(keys, [(hostA, false)]);
      final certLine = File('$vectorsDirectory/openssh/ed25519-256_plain-cert.pub').readAsStringSync().trim();
      expect(certLine, startsWith('ssh-ed25519-cert-v01@openssh.com '));
      final constraint = KeeAgentDestinationConstraint(toHostKeys: [KeeAgentHostKey(hostKey: certLine)]);
      expect(
        checkDestinationForSign(constraints: [constraint], bindings: bindings, payload: userAuth('alice')),
        isA<DestinationDenied>(),
      );
    });

    test('unparseable host key text never matches', () async {
      final bindings = await bindingsFor(keys, [(hostA, false)]);
      for (final text in ['', 'garbage', 'ssh-ed25519 !!!', 'SHA256:', 'ssh-ed25519 AAAA']) {
        final constraint = KeeAgentDestinationConstraint(toHostKeys: [KeeAgentHostKey(hostKey: text)]);
        expect(
          checkDestinationForSign(constraints: [constraint], bindings: bindings, payload: userAuth('alice')),
          isA<DestinationDenied>(),
          reason: text,
        );
      }
    });

    test('a constraint matches when any one of several keys matches', () async {
      final bindings = await bindingsFor(keys, [(hostB, false)]);
      final constraint = KeeAgentDestinationConstraint(toHostKeys: [lineOf(hostA), lineOf(hostB)]);
      expect(
        allowed(checkDestinationForSign(constraints: [constraint], bindings: bindings, payload: userAuth('alice'))),
        isTrue,
      );
    });
  });

  group('forwarding chains', () {
    test('a forwarded hop then a local hop is permitted by the two hop constraints', () async {
      final bindings = await bindingsFor(keys, [(hostA, true), (hostB, false)]);
      final constraints = [
        toHost(hostA), // hop 0: from the origin, to A
        hop(from: [lineOf(hostA)], to: [lineOf(hostB)], toUser: 'alice'), // hop 1: from A, to B
      ];
      expect(
        allowed(checkDestinationForSign(constraints: constraints, bindings: bindings, payload: userAuth('alice'))),
        isTrue,
      );
    });

    test('without the second hop constraint the chain is refused', () async {
      final bindings = await bindingsFor(keys, [(hostA, true), (hostB, false)]);
      expect(
        checkDestinationForSign(constraints: [toHost(hostA)], bindings: bindings, payload: userAuth('alice')),
        isA<DestinationDenied>(),
      );
    });

    test('a hop constraint from the wrong key does not permit the next hop', () async {
      final bindings = await bindingsFor(keys, [(hostA, true), (hostB, false)]);
      final constraints = [
        toHost(hostA),
        hop(from: [lineOf(hostC)], to: [lineOf(hostB)]),
      ];
      expect(
        checkDestinationForSign(constraints: constraints, bindings: bindings, payload: userAuth('alice')),
        isA<DestinationDenied>(),
      );
    });

    test('the user is checked at the final hop only', () async {
      final bindings = await bindingsFor(keys, [(hostA, true), (hostB, false)]);
      final constraints = [
        hop(from: [], to: [lineOf(hostA)], toUser: 'carol'), // would not match alice, but is not the final hop
        hop(from: [lineOf(hostA)], to: [lineOf(hostB)], toUser: 'alice'),
      ];
      expect(
        allowed(checkDestinationForSign(constraints: constraints, bindings: bindings, payload: userAuth('alice'))),
        isTrue,
      );
    });

    test('signing userauth on a forwarded final hop is refused', () async {
      final bindings = await bindingsFor(keys, [(hostA, true)]);
      expect(
        checkDestinationForSign(constraints: [toHost(hostA)], bindings: bindings, payload: userAuth('alice')),
        isA<DestinationDenied>(),
      );
    });
  });

  group('listing', () {
    test('no constraints or an unbound connection list the key', () {
      expect(constraintsPermitListing(constraints: const [], bindings: ConnectionBindings()), isTrue);
      expect(constraintsPermitListing(constraints: [toHost(hostA)], bindings: ConnectionBindings()), isTrue);
    });

    test('a local bind lists the key only when a constraint names the host', () async {
      final bindings = await bindingsFor(keys, [(hostA, false)]);
      expect(constraintsPermitListing(constraints: [toHost(hostA)], bindings: bindings), isTrue);
      expect(constraintsPermitListing(constraints: [toHost(hostB)], bindings: bindings), isFalse);
    });

    test('a forwarded last hop lists the key only if it may be used beyond that host', () async {
      final bindings = await bindingsFor(keys, [(hostA, true)]);
      // The origin hop is allowed, but no constraint runs from A onward.
      expect(constraintsPermitListing(constraints: [toHost(hostA)], bindings: bindings), isFalse);
      final beyond = [
        toHost(hostA),
        hop(from: [lineOf(hostA)], to: [lineOf(hostB)]),
      ];
      expect(constraintsPermitListing(constraints: beyond, bindings: bindings), isTrue);
    });
  });

  group('sshPatternMatches', () {
    test('handles *, ?, literals and case', () {
      expect(sshPatternMatches('*', ''), isTrue);
      expect(sshPatternMatches('*', 'anything'), isTrue);
      expect(sshPatternMatches('a*b', 'ab'), isTrue);
      expect(sshPatternMatches('a*b', 'axxb'), isTrue);
      expect(sshPatternMatches('a?b', 'a/b'), isTrue);
      expect(sshPatternMatches('a?b', 'ab'), isFalse);
      expect(sshPatternMatches('Alice', 'alice'), isFalse);
      expect(sshPatternMatches('ali', 'alice'), isFalse);
      expect(sshPatternMatches('*a*a*', 'banana'), isTrue);
      expect(sshPatternMatches('', 'x'), isFalse);
    });
  });
}

/// Standard base64 of [bytes], as in an OpenSSH public key line.
String _base64(List<int> bytes) => base64Encode(bytes);
