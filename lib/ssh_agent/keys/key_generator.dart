// Generates new SSH private keys: Ed25519 (the default), RSA 3072 and 4096, and ECDSA P-256.
//
// Pure Dart and web-safe: no dart:io, no Flutter. Randomness comes from [Random.secure] by default. RSA and ECDSA use
// PointyCastle's Fortuna generator seeded with 32 bytes from the same source, so the caller's [Random] is the only
// entropy input. Passing a non-secure [Random] (for tests) is the caller's decision.
//
// Every key is checked before it is returned: its public key blob must parse, it must pass [SshRsaPrivateKey.validate]
// or [SshEcdsaPrivateKey.validate] where the type has one, and a random message signed with [DartSshSigner] must verify
// with [verifySshSignature]. A failed check throws [SshKeyGenerationException] and no key is returned.
//
// RSA generation is slow in Dart (see the timings in the report of stage 5A): it is CPU-bound and synchronous in
// PointyCastle, so it blocks the isolate it runs in. The API is async so that callers can show progress between steps,
// and [generateSshKeyInBackground] (`key_generator_background.dart`) runs it in a separate isolate on native platforms.
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/dart.dart' show DartEd25519;
import 'package:keevault/ssh_agent/crypto/dart_ssh_signer.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signature.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signer.dart';
import 'package:keevault/ssh_agent/keys/key_type.dart';
import 'package:keevault/ssh_agent/keys/private_key.dart';
import 'package:keevault/ssh_agent/keys/public_key.dart';
import 'package:keevault/ssh_agent/protocol/ssh_wire.dart';
import 'package:pointycastle/export.dart' as pc;

/// The key types the generator makes. Ed25519 is the default in the UI.
enum SshKeyGenerationType {
  ed25519(256, SshKeyType.ed25519),
  rsa3072(3072, SshKeyType.rsa),
  rsa4096(4096, SshKeyType.rsa),
  ecdsaP256(256, SshKeyType.ecdsaP256);

  const SshKeyGenerationType(this.bits, this.keyType);

  /// The RSA modulus length in bits, or 256 for the two 256-bit types (Ed25519 and P-256).
  final int bits;

  /// The key type of the generated key.
  final SshKeyType keyType;
}

/// Key generation failed, or a generated key did not pass its own checks. The message never contains key material.
class SshKeyGenerationException implements Exception {
  const SshKeyGenerationException(this.message);

  final String message;

  @override
  String toString() => 'SshKeyGenerationException: $message';
}

/// The RSA public exponent. Fixed: F4 is what OpenSSH and every other common tool use.
final BigInt _rsaPublicExponent = BigInt.from(65537);

/// The Fortuna seed length in bytes.
const int _seedLength = 32;

/// Probable-prime certainty for PointyCastle's Miller-Rabin test (rounds).
const int _primeCertainty = 64;

/// Generates a new private key of [type] with [comment]. Every key is self-checked (see the library comment) before it
/// is returned; the caller owns the key and should [SshPrivateKey.wipe] it when done.
///
/// Throws [SshKeyGenerationException] if a generated key fails a check. The check is a bug guard, so this should not
/// happen in practice.
Future<SshPrivateKey> generateSshKey(SshKeyGenerationType type, {String comment = '', Random? random}) async {
  final rng = random ?? Random.secure();
  final SshPrivateKey key;
  try {
    key = switch (type) {
      SshKeyGenerationType.ed25519 => await _generateEd25519(comment, rng),
      SshKeyGenerationType.rsa3072 || SshKeyGenerationType.rsa4096 => _generateRsa(type.bits, comment, rng),
      SshKeyGenerationType.ecdsaP256 => _generateEcdsaP256(comment, rng),
    };
  } on SshKeyException {
    throw const SshKeyGenerationException('generated key failed its consistency check');
  }
  try {
    await _selfCheck(key, rng);
  } on SshKeyGenerationException {
    key.wipe();
    rethrow;
  }
  return key;
}

Future<SshPrivateKey> _generateEd25519(String comment, Random random) async {
  final seed = _randomBytes(32, random);
  try {
    final keyPair = await DartEd25519().newKeyPairFromSeed(seed);
    final publicKey = await keyPair.extractPublicKey();
    return SshEd25519PrivateKey(seed: seed, publicKey: Uint8List.fromList(publicKey.bytes), comment: comment);
  } finally {
    seed.fillRange(0, seed.length, 0);
  }
}

SshRsaPrivateKey _generateRsa(int bits, String comment, Random random) {
  final components = _generateRsaComponents(bits, random);
  final key = SshRsaPrivateKey(
    n: components.n,
    e: components.e,
    d: components.d,
    p: components.p,
    q: components.q,
    iqmp: components.iqmp,
    comment: comment,
  );
  key.validate();
  return key;
}

/// The RSA values of one generated key.
class _RsaComponents {
  const _RsaComponents({
    required this.n,
    required this.e,
    required this.d,
    required this.p,
    required this.q,
    required this.iqmp,
  });

  final BigInt n;
  final BigInt e;
  final BigInt d;
  final BigInt p;
  final BigInt q;
  final BigInt iqmp;
}

/// Generates primes with PointyCastle and keeps the pair only when it meets these checks:
///
/// * n has exactly [bits] bits, so the modulus length is exact (PointyCastle makes p and q of half the length each);
/// * p and q differ by more than 2^(bits/2 - 100) (the NIST SP 800-56B / FIPS 186-4 bound, far looser than the
///   random case, so it only rejects degenerate pairs);
/// * gcd(e, p - 1) = gcd(e, q - 1) = 1, so e is invertible.
///
/// The private exponent is d = e^-1 mod lcm(p - 1, q - 1) (the Carmichael function, which is no larger than phi and
/// gives the same signatures). iqmp is q^-1 mod p. p is the larger prime, as in OpenSSL and OpenSSH.
_RsaComponents _generateRsaComponents(int bits, Random random) {
  final generator = pc.RSAKeyGenerator()
    ..init(
      pc.ParametersWithRandom(
        pc.RSAKeyGeneratorParameters(_rsaPublicExponent, bits, _primeCertainty),
        _fortuna(random),
      ),
    );
  final minimumDifference = BigInt.one << (bits ~/ 2 - 100);
  while (true) {
    final pair = generator.generateKeyPair();
    final priv = pair.privateKey;
    var p = priv.p!;
    var q = priv.q!;
    final n = priv.modulus!;
    if (n.bitLength != bits) continue;
    if ((p - q).abs() < minimumDifference) continue;
    final pMinus = p - BigInt.one;
    final qMinus = q - BigInt.one;
    if (_rsaPublicExponent.gcd(pMinus) != BigInt.one || _rsaPublicExponent.gcd(qMinus) != BigInt.one) continue;
    if (p * q != n) continue;
    if (p < q) {
      final swap = p;
      p = q;
      q = swap;
    }
    final carmichael = (p - BigInt.one) * (q - BigInt.one) ~/ (p - BigInt.one).gcd(q - BigInt.one);
    final d = _rsaPublicExponent.modInverse(carmichael);
    final iqmp = q.modInverse(p);
    return _RsaComponents(n: n, e: _rsaPublicExponent, d: d, p: p, q: q, iqmp: iqmp);
  }
}

SshEcdsaPrivateKey _generateEcdsaP256(String comment, Random random) {
  final curve = SshEcdsaCurve.nistp256;
  final generator = pc.ECKeyGenerator()
    ..init(
      pc.ParametersWithRandom(pc.ECKeyGeneratorParameters(pc.ECDomainParameters(curve.domainName)), _fortuna(random)),
    );
  final pair = generator.generateKeyPair();
  final pub = pair.publicKey;
  final priv = pair.privateKey;
  final x = pub.Q!.x!.toBigInteger()!;
  final y = pub.Q!.y!.toBigInteger()!;
  final point = Uint8List(1 + 2 * curve.coordinateBytes)..[0] = 0x04;
  point.setRange(1, 1 + curve.coordinateBytes, _bigEndian(x, curve.coordinateBytes));
  point.setRange(1 + curve.coordinateBytes, point.length, _bigEndian(y, curve.coordinateBytes));
  final key = SshEcdsaPrivateKey(curve: curve, d: priv.d!, publicPoint: point, comment: comment);
  key.validate();
  return key;
}

/// Signs a random message with the generated key and verifies the signature through the public key blob. Also parses
/// the public blob, so a key whose blob is not valid cannot leave the generator.
Future<void> _selfCheck(SshPrivateKey key, Random random) async {
  try {
    SshPublicKey.parseBlob(key.publicKey.blob);
    final signer = DartSshSigner(random: random);
    try {
      final handle = await signer.load(key);
      final message = _randomBytes(64, random);
      final flags = key is SshRsaPrivateKey ? sshSignFlagRsaSha512 : 0;
      final signature = await signer.sign(handle, message, flags: flags);
      final ok = await verifySshSignature(key.publicKey.blob, message, signature);
      if (!ok) throw const SshKeyGenerationException('generated key failed its signature self-check');
    } finally {
      signer.releaseAll();
    }
  } on SshKeyGenerationException {
    rethrow;
  } on SshKeyException {
    throw const SshKeyGenerationException('generated key failed its consistency check');
  } on SshSignException {
    throw const SshKeyGenerationException('generated key failed its signature self-check');
  } on SshWireException {
    throw const SshKeyGenerationException('generated public key is not valid');
  }
}

/// A Fortuna generator seeded with 32 bytes from [random]. The seed buffer is zeroed after use.
pc.FortunaRandom _fortuna(Random random) {
  final seed = _randomBytes(_seedLength, random);
  try {
    return pc.FortunaRandom()..seed(pc.KeyParameter(seed));
  } finally {
    seed.fillRange(0, seed.length, 0);
  }
}

Uint8List _randomBytes(int length, Random random) =>
    Uint8List.fromList(List<int>.generate(length, (_) => random.nextInt(256)));

Uint8List _bigEndian(BigInt value, int length) {
  final out = Uint8List(length);
  var remaining = value;
  final byteMask = BigInt.from(0xff);
  for (var i = length - 1; i >= 0; i--) {
    out[i] = (remaining & byteMask).toInt();
    remaining = remaining >> 8;
  }
  return out;
}
