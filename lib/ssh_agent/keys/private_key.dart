import 'dart:typed_data';

import 'package:keevault/ssh_agent/keys/key_type.dart';
import 'package:keevault/ssh_agent/keys/public_key.dart';
import 'package:keevault/ssh_agent/protocol/ssh_wire.dart';
import 'package:pointycastle/export.dart' as pc;

/// A private key failed a consistency check. The message names the check and never contains key material.
class SshKeyException implements Exception {
  const SshKeyException(this.message);

  final String message;

  @override
  String toString() => 'SshKeyException: $message';
}

/// A decrypted private key in one of the agent's supported types. Parsers (stage 1D, 1E) construct these from their
/// raw components and then call [validate] where the type has a check.
///
/// Secrets are held as bytes the object owns (the Ed25519 seed) or as [BigInt]s (ECDSA and RSA). A `BigInt` cannot be
/// zeroed in Dart, so [wipe] only zeroes the byte arrays and marks the key as wiped; after a wipe the secret getters
/// throw [StateError]. [toString] shows the type only.
sealed class SshPrivateKey {
  SshPrivateKey(this.comment);

  /// The comment from the key file. Empty when there is none.
  final String comment;

  /// The public key that goes with this private key (a plain key, never a certificate).
  SshPlainPublicKey get publicKey;

  SshKeyType get type => publicKey.type;

  bool get isWiped;

  /// Zeroes the byte arrays this key owns and marks the key as wiped.
  void wipe();

  @override
  String toString() => 'SshPrivateKey(${type.wireName})';
}

/// An Ed25519 key. OpenSSH stores it as the 32-byte seed plus the 32-byte public key.
///
/// The constructor does not derive the public key from the seed (that needs an async SHA-512 and scalar
/// multiplication, which `package:cryptography` provides). Stage 1F's signer checks the pair before it signs.
final class SshEd25519PrivateKey extends SshPrivateKey {
  SshEd25519PrivateKey({required Uint8List seed, required Uint8List publicKey, String comment = ''})
    : _seed = _copyOfLength(seed, 32, 'ed25519 seed'),
      _publicKey = SshPlainPublicKey.ed25519(_copyOfLength(publicKey, 32, 'ed25519 public key')),
      super(comment);

  final Uint8List _seed;
  final SshPlainPublicKey _publicKey;
  bool _wiped = false;

  /// The 32-byte seed. Throws [StateError] after [wipe].
  Uint8List get seed {
    _checkNotWiped();
    return _seed;
  }

  @override
  SshPlainPublicKey get publicKey => _publicKey;

  @override
  bool get isWiped => _wiped;

  @override
  void wipe() {
    _seed.fillRange(0, _seed.length, 0);
    _wiped = true;
  }

  void _checkNotWiped() {
    if (_wiped) throw StateError('key has been wiped');
  }
}

/// An ECDSA key on one of the NIST curves. [publicPoint] is the uncompressed point `0x04 || X || Y`.
final class SshEcdsaPrivateKey extends SshPrivateKey {
  SshEcdsaPrivateKey({required this.curve, required BigInt d, required Uint8List publicPoint, String comment = ''})
    : _scalar = d,
      _publicKey = SshPlainPublicKey.ecdsa(curve, Uint8List.fromList(publicPoint)),
      super(comment);

  final SshEcdsaCurve curve;
  final BigInt _scalar;
  final SshPlainPublicKey _publicKey;
  bool _wiped = false;

  /// The private scalar. Throws [StateError] after [wipe].
  BigInt get d {
    _checkNotWiped();
    return _scalar;
  }

  @override
  SshPlainPublicKey get publicKey => _publicKey;

  @override
  bool get isWiped => _wiped;

  /// Checks that 1 <= d < n and that d*G equals the public point. This does a scalar multiplication.
  void validate() {
    final domain = pc.ECDomainParameters(curve.domainName);
    if (_scalar <= BigInt.zero || _scalar >= domain.n) {
      throw const SshKeyException('ecdsa private scalar is out of range');
    }
    final q = domain.G * _scalar;
    if (q == null || q.isInfinity) throw const SshKeyException('ecdsa private scalar gives the point at infinity');
    if (q.x!.toBigInteger() != _publicKey.ecdsaX || q.y!.toBigInteger() != _publicKey.ecdsaY) {
      throw const SshKeyException('ecdsa public point does not match the private scalar');
    }
  }

  @override
  void wipe() {
    // A BigInt cannot be zeroed in Dart; the key is marked wiped so no further use is possible.
    _wiped = true;
  }

  void _checkNotWiped() {
    if (_wiped) throw StateError('key has been wiped');
  }
}

/// An RSA key with the CRT values. [dP] and [dQ] are derived from d, p and q.
final class SshRsaPrivateKey extends SshPrivateKey {
  SshRsaPrivateKey({
    required BigInt n,
    required BigInt e,
    required BigInt d,
    required BigInt p,
    required BigInt q,
    required BigInt iqmp,
    String comment = '',
    int minimumRsaBits = sshRsaMinModulusBits,
  }) : _n = n,
       _e = e,
       _d = d,
       _p = p,
       _q = q,
       _inverseQ = iqmp,
       _publicKey = SshPlainPublicKey.rsa(e, n, minimumBits: minimumRsaBits),
       dP = _safeMod(d, p - BigInt.one),
       dQ = _safeMod(d, q - BigInt.one),
       super(comment);

  final BigInt _n;
  final BigInt _e;
  final BigInt _d;
  final BigInt _p;
  final BigInt _q;
  final BigInt _inverseQ;
  final SshPlainPublicKey _publicKey;
  bool _wiped = false;

  /// d mod (p - 1) and d mod (q - 1), for the CRT signing path.
  final BigInt dP;
  final BigInt dQ;

  BigInt get n {
    _checkNotWiped();
    return _n;
  }

  BigInt get e {
    _checkNotWiped();
    return _e;
  }

  BigInt get d {
    _checkNotWiped();
    return _d;
  }

  BigInt get p {
    _checkNotWiped();
    return _p;
  }

  BigInt get q {
    _checkNotWiped();
    return _q;
  }

  /// q^-1 mod p.
  BigInt get iqmp {
    _checkNotWiped();
    return _inverseQ;
  }

  @override
  SshPlainPublicKey get publicKey => _publicKey;

  @override
  bool get isWiped => _wiped;

  /// Checks the key: p and q are distinct and greater than 1, n == p*q, e*d == 1 modulo (p-1) and modulo (q-1)
  /// (which is the same as modulo lcm(p-1, q-1)), and iqmp*q == 1 modulo p. Throws [SshKeyException] on failure.
  void validate() {
    _checkNotWiped();
    final one = BigInt.one;
    if (_p <= one || _q <= one || _p == _q) throw const SshKeyException('RSA primes are not valid');
    if (_p * _q != _n) throw const SshKeyException('RSA modulus is not the product of the primes');
    if ((_e * _d) % (_p - one) != one || (_e * _d) % (_q - one) != one) {
      throw const SshKeyException('RSA exponents are not inverse');
    }
    if ((_inverseQ * _q) % _p != one) throw const SshKeyException('RSA iqmp is not the inverse of q modulo p');
  }

  @override
  void wipe() {
    // A BigInt cannot be zeroed in Dart; the key is marked wiped so no further use is possible.
    _wiped = true;
  }

  void _checkNotWiped() {
    if (_wiped) throw StateError('key has been wiped');
  }
}

Uint8List _copyOfLength(Uint8List bytes, int length, String what) {
  if (bytes.length != length) throw SshWireException('$what is not $length bytes');
  return Uint8List.fromList(bytes);
}

BigInt _safeMod(BigInt value, BigInt modulus) {
  if (modulus <= BigInt.zero) throw const SshKeyException('RSA prime is not valid');
  return value % modulus;
}
