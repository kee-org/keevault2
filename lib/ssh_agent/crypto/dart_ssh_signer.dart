import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' show SimpleKeyPair;
import 'package:cryptography/dart.dart' show DartEd25519;
import 'package:keevault/ssh_agent/crypto/bytes.dart';
import 'package:keevault/ssh_agent/crypto/rsa_pkcs1_v15.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signature.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signer.dart';
import 'package:keevault/ssh_agent/keys/key_type.dart';
import 'package:keevault/ssh_agent/keys/private_key.dart';
import 'package:keevault/ssh_agent/keys/public_key.dart';
import 'package:keevault/ssh_agent/protocol/ssh_wire.dart';
import 'package:pointycastle/export.dart' as pc;

/// The signer in Dart: RSA with CRT and blinding, ECDSA with RFC 6979 nonces, Ed25519 from the seed.
///
/// It is the reference oracle for the native signer (stage 4D) and the signer for the first milestone. Keys are held
/// by handle. [release] zeroes the byte arrays the signer copied (the Ed25519 seed); BigInt values cannot be zeroed in
/// Dart, so they are dropped and left to the garbage collector. That residual is documented in the plan (D6).
final class DartSshSigner implements SshSigner {
  DartSshSigner({Random? random}) : _random = random ?? Random.secure();

  final Random _random;
  final Map<int, _LoadedKey> _keys = {};
  int _nextId = 1;

  @override
  Future<SshKeyHandle> load(SshPrivateKey key) async {
    if (key.isWiped) throw const SshSignException('key has been wiped');
    final loaded = switch (key) {
      SshEd25519PrivateKey() => await _Ed25519Key.create(key),
      SshEcdsaPrivateKey() => _EcdsaKey.create(key),
      SshRsaPrivateKey() => _RsaKey.create(key),
    };
    final id = _nextId++;
    _keys[id] = loaded;
    return SshKeyHandle(id);
  }

  @override
  Future<Uint8List> sign(SshKeyHandle handle, Uint8List data, {int flags = 0}) async {
    checkSshSignFlags(flags);
    final loaded = _keys[handle.id];
    if (loaded == null) throw const SshSignException('key handle is not loaded');
    return loaded.sign(data, flags, _random);
  }

  @override
  void release(SshKeyHandle handle) {
    _keys.remove(handle.id)?.wipe();
  }

  @override
  void releaseAll() {
    for (final loaded in _keys.values) {
      loaded.wipe();
    }
    _keys.clear();
  }
}

sealed class _LoadedKey {
  Future<Uint8List> sign(Uint8List data, int flags, Random random);

  void wipe();
}

final class _Ed25519Key extends _LoadedKey {
  _Ed25519Key(this._seed, this._keyPair);

  final Uint8List _seed;
  final SimpleKeyPair _keyPair;

  static final DartEd25519 _algorithm = DartEd25519();

  /// Derives the public key from the seed and refuses the key when it differs from the stored public key. The
  /// private key constructor does not check this pair (stage 1C).
  static Future<_Ed25519Key> create(SshEd25519PrivateKey key) async {
    final seed = Uint8List.fromList(key.seed);
    final keyPair = await _algorithm.newKeyPairFromSeed(seed);
    final derived = await keyPair.extractPublicKey();
    if (!bytesEqual(derived.bytes, key.publicKey.ed25519Key!)) {
      seed.fillRange(0, seed.length, 0);
      throw const SshSignException('ed25519 public key does not match the seed');
    }
    return _Ed25519Key(seed, keyPair);
  }

  @override
  Future<Uint8List> sign(Uint8List data, int flags, Random random) async {
    final signature = await _algorithm.sign(data, keyPair: _keyPair);
    return encodeSshSignatureBlob(SshKeyType.ed25519.wireName, Uint8List.fromList(signature.bytes));
  }

  @override
  void wipe() {
    _seed.fillRange(0, _seed.length, 0);
  }
}

final class _EcdsaKey extends _LoadedKey {
  _EcdsaKey(this._curve, this._d, this._domain);

  final SshEcdsaCurve _curve;
  final BigInt _d;
  final pc.ECDomainParameters _domain;

  /// Checks the key (scalar range and d*G equals the public point) before the signer keeps it.
  static _EcdsaKey create(SshEcdsaPrivateKey key) {
    key.validate();
    return _EcdsaKey(key.curve, key.d, pc.ECDomainParameters(key.curve.domainName));
  }

  @override
  Future<Uint8List> sign(Uint8List data, int flags, Random random) async {
    // RFC 6979: the nonce comes from HMAC over the key and the hash, so no random source is needed. The signer hashes
    // [data] itself. The s value is not normalised to low-s, as OpenSSH (ssh-ecdsa.c) does not normalise either.
    final digest = _digestFor(_curve);
    final signer = pc.ECDSASigner(digest, pc.HMac(_digestFor(_curve), _blockLengthFor(_curve)))
      ..init(true, pc.PrivateKeyParameter(pc.ECPrivateKey(_d, _domain)));
    final sig = signer.generateSignature(data) as pc.ECSignature;
    final inner = SshWriter()
      ..writeMpint(sig.r)
      ..writeMpint(sig.s);
    return encodeSshSignatureBlob(_curve.keyType.wireName, inner.toBytes());
  }

  @override
  void wipe() {
    // A BigInt cannot be zeroed in Dart. The key is dropped with the handle.
  }

  static pc.Digest _digestFor(SshEcdsaCurve curve) => switch (curve) {
    SshEcdsaCurve.nistp256 => pc.SHA256Digest(),
    SshEcdsaCurve.nistp384 => pc.SHA384Digest(),
    SshEcdsaCurve.nistp521 => pc.SHA512Digest(),
  };

  /// Block size of the HMAC for RFC 6979: 64 bytes for SHA-256, 128 for SHA-384 and SHA-512.
  static int _blockLengthFor(SshEcdsaCurve curve) => curve == SshEcdsaCurve.nistp256 ? 64 : 128;
}

final class _RsaKey extends _LoadedKey {
  _RsaKey(this._crt);

  RsaCrtKey? _crt;

  static _RsaKey create(SshRsaPrivateKey key) {
    key.validate();
    return _RsaKey(RsaCrtKey.fromKey(key));
  }

  @override
  Future<Uint8List> sign(Uint8List data, int flags, Random random) async {
    final crt = _crt;
    if (crt == null) throw const SshSignException('key handle is not loaded');
    final hash = sshRsaHashForFlags(flags);
    final k = rsaModulusBytes(crt.n);
    final encoded = emsaPkcs1v15Encode(hash, data, k);
    final s = rsaPrivateOperation(crt, bigIntFromBigEndian(encoded), _pickBlinding(crt.n, random));
    return encodeSshSignatureBlob(hash.wireName, bigIntToBigEndian(s, k));
  }

  @override
  void wipe() {
    _crt = null;
  }
}

/// The RSA values the signer needs: the public exponent, the modulus and the CRT components. Copied out of the
/// private key so that the signer does not depend on the caller's object staying usable.
final class RsaCrtKey {
  RsaCrtKey({
    required this.n,
    required this.e,
    required this.d,
    required this.p,
    required this.q,
    required this.iqmp,
    required this.dP,
    required this.dQ,
  });

  factory RsaCrtKey.fromKey(SshRsaPrivateKey key) =>
      RsaCrtKey(n: key.n, e: key.e, d: key.d, p: key.p, q: key.q, iqmp: key.iqmp, dP: key.dP, dQ: key.dQ);

  final BigInt n;
  final BigInt e;
  final BigInt d;
  final BigInt p;
  final BigInt q;

  /// q^-1 mod p.
  final BigInt iqmp;

  /// d mod (p - 1) and d mod (q - 1).
  final BigInt dP;
  final BigInt dQ;
}

/// Picks a blinding factor r with 2 <= r < n and gcd(r, n) = 1, from [random].
BigInt _pickBlinding(BigInt n, Random random) {
  final bytes = rsaModulusBytes(n) + 8;
  final range = n - BigInt.from(3);
  while (true) {
    final candidate = bigIntFromBigEndian(List<int>.generate(bytes, (_) => random.nextInt(256))) % range + BigInt.two;
    if (_gcd(candidate, n) == BigInt.one) return candidate;
  }
}

BigInt _gcd(BigInt a, BigInt b) {
  var x = a;
  var y = b;
  while (y != BigInt.zero) {
    final t = x % y;
    x = y;
    y = t;
  }
  return x;
}

/// The RSA private operation m^d mod n through the CRT, with blinding by [r] (`m' = m * r^e`, `s' = m'^d` by CRT,
/// `s = s' * r^-1`). The result is checked (`s^e mod n == m`) before it is returned, so a fault in the CRT path
/// cannot leak a signature. Exposed for tests; the signer always passes a fresh random [r].
BigInt rsaPrivateOperation(RsaCrtKey key, BigInt m, BigInt r) {
  final n = key.n;
  if (m <= BigInt.zero || m >= n) throw const SshSignException('rsa message is out of range');
  final blinded = (m * r.modPow(key.e, n)) % n;
  final m1 = blinded.modPow(key.dP, key.p);
  final m2 = blinded.modPow(key.dQ, key.q);
  final h = ((m1 - m2) * key.iqmp) % key.p;
  final sBlinded = m2 + h * key.q;
  final s = (sBlinded * r.modInverse(n)) % n;
  if (s.modPow(key.e, n) != m) throw const SshSignException('rsa signature failed the self-check');
  return s;
}
