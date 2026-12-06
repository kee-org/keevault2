// PKCS#8 private keys (RFC 5958): `-----BEGIN PRIVATE KEY-----` and `-----BEGIN ENCRYPTED PRIVATE KEY-----` with PBES2
// (RFC 8018): PBKDF2 (HMAC-SHA1, SHA-256 or SHA-512) and AES-128/192/256-CBC.
//
// Algorithms: rsaEncryption (PKCS#1 inside), id-ecPublicKey with a named curve (SEC1 inside, P-256/384/521), and
// Ed25519 (RFC 8410: the private key is an OCTET STRING holding the 32-byte seed). Ed25519 keys always come back as
// [KeyFileDeferred], because the public key is derived from the seed with the async pure-Dart implementation.
//
// Web-safe: no dart:io.

import 'dart:convert';
import 'dart:typed_data';

import 'package:keevault/ssh_agent/keys/der.dart';
import 'package:keevault/ssh_agent/keys/key_file_step.dart';
import 'package:keevault/ssh_agent/keys/kdf_limits.dart';
import 'package:keevault/ssh_agent/keys/pem_key.dart';
import 'package:keevault/ssh_agent/keys/private_key.dart';
import 'package:keevault/ssh_agent/protocol/ssh_wire.dart' show SshWireException;
import 'package:pointycastle/export.dart' as pc;

const String _oidRsa = '1.2.840.113549.1.1.1';
const String _oidEcPublicKey = '1.2.840.10045.2.1';
const String _oidEd25519 = '1.3.101.112';
const String _oidPbes2 = '1.2.840.113549.1.5.13';
const String _oidPbkdf2 = '1.2.840.113549.1.5.12';
const String _oidHmacSha1 = '1.2.840.113549.2.7';
const String _oidHmacSha256 = '1.2.840.113549.2.9';
const String _oidHmacSha512 = '1.2.840.113549.2.11';

/// AES-CBC encryption schemes in PBES2, by OID, with the key length in bytes.
const Map<String, int> _aesCbcKeyLengths = {
  '2.16.840.1.101.3.4.1.2': 16, // aes128-CBC
  '2.16.840.1.101.3.4.1.22': 24, // aes192-CBC
  '2.16.840.1.101.3.4.1.42': 32, // aes256-CBC
};

/// Parses an unencrypted PKCS#8 `PRIVATE KEY` file.
KeyFileStep parsePkcs8PrivateKey(Uint8List fileBytes) {
  final block = readPemBlock(fileBytes);
  if (block.label != 'PRIVATE KEY') throw const KeyFileException(KeyFileFailure.invalid, 'not a PKCS#8 key');
  return parsePkcs8Der(block.body, encrypted: false);
}

/// Parses a PKCS#8 `ENCRYPTED PRIVATE KEY` file (PBES2). Throws [KeyFileException]: needsPassphrase without a
/// passphrase; wrongPassphrase when the padding or the decrypted structure does not check out; invalid otherwise.
KeyFileStep parseEncryptedPkcs8PrivateKey(Uint8List fileBytes, {String? passphrase}) {
  final block = readPemBlock(fileBytes);
  if (block.label != 'ENCRYPTED PRIVATE KEY') {
    throw const KeyFileException(KeyFileFailure.invalid, 'not an encrypted PKCS#8 key');
  }
  final _Pbes2 scheme;
  final Uint8List encryptedData;
  try {
    final top = DerReader(block.body);
    final seq = top.sequence();
    top.expectEnd();
    final algorithm = seq.sequence();
    scheme = _readPbes2(algorithm);
    algorithm.expectEnd();
    encryptedData = seq.octetString();
    seq.expectEnd();
  } on DerException catch (error) {
    throw KeyFileException(KeyFileFailure.invalid, error.message);
  }

  if (passphrase == null || passphrase.isEmpty) {
    throw const KeyFileException(KeyFileFailure.needsPassphrase, 'the key is encrypted');
  }
  if (encryptedData.isEmpty || encryptedData.length % 16 != 0) {
    throw const KeyFileException(KeyFileFailure.invalid, 'encrypted data is not a whole number of blocks');
  }
  final password = Uint8List.fromList(utf8.encode(passphrase));
  final key = _pbkdf2(password, scheme);
  wipeBytes(password);
  final Uint8List plain;
  try {
    final iv = scheme.iv;
    plain = cbcDecryptPkcs7(pc.AESEngine(), key, iv, encryptedData);
  } finally {
    wipeBytes(key);
  }
  try {
    return parsePkcs8Der(plain, encrypted: true);
  } finally {
    wipeBytes(plain);
  }
}

/// Reads a DER PrivateKeyInfo. With [encrypted] true, a DER failure means the passphrase was wrong (the content was
/// decrypted and does not parse).
KeyFileStep parsePkcs8Der(Uint8List der, {required bool encrypted}) {
  try {
    final top = DerReader(der);
    final seq = top.sequence();
    top.expectEnd();
    final version = seq.smallInteger();
    if (version != 0 && version != 1) throw const DerException('unknown PKCS#8 version');
    final algorithm = seq.sequence();
    final oid = algorithm.oid();
    final KeyFileStep step;
    switch (oid) {
      case _oidRsa:
        if (!algorithm.isAtEnd) algorithm.nullValue();
        algorithm.expectEnd();
        final inner = seq.octetString();
        _skipTrailing(seq);
        final key = parseRsaPrivateKeyDer(inner);
        step = KeyFileReady(key, encrypted: encrypted);
      case _oidEcPublicKey:
        final curveOid = algorithm.oid();
        algorithm.expectEnd();
        final curve = curveForOid(curveOid);
        if (curve == null) throw const KeyFileException(KeyFileFailure.invalid, 'EC curve is not supported');
        final inner = seq.octetString();
        _skipTrailing(seq);
        final key = parseSec1PrivateKeyDer(inner, expectedCurve: curve);
        step = KeyFileReady(key, encrypted: encrypted);
      case _oidEd25519:
        if (!algorithm.isAtEnd) throw const DerException('Ed25519 parameters must be absent');
        final wrapped = seq.octetString();
        final filePublic = _readOptionalPublic(seq);
        seq.expectEnd();
        final inner = DerReader(wrapped);
        final seed = inner.octetString();
        inner.expectEnd();
        if (seed.length != 32) throw const DerException('Ed25519 seed is not 32 bytes');
        step = KeyFileDeferred(encrypted: encrypted, run: () => finishEd25519(seed, filePublic, ''));
      default:
        throw const KeyFileException(KeyFileFailure.invalid, 'PKCS#8 algorithm is not supported');
    }
    return step;
  } on DerException catch (error) {
    throw KeyFileException(encrypted ? KeyFileFailure.wrongPassphrase : KeyFileFailure.invalid, error.message);
  } on SshKeyException catch (error) {
    throw KeyFileException(KeyFileFailure.invalid, error.message);
  } on SshWireException catch (error) {
    throw KeyFileException(KeyFileFailure.invalid, error.message);
  }
}

/// Skips the optional `[0] attributes` element.
void _skipOptional(DerReader seq) {
  if (seq.peekTag(derContextTag(0))) seq.readElement();
}

/// Skips optional attributes and a public key that RSA and EC keys do not need, then checks that nothing else follows.
void _skipTrailing(DerReader seq) {
  _skipOptional(seq);
  if (seq.peekTag(derContextTag(1, constructed: false))) seq.readElement();
  seq.expectEnd();
}

/// Reads the optional `[1] publicKey` of an Ed25519 PKCS#8 key (an IMPLICIT BIT STRING: the context tag replaces the
/// BIT STRING tag, so the contents are the unused-bits byte and the 32 key bytes), if present.
Uint8List? _readOptionalPublic(DerReader seq) {
  _skipOptional(seq);
  if (!seq.peekTag(derContextTag(1, constructed: false))) return null;
  final contents = seq.readElement().value;
  if (contents.length != 33 || contents[0] != 0) throw const DerException('Ed25519 public key is not 32 bytes');
  return Uint8List.fromList(Uint8List.sublistView(contents, 1));
}

/// The PBES2 parameters that Kee Vault reads.
final class _Pbes2 {
  const _Pbes2({
    required this.salt,
    required this.iterations,
    required this.digest,
    required this.keyLength,
    required this.iv,
  });

  final Uint8List salt;
  final int iterations;
  final _Digest digest;
  final int keyLength;
  final Uint8List iv;
}

enum _Digest { sha1, sha256, sha512 }

/// Reads the AlgorithmIdentifier parameters of PBES2 (RFC 8018 A.4). Structural problems are DER errors (invalid);
/// the caps on iteration count are checked here, before any work.
_Pbes2 _readPbes2(DerReader algorithm) {
  final oid = algorithm.oid();
  if (oid != _oidPbes2) throw const KeyFileException(KeyFileFailure.invalid, 'encryption scheme is not PBES2');
  final params = algorithm.sequence();
  algorithm.expectEnd();

  final kdf = params.sequence();
  if (kdf.oid() != _oidPbkdf2) throw const KeyFileException(KeyFileFailure.invalid, 'key derivation is not PBKDF2');
  final kdfParams = kdf.sequence();
  final salt = kdfParams.octetString();
  final iterations = kdfParams.smallInteger();
  int? keyLength;
  if (kdfParams.peekTag(derInteger)) keyLength = kdfParams.smallInteger();
  var digest = _Digest.sha1;
  if (kdfParams.peekTag(derSequence)) {
    final prf = kdfParams.sequence();
    final prfOid = prf.oid();
    if (!prf.isAtEnd) prf.nullValue();
    prf.expectEnd();
    digest = switch (prfOid) {
      _oidHmacSha1 => _Digest.sha1,
      _oidHmacSha256 => _Digest.sha256,
      _oidHmacSha512 => _Digest.sha512,
      _ => throw const KeyFileException(KeyFileFailure.invalid, 'PBKDF2 pseudo-random function is not supported'),
    };
  }
  kdfParams.expectEnd();
  kdf.expectEnd();

  final cipher = params.sequence();
  final cipherOid = cipher.oid();
  final keyBytes = _aesCbcKeyLengths[cipherOid];
  if (keyBytes == null) throw const KeyFileException(KeyFileFailure.invalid, 'cipher is not AES-CBC');
  final iv = cipher.octetString();
  cipher.expectEnd();
  params.expectEnd();

  if (salt.isEmpty) throw const KeyFileException(KeyFileFailure.invalid, 'PBKDF2 salt is empty');
  if (iterations < 1 || iterations > sshPbkdf2MaxIterations) {
    throw const KeyFileException(KeyFileFailure.invalid, 'PBKDF2 iteration count is out of range');
  }
  if (keyLength != null && keyLength != keyBytes) {
    throw const KeyFileException(KeyFileFailure.invalid, 'PBKDF2 key length does not match the cipher');
  }
  if (iv.length != 16) throw const KeyFileException(KeyFileFailure.invalid, 'CBC IV is not 16 bytes');
  return _Pbes2(salt: salt, iterations: iterations, digest: digest, keyLength: keyBytes, iv: iv);
}

Uint8List _pbkdf2(Uint8List password, _Pbes2 scheme) {
  final pc.Digest hash = switch (scheme.digest) {
    _Digest.sha1 => pc.SHA1Digest(),
    _Digest.sha256 => pc.SHA256Digest(),
    _Digest.sha512 => pc.SHA512Digest(),
  };
  final mac = pc.HMac(hash, hash.byteLength);
  final derivator = pc.PBKDF2KeyDerivator(mac)
    ..init(pc.Pbkdf2Parameters(scheme.salt, scheme.iterations, scheme.keyLength));
  final out = Uint8List(scheme.keyLength);
  derivator.deriveKey(password, 0, out, 0);
  return out;
}
