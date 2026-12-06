import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/keys/key_type.dart';
import 'package:keevault/ssh_agent/keys/private_key.dart';
import 'package:keevault/ssh_agent/keys/public_key.dart';
import 'package:keevault/ssh_agent/protocol/ssh_wire.dart';
import 'package:pointycastle/export.dart' as pc;

Uint8List _publicKeyFromManifest(String file) {
  final entries = (jsonDecode(File('test/ssh_agent/vectors/manifest.json').readAsStringSync())['files'] as List);
  final bare = file.replaceAll('.pub', '');
  final entry = entries.cast<Map<String, dynamic>>().firstWhere((e) => e['file'] == file || e['file'] == bare);
  return base64.decode((entry['public_key'] as String).split(' ')[1]);
}

Uint8List _bytes(int length, int seed) => Uint8List.fromList(List.generate(length, (i) => (i * 7 + seed) & 0xFF));

void main() {
  group('SshEd25519PrivateKey', () {
    test('holds the seed and the public key, and exposes a plain ed25519 public key', () {
      final pub = Uint8List.sublistView(_publicKeyFromManifest('openssh/ed25519-256_plain.pub'), 19);
      expect(pub.length, 32);
      final key = SshEd25519PrivateKey(seed: _bytes(32, 1), publicKey: pub, comment: 'me');
      expect(key.type, SshKeyType.ed25519);
      expect(key.publicKey.ed25519Key, pub);
      expect(key.comment, 'me');
      expect(key.seed, _bytes(32, 1));
      expect(key.publicKey.fingerprintSha256(), startsWith('SHA256:'));
    });

    test('seed and public key lengths are checked', () {
      expect(
        () => SshEd25519PrivateKey(seed: _bytes(31, 1), publicKey: _bytes(32, 2)),
        throwsA(isA<SshWireException>()),
      );
      expect(
        () => SshEd25519PrivateKey(seed: _bytes(32, 1), publicKey: _bytes(33, 2)),
        throwsA(isA<SshWireException>()),
      );
    });

    test('the key copies its input, and wipe zeroes the seed and blocks later access', () {
      final seed = _bytes(32, 3);
      final key = SshEd25519PrivateKey(seed: seed, publicKey: _bytes(32, 4));
      seed.fillRange(0, 32, 0xAA);
      expect(key.seed.first, 3, reason: 'the key keeps its own copy');
      final owned = key.seed;
      key.wipe();
      expect(key.isWiped, isTrue);
      expect(owned.every((b) => b == 0), isTrue, reason: 'wipe zeroes the owned bytes');
      expect(() => key.seed, throwsStateError);
    });

    test('toString shows the type only', () {
      final key = SshEd25519PrivateKey(seed: _bytes(32, 5), publicKey: _bytes(32, 6));
      expect(key.toString(), 'SshPrivateKey(ssh-ed25519)');
    });
  });

  group('SshEcdsaPrivateKey', () {
    final domain = pc.ECDomainParameters('secp256r1');

    Uint8List pointOf(BigInt d) {
      final q = domain.G * d;
      final x = q!.x!.toBigInteger()!;
      final y = q.y!.toBigInteger()!;
      Uint8List fixed(BigInt v) {
        final out = Uint8List(32);
        for (var i = 31; i >= 0; i--) {
          out[i] = (v & BigInt.from(0xFF)).toInt();
          v = v >> 8;
        }
        return out;
      }

      return Uint8List.fromList([0x04, ...fixed(x), ...fixed(y)]);
    }

    test('validate accepts a matching pair and rejects a wrong public point', () {
      final d = BigInt.parse('1234567890123456789012345678901234567890');
      final key = SshEcdsaPrivateKey(curve: SshEcdsaCurve.nistp256, d: d, publicPoint: pointOf(d));
      expect(key.type, SshKeyType.ecdsaP256);
      expect(key.d, d);
      key.validate();

      final wrong = SshEcdsaPrivateKey(curve: SshEcdsaCurve.nistp256, d: d + BigInt.one, publicPoint: pointOf(d));
      expect(wrong.validate, throwsA(isA<SshKeyException>()));
    });

    test('validate rejects a scalar outside 1..n-1', () {
      final zero = SshEcdsaPrivateKey(curve: SshEcdsaCurve.nistp256, d: BigInt.zero, publicPoint: pointOf(BigInt.one));
      expect(zero.validate, throwsA(isA<SshKeyException>()));
      final tooBig = SshEcdsaPrivateKey(curve: SshEcdsaCurve.nistp256, d: domain.n, publicPoint: pointOf(BigInt.one));
      expect(tooBig.validate, throwsA(isA<SshKeyException>()));
    });

    test('an invalid public point is rejected at construction', () {
      final bad = Uint8List.fromList([0x04, ...List.filled(64, 1)]);
      expect(
        () => SshEcdsaPrivateKey(curve: SshEcdsaCurve.nistp256, d: BigInt.one, publicPoint: bad),
        throwsA(isA<SshWireException>()),
      );
    });

    test('wipe marks the key and blocks the scalar', () {
      final d = BigInt.from(42);
      final key = SshEcdsaPrivateKey(curve: SshEcdsaCurve.nistp256, d: d, publicPoint: pointOf(d));
      key.wipe();
      expect(key.isWiped, isTrue);
      expect(() => key.d, throwsStateError);
    });
  });

  group('SshRsaPrivateKey', () {
    // Textbook key: p=61, q=53, n=3233, e=17, d=2753. Small on purpose, so the test uses minimumRsaBits 8.
    SshRsaPrivateKey textbook({BigInt? d, BigInt? iqmp}) => SshRsaPrivateKey(
      n: BigInt.from(3233),
      e: BigInt.from(17),
      d: d ?? BigInt.from(2753),
      p: BigInt.from(61),
      q: BigInt.from(53),
      iqmp: iqmp ?? BigInt.from(53).modInverse(BigInt.from(61)),
      minimumRsaBits: 8,
      comment: 'rsa',
    );

    test('derives dP and dQ and exposes the public key', () {
      final key = textbook();
      expect(key.dP, BigInt.from(2753 % 60));
      expect(key.dQ, BigInt.from(2753 % 52));
      expect(key.publicKey.rsaModulus, BigInt.from(3233));
      expect(key.publicKey.rsaExponent, BigInt.from(17));
      expect(key.type, SshKeyType.rsa);
      expect(key.comment, 'rsa');
    });

    test('validate accepts a consistent key', () {
      textbook().validate();
    });

    test('validate rejects a wrong exponent, a wrong iqmp and a wrong modulus', () {
      expect(textbook(d: BigInt.from(2752)).validate, throwsA(isA<SshKeyException>()));
      expect(textbook(iqmp: BigInt.from(2)).validate, throwsA(isA<SshKeyException>()));
      final badN = SshRsaPrivateKey(
        n: BigInt.from(3234),
        e: BigInt.from(17),
        d: BigInt.from(2753),
        p: BigInt.from(61),
        q: BigInt.from(53),
        iqmp: BigInt.from(53).modInverse(BigInt.from(61)),
        minimumRsaBits: 8,
      );
      expect(badN.validate, throwsA(isA<SshKeyException>()));
    });

    test('the default minimum modulus size rejects the textbook key', () {
      expect(
        () => SshRsaPrivateKey(
          n: BigInt.from(3233),
          e: BigInt.from(17),
          d: BigInt.from(2753),
          p: BigInt.from(61),
          q: BigInt.from(53),
          iqmp: BigInt.from(53).modInverse(BigInt.from(61)),
        ),
        throwsA(isA<SshWireException>()),
      );
    });

    test('wipe marks the key and blocks the secrets', () {
      final key = textbook();
      key.wipe();
      expect(key.isWiped, isTrue);
      expect(() => key.d, throwsStateError);
      expect(() => key.validate(), throwsStateError);
    });
  });
}
