import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/policy/request_classifier.dart';
import 'package:keevault/ssh_agent/protocol/ssh_wire.dart';

import 'policy_fixtures.dart';

void main() {
  final keys = PolicyKeys();
  late TestKey ed;
  late TestKey rsa;
  late TestKey host;

  setUpAll(() async {
    ed = await keys.load(ed25519Vector);
    rsa = await keys.load(rsaVector);
    host = await keys.load(ecdsaVector);
  });

  tearDownAll(keys.wipe);

  Uint8List plainUserAuth({String user = 'alice'}) =>
      userAuthData(sessionId: sessionIdFor(1), user: user, keyBlob: ed.blob, algorithm: 'ssh-ed25519');

  group('userauth', () {
    test('a plain publickey request is classified with its fields', () {
      final payload = classifySignPayload(plainUserAuth(), keyBlob: ed.blob);
      expect(payload, isA<UserAuthPayload>());
      final userAuth = payload as UserAuthPayload;
      expect(userAuth.user, 'alice');
      expect(userAuth.method, 'publickey');
      expect(userAuth.algorithm, 'ssh-ed25519');
      expect(userAuth.sessionId, sessionIdFor(1));
      expect(userAuth.keyBlob, ed.blob);
      expect(userAuth.hostKey, isNull);
    });

    test('a hostbound request carries the server host key', () {
      final data = userAuthData(
        sessionId: sessionIdFor(2),
        user: 'bob',
        keyBlob: ed.blob,
        algorithm: 'ssh-ed25519',
        hostKey: host.blob,
      );
      final payload = classifySignPayload(data, keyBlob: ed.blob) as UserAuthPayload;
      expect(payload.method, 'publickey-hostbound-v00@openssh.com');
      expect(payload.hostKey, host.blob);
    });

    test('an RSA key accepts ssh-rsa, rsa-sha2-256 and rsa-sha2-512', () {
      for (final algorithm in ['ssh-rsa', 'rsa-sha2-256', 'rsa-sha2-512']) {
        final data = userAuthData(sessionId: sessionIdFor(3), user: 'r', keyBlob: rsa.blob, algorithm: algorithm);
        expect(classifySignPayload(data, keyBlob: rsa.blob), isA<UserAuthPayload>(), reason: algorithm);
      }
    });

    test('an algorithm of another key type is other', () {
      final data = userAuthData(sessionId: sessionIdFor(3), user: 'r', keyBlob: rsa.blob, algorithm: 'ssh-ed25519');
      expect(classifySignPayload(data, keyBlob: rsa.blob), isA<OtherPayload>());
    });

    test('a key blob that differs from the key being signed is other', () {
      expect(classifySignPayload(plainUserAuth(), keyBlob: rsa.blob), isA<OtherPayload>());
    });

    test('a request without the signature-follows flag is other', () {
      final data = userAuthData(
        sessionId: sessionIdFor(1),
        user: 'alice',
        keyBlob: ed.blob,
        algorithm: 'ssh-ed25519',
        sigFollows: false,
      );
      expect(classifySignPayload(data, keyBlob: ed.blob), isA<OtherPayload>());
    });

    test('a wrong service name is other', () {
      final data = userAuthData(
        sessionId: sessionIdFor(1),
        user: 'alice',
        keyBlob: ed.blob,
        algorithm: 'ssh-ed25519',
        service: 'ssh-userauth',
      );
      expect(classifySignPayload(data, keyBlob: ed.blob), isA<OtherPayload>());
    });

    test('an unknown method is other', () {
      final data = userAuthData(
        sessionId: sessionIdFor(1),
        user: 'alice',
        keyBlob: ed.blob,
        algorithm: 'ssh-ed25519',
        method: 'password',
      );
      expect(classifySignPayload(data, keyBlob: ed.blob), isA<OtherPayload>());
    });

    test('a message type other than 50 is other', () {
      final data = userAuthData(
        sessionId: sessionIdFor(1),
        user: 'alice',
        keyBlob: ed.blob,
        algorithm: 'ssh-ed25519',
        messageType: 51,
      );
      expect(classifySignPayload(data, keyBlob: ed.blob), isA<OtherPayload>());
    });

    test('an empty session id is other', () {
      final data = userAuthData(sessionId: Uint8List(0), user: 'alice', keyBlob: ed.blob, algorithm: 'ssh-ed25519');
      expect(classifySignPayload(data, keyBlob: ed.blob), isA<OtherPayload>());
    });

    test('trailing bytes after a plain request are other', () {
      final data = Uint8List.fromList([...plainUserAuth(), 0]);
      expect(classifySignPayload(data, keyBlob: ed.blob), isA<OtherPayload>());
    });

    test('trailing bytes after a hostbound request are other', () {
      final data = Uint8List.fromList([
        ...userAuthData(
          sessionId: sessionIdFor(1),
          user: 'alice',
          keyBlob: ed.blob,
          algorithm: 'ssh-ed25519',
          hostKey: host.blob,
        ),
        9,
      ]);
      expect(classifySignPayload(data, keyBlob: ed.blob), isA<OtherPayload>());
    });

    test('a hostbound request whose host key is not a key is other', () {
      final data = userAuthData(
        sessionId: sessionIdFor(1),
        user: 'alice',
        keyBlob: ed.blob,
        algorithm: 'ssh-ed25519',
        hostKey: Uint8List.fromList([0, 0, 0, 3, 1, 2, 3]),
      );
      expect(classifySignPayload(data, keyBlob: ed.blob), isA<OtherPayload>());
    });

    test('a user name that is not UTF-8 is other', () {
      final writer = SshWriter()
        ..writeString(sessionIdFor(1))
        ..writeByte(50)
        ..writeString([0xff, 0xfe])
        ..writeStringUtf8('ssh-connection')
        ..writeStringUtf8('publickey')
        ..writeBool(true)
        ..writeStringUtf8('ssh-ed25519')
        ..writeString(ed.blob);
      expect(classifySignPayload(writer.toBytes(), keyBlob: ed.blob), isA<OtherPayload>());
    });

    test('every truncation of a valid request is other', () {
      final full = plainUserAuth();
      for (var length = 0; length < full.length; length++) {
        final cut = Uint8List.sublistView(full, 0, length);
        expect(classifySignPayload(cut, keyBlob: ed.blob), isA<OtherPayload>(), reason: 'length $length');
      }
    });
  });

  group('SSHSIG', () {
    test('is classified with its namespace and hash algorithm', () {
      final payload = classifySignPayload(sshSigData(namespace: 'file'), keyBlob: ed.blob);
      expect(payload, isA<SshSigPayload>());
      final sig = payload as SshSigPayload;
      expect(sig.namespace, 'file');
      expect(sig.hashAlgorithm, 'sha512');
    });

    test('trailing bytes make it other', () {
      final data = Uint8List.fromList([...sshSigData(), 1]);
      expect(classifySignPayload(data, keyBlob: ed.blob), isA<OtherPayload>());
    });

    test('a wrong magic is other', () {
      final data = sshSigData();
      data[0] = 'X'.codeUnitAt(0);
      expect(classifySignPayload(data, keyBlob: ed.blob), isA<OtherPayload>());
    });

    test('a truncated SSHSIG is other', () {
      final data = sshSigData();
      expect(
        classifySignPayload(Uint8List.sublistView(data, 0, data.length - 1), keyBlob: ed.blob),
        isA<OtherPayload>(),
      );
    });
  });

  group('other', () {
    test('raw data is other', () {
      expect(classifySignPayload(Uint8List.fromList(List.filled(40, 0x41)), keyBlob: ed.blob), isA<OtherPayload>());
    });

    test('empty data is other', () {
      expect(classifySignPayload(Uint8List(0), keyBlob: ed.blob), isA<OtherPayload>());
    });

    test('a key blob that is not a key does not throw', () {
      expect(
        classifySignPayload(plainUserAuth(), keyBlob: Uint8List.fromList([0, 0, 0, 1, 0x41])),
        isA<OtherPayload>(),
      );
    });
  });
}
