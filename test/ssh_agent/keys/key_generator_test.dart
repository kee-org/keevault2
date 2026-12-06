import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/crypto/dart_ssh_signer.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signature.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signer.dart';
import 'package:keevault/ssh_agent/keys/key_generator.dart';
import 'package:keevault/ssh_agent/keys/key_type.dart';
import 'package:keevault/ssh_agent/keys/private_key.dart';
import 'package:keevault/ssh_agent/keys/public_key.dart';

/// Signs a fresh message with [key] through the Dart signer and checks the result against the public key blob.
Future<bool> _signsAndVerifies(SshPrivateKey key, {int flags = 0}) async {
  final signer = DartSshSigner();
  final message = Uint8List.fromList(List<int>.generate(48, (i) => (i * 7 + 3) & 0xff));
  final handle = await signer.load(key);
  final signature = await signer.sign(handle, message, flags: flags);
  signer.releaseAll();
  final verified = await verifySshSignature(key.publicKey.blob, message, signature);
  // A different message must not verify with the same signature.
  final other = Uint8List.fromList([...message, 0]);
  final rejected = await verifySshSignature(key.publicKey.blob, other, signature);
  return verified && !rejected;
}

void _expectPublicKeyParses(SshPrivateKey key, SshKeyType type) {
  final parsed = SshPublicKey.parseBlob(key.publicKey.blob);
  expect(parsed, isA<SshPlainPublicKey>());
  expect(parsed.type, type);
  expect(parsed.fingerprintSha256(), key.publicKey.fingerprintSha256());
}

void main() {
  group('generateSshKey', () {
    test('ed25519 is a 32-byte seed with the matching public key', () async {
      final key = await generateSshKey(SshKeyGenerationType.ed25519, comment: 'alice@example');
      expect(key, isA<SshEd25519PrivateKey>());
      expect(key.type, SshKeyType.ed25519);
      expect(key.comment, 'alice@example');
      expect((key as SshEd25519PrivateKey).seed.length, 32);
      expect(key.publicKey.ed25519Key!.length, 32);
      _expectPublicKeyParses(key, SshKeyType.ed25519);
      expect(await _signsAndVerifies(key), isTrue);
      key.wipe();
      expect(key.isWiped, isTrue);
    });

    test('two ed25519 keys are different', () async {
      final a = await generateSshKey(SshKeyGenerationType.ed25519);
      final b = await generateSshKey(SshKeyGenerationType.ed25519);
      expect(a.publicKey.blob, isNot(equals(b.publicKey.blob)));
      expect(a.comment, isEmpty);
    });

    test('ecdsa P-256 has a point on the curve and signs', () async {
      final key = await generateSshKey(SshKeyGenerationType.ecdsaP256, comment: 'ec');
      expect(key, isA<SshEcdsaPrivateKey>());
      expect((key as SshEcdsaPrivateKey).curve, SshEcdsaCurve.nistp256);
      expect(key.comment, 'ec');
      _expectPublicKeyParses(key, SshKeyType.ecdsaP256);
      // validate() is what the generator ran; running it again must still pass.
      key.validate();
      expect(await _signsAndVerifies(key), isTrue);
    });

    test('rsa 3072 has an exact modulus length, e = 65537 and signs with rsa-sha2-512', () async {
      final key = await generateSshKey(SshKeyGenerationType.rsa3072, comment: 'rsa');
      expect(key, isA<SshRsaPrivateKey>());
      final rsa = key as SshRsaPrivateKey;
      expect(rsa.n.bitLength, 3072);
      expect(rsa.publicKey.rsaModulusBits, 3072);
      expect(rsa.e, BigInt.from(65537));
      expect(rsa.p > rsa.q, isTrue);
      expect(rsa.p * rsa.q, rsa.n);
      rsa.validate();
      _expectPublicKeyParses(key, SshKeyType.rsa);
      expect(await _signsAndVerifies(key, flags: sshSignFlagRsaSha512), isTrue);
    }, timeout: const Timeout(Duration(minutes: 5)));

    test('rsa 4096 has an exact modulus length (slow: one key)', () async {
      final key = await generateSshKey(SshKeyGenerationType.rsa4096);
      final rsa = key as SshRsaPrivateKey;
      expect(rsa.n.bitLength, 4096);
      expect(rsa.publicKey.rsaModulusBits, 4096);
      _expectPublicKeyParses(key, SshKeyType.rsa);
      expect(await _signsAndVerifies(key, flags: sshSignFlagRsaSha512), isTrue);
    }, timeout: const Timeout(Duration(minutes: 10)));

    test('a seeded Random still produces a valid key (the injection point for tests)', () async {
      final key = await generateSshKey(SshKeyGenerationType.ed25519, random: Random(1));
      expect(await _signsAndVerifies(key), isTrue);
    });
  });
}
