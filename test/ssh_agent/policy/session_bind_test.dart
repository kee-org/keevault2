import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/keys/public_key.dart';
import 'package:keevault/ssh_agent/policy/request_classifier.dart';
import 'package:keevault/ssh_agent/policy/session_bind.dart';
import 'package:keevault/ssh_agent/protocol/extensions.dart';

import '../crypto/test_key_loader.dart';
import 'policy_fixtures.dart';

void main() {
  final keys = PolicyKeys();
  late TestKey ed;
  late TestKey ecdsa;
  late TestKey rsa;

  setUpAll(() async {
    ed = await keys.load(ed25519Vector);
    ecdsa = await keys.load(ecdsaVector);
    rsa = await keys.load(rsaVector);
  });

  tearDownAll(keys.wipe);

  void expectAccepted(SessionBindResult result) {
    expect(result, isA<SessionBindAccepted>(), reason: result is SessionBindRejected ? result.reason : null);
  }

  void expectRejected(SessionBindResult result, {String? contains}) {
    expect(result, isA<SessionBindRejected>());
    if (contains != null) {
      expect((result as SessionBindRejected).reason, predicate((String r) => r.contains(contains)));
    }
  }

  group('verification', () {
    test('a fresh connection is unbound', () {
      final bindings = ConnectionBindings();
      expect(bindings.state, ConnectionBindingState.unbound);
      expect(bindings.lastBinding, isNull);
      expect(bindings.isForwarded, isFalse);
      expect(bindings.closeReason, isNull);
    });

    test('a local Ed25519 host bind is accepted and records the fingerprint', () async {
      final bindings = ConnectionBindings();
      final result = await bindings.addSessionBind(await signedBind(keys, ed, sessionIdFor(1)));
      expectAccepted(result);
      expect(bindings.state, ConnectionBindingState.local);
      expect(bindings.lastBinding!.hostKeyFingerprint, ed.fingerprint);
      expect(bindings.lastBinding!.sessionId, sessionIdFor(1));
      expect(bindings.lastBinding!.isForwarding, isFalse);
    });

    test('ECDSA P-256 and RSA (rsa-sha2-512) host keys verify', () async {
      for (final host in [ecdsa, rsa]) {
        final bindings = ConnectionBindings();
        expectAccepted(await bindings.addSessionBind(await signedBind(keys, host, sessionIdFor(2))));
        expect(bindings.lastBinding!.hostKeyFingerprint, host.fingerprint, reason: host.path);
      }
    });

    test('a signature over a different session id is rejected', () async {
      final message = await signedBind(keys, ed, sessionIdFor(1));
      final other = SessionBindMessage(
        hostKey: message.hostKey,
        sessionId: sessionIdFor(9),
        signature: message.signature,
        isForwarding: false,
      );
      final bindings = ConnectionBindings();
      expectRejected(await bindings.addSessionBind(other), contains: 'did not verify');
    });

    test('a flipped signature byte is rejected', () async {
      final message = await signedBind(keys, ed, sessionIdFor(1));
      final tampered = Uint8List.fromList(message.signature)..last ^= 0x01;
      final bindings = ConnectionBindings();
      expectRejected(
        await bindings.addSessionBind(
          SessionBindMessage(
            hostKey: message.hostKey,
            sessionId: message.sessionId,
            signature: tampered,
            isForwarding: false,
          ),
        ),
        contains: 'did not verify',
      );
    });

    test('a signature made by another key is rejected', () async {
      final message = await signedBind(keys, ecdsa, sessionIdFor(1));
      final bindings = ConnectionBindings();
      expectRejected(
        await bindings.addSessionBind(
          SessionBindMessage(
            hostKey: ed.blob,
            sessionId: message.sessionId,
            signature: message.signature,
            isForwarding: false,
          ),
        ),
        contains: 'did not verify',
      );
    });

    test('a host certificate is rejected even though it parses', () async {
      final certLine = File('$vectorsDirectory/openssh/ed25519-256_plain-cert.pub').readAsStringSync().trim();
      final certBlob = SshPublicKey.parseAuthorizedKeysLine(certLine).blob;
      final message = await signedBind(keys, ed, sessionIdFor(1));
      final bindings = ConnectionBindings();
      expectRejected(
        await bindings.addSessionBind(
          SessionBindMessage(
            hostKey: certBlob,
            sessionId: message.sessionId,
            signature: message.signature,
            isForwarding: false,
          ),
        ),
        contains: 'certificates',
      );
    });

    test('a host key that is not a valid key is rejected', () async {
      final message = await signedBind(keys, ed, sessionIdFor(1));
      final bindings = ConnectionBindings();
      expectRejected(
        await bindings.addSessionBind(
          SessionBindMessage(
            hostKey: Uint8List.fromList([0, 0, 0, 7, 0x73, 0x73, 0x68, 0x2d, 0x64, 0x73, 0x73]),
            sessionId: message.sessionId,
            signature: message.signature,
            isForwarding: false,
          ),
        ),
      );
    });

    test('an empty signature is rejected', () async {
      final message = await signedBind(keys, ed, sessionIdFor(1));
      final bindings = ConnectionBindings();
      expectRejected(
        await bindings.addSessionBind(
          SessionBindMessage(
            hostKey: message.hostKey,
            sessionId: message.sessionId,
            signature: Uint8List(0),
            isForwarding: false,
          ),
        ),
      );
    });
  });

  group('limits and fail-closed rules', () {
    test('at most 16 bindings: the 17th is rejected and closes the connection', () async {
      final bindings = ConnectionBindings();
      for (var i = 0; i < sshSessionBindMaxBindings; i++) {
        expectAccepted(
          await bindings.addSessionBind(await signedBind(keys, ed, sessionIdFor(100 + i), isForwarding: true)),
        );
      }
      expect(bindings.bindings, hasLength(16));
      expectRejected(
        await bindings.addSessionBind(await signedBind(keys, ed, sessionIdFor(200), isForwarding: true)),
        contains: 'too many',
      );
      expect(bindings.closeReason, isNotNull);
    });

    test('a session id of 128 bytes is accepted and 129 bytes is rejected', () async {
      final ok = ConnectionBindings();
      expectAccepted(await ok.addSessionBind(await signedBind(keys, ed, Uint8List(128)..fillRange(0, 128, 5))));

      final tooLong = ConnectionBindings();
      expectRejected(
        await tooLong.addSessionBind(await signedBind(keys, ed, Uint8List(129)..fillRange(0, 129, 5))),
        contains: 'length',
      );
    });

    test('an empty session id is rejected', () async {
      final bindings = ConnectionBindings();
      expectRejected(await bindings.addSessionBind(await signedBind(keys, ed, Uint8List(0))), contains: 'length');
    });

    test('a duplicate session id is rejected, even with the same key', () async {
      final bindings = ConnectionBindings();
      expectAccepted(await bindings.addSessionBind(await signedBind(keys, ed, sessionIdFor(3), isForwarding: true)));
      expectRejected(
        await bindings.addSessionBind(await signedBind(keys, ed, sessionIdFor(3), isForwarding: true)),
        contains: 'duplicate',
      );
    });

    test('a bind after a local bind is rejected, as OpenSSH does', () async {
      final bindings = ConnectionBindings();
      expectAccepted(await bindings.addSessionBind(await signedBind(keys, ed, sessionIdFor(4))));
      expectRejected(
        await bindings.addSessionBind(await signedBind(keys, ecdsa, sessionIdFor(5), isForwarding: true)),
        contains: 'local',
      );
    });

    test('a bind after a userauth request is rejected', () async {
      final bindings = ConnectionBindings();
      expectAccepted(await bindings.addSessionBind(await signedBind(keys, ed, sessionIdFor(6), isForwarding: true)));
      bindings.noteUserAuthRequest();
      expect(bindings.userAuthSeen, isTrue);
      expectRejected(
        await bindings.addSessionBind(await signedBind(keys, ed, sessionIdFor(7), isForwarding: true)),
        contains: 'userauth',
      );
    });

    test('once rejected, the connection refuses every later bind, even a valid one', () async {
      final bindings = ConnectionBindings();
      final message = await signedBind(keys, ed, sessionIdFor(8));
      expectRejected(
        await bindings.addSessionBind(
          SessionBindMessage(
            hostKey: message.hostKey,
            sessionId: message.sessionId,
            signature: Uint8List(3),
            isForwarding: false,
          ),
        ),
      );
      expectRejected(await bindings.addSessionBind(message), contains: 'closed');
      expect(bindings.bindings, isEmpty);
    });
  });

  group('state', () {
    test('forwarded is sticky: a later local bind does not clear it', () async {
      final bindings = ConnectionBindings();
      expectAccepted(await bindings.addSessionBind(await signedBind(keys, ed, sessionIdFor(10), isForwarding: true)));
      expect(bindings.state, ConnectionBindingState.forwarded);
      expectAccepted(await bindings.addSessionBind(await signedBind(keys, ecdsa, sessionIdFor(11))));
      expect(bindings.isForwarded, isTrue);
      expect(bindings.state, ConnectionBindingState.forwarded);
      expect(bindings.lastBinding!.hostKeyFingerprint, ecdsa.fingerprint);
    });

    test('several forwarding binds are accepted and the last one is the destination', () async {
      final bindings = ConnectionBindings();
      expectAccepted(await bindings.addSessionBind(await signedBind(keys, ed, sessionIdFor(12), isForwarding: true)));
      expectAccepted(await bindings.addSessionBind(await signedBind(keys, rsa, sessionIdFor(13), isForwarding: true)));
      expect(bindings.bindings, hasLength(2));
      expect(bindings.lastBinding!.hostKeyFingerprint, rsa.fingerprint);
    });
  });

  group('userauth against the bound session', () {
    test('with no bindings there is nothing to contradict', () {
      final payload = UserAuthPayload(
        sessionId: sessionIdFor(1),
        user: 'alice',
        method: 'publickey',
        algorithm: 'ssh-ed25519',
        keyBlob: ed.blob,
      );
      expect(ConnectionBindings().userAuthMatchesLastBinding(payload), isTrue);
    });

    test('the last bound session id and host key match', () async {
      final bindings = ConnectionBindings();
      expectAccepted(await bindings.addSessionBind(await signedBind(keys, ed, sessionIdFor(20), isForwarding: true)));
      final matching = UserAuthPayload(
        sessionId: sessionIdFor(20),
        user: 'alice',
        method: 'publickey-hostbound-v00@openssh.com',
        algorithm: 'ssh-ed25519',
        keyBlob: ed.blob,
        hostKey: ed.blob,
      );
      expect(bindings.userAuthMatchesLastBinding(matching), isTrue);
    });

    test('a different session id does not match', () async {
      final bindings = ConnectionBindings();
      expectAccepted(await bindings.addSessionBind(await signedBind(keys, ed, sessionIdFor(20))));
      final other = UserAuthPayload(
        sessionId: sessionIdFor(21),
        user: 'alice',
        method: 'publickey',
        algorithm: 'ssh-ed25519',
        keyBlob: ed.blob,
      );
      expect(bindings.userAuthMatchesLastBinding(other), isFalse);
    });

    test('a hostbound request naming another host key does not match', () async {
      final bindings = ConnectionBindings();
      expectAccepted(await bindings.addSessionBind(await signedBind(keys, ed, sessionIdFor(22))));
      final other = UserAuthPayload(
        sessionId: sessionIdFor(22),
        user: 'alice',
        method: 'publickey-hostbound-v00@openssh.com',
        algorithm: 'ecdsa-sha2-nistp256',
        keyBlob: ed.blob,
        hostKey: ecdsa.blob,
      );
      expect(bindings.userAuthMatchesLastBinding(other), isFalse);
    });
  });
}
