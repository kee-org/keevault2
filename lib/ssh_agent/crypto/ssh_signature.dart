import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart' show KeyPairType, SimplePublicKey, Signature;
import 'package:cryptography/dart.dart' show DartEd25519;
import 'package:keevault/ssh_agent/crypto/bytes.dart';
import 'package:keevault/ssh_agent/crypto/rsa_pkcs1_v15.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signer.dart';
import 'package:keevault/ssh_agent/keys/key_type.dart';
import 'package:keevault/ssh_agent/keys/public_key.dart';
import 'package:keevault/ssh_agent/protocol/ssh_wire.dart';
import 'package:pointycastle/export.dart' as pc;

/// An SSH signature blob: `string algorithm name, string signature bytes`.
final class SshSignatureBlob {
  const SshSignatureBlob(this.algorithm, this.signature);

  /// The algorithm name as it appears on the wire (`ssh-ed25519`, `ecdsa-sha2-nistp256`, `ssh-rsa`, `rsa-sha2-256`, ...).
  final String algorithm;

  /// The raw signature bytes. For ECDSA these are `mpint r, mpint s`.
  final Uint8List signature;

  /// Encodes the blob.
  Uint8List toBytes() => encodeSshSignatureBlob(algorithm, signature);
}

/// Encodes `string algorithm, string signature`.
Uint8List encodeSshSignatureBlob(String algorithm, Uint8List signature) {
  final writer = SshWriter()
    ..writeStringUtf8(algorithm)
    ..writeString(signature);
  return writer.toBytes();
}

/// Decodes an SSH signature blob. Throws [SshWireException] for anything malformed.
SshSignatureBlob decodeSshSignatureBlob(Uint8List blob) {
  final reader = SshReader(blob);
  final algorithm = reader.readStringUtf8();
  final signature = Uint8List.fromList(reader.readString());
  reader.expectEnd();
  return SshSignatureBlob(algorithm, signature);
}

/// The RSA hash the SIGN_REQUEST flags ask for. Mirrors OpenSSH's `agent_decode_alg` (ssh-agent.c): SHA-256 is tested
/// first, so when both bits are set `rsa-sha2-256` wins. No bit selects `ssh-rsa` (SHA-1).
SshRsaHash sshRsaHashForFlags(int flags) {
  checkSshSignFlags(flags);
  if ((flags & sshSignFlagRsaSha256) != 0) return SshRsaHash.sha256;
  if ((flags & sshSignFlagRsaSha512) != 0) return SshRsaHash.sha512;
  return SshRsaHash.sha1;
}

/// The signature algorithm name the agent puts in the blob for [key] and [flags].
///
/// RSA follows [sshRsaHashForFlags]. Ed25519 and ECDSA always use their plain key type name: OpenSSH ignores the RSA
/// bits for them (`agent_decode_alg` returns NULL for other key types). A certificate never changes the name, because
/// OpenSSH's signing functions write `sshkey_ssh_name_plain` (ssh-ecdsa.c, ssh-ed25519.c) or the hash name from
/// `rsa_hash_alg_ident` (ssh-rsa.c), and the `-cert-v01@openssh.com` names are only inputs there.
String signatureAlgorithmFor(SshPlainPublicKey key, int flags) {
  checkSshSignFlags(flags);
  if (key.type == SshKeyType.rsa) return sshRsaHashForFlags(flags).wireName;
  return key.type.wireName;
}

/// Verifies an SSH signature blob over [data] with the public key blob [publicKeyBlob].
///
/// [publicKeyBlob] may be a plain key or a certificate; a certificate verifies with the key it certifies. The algorithm
/// in the signature must match the key type, except that an RSA key accepts `ssh-rsa`, `rsa-sha2-256` and
/// `rsa-sha2-512`. RSA is checked by recomputing the whole EMSA-PKCS1-v1_5 encoding and comparing every byte.
///
/// Malformed input of any kind (bad keys, truncated or trailing bytes, unknown algorithms) returns `false`; this never
/// throws. Ed25519 is asynchronous in `package:cryptography`, so the result is a [Future].
Future<bool> verifySshSignature(Uint8List publicKeyBlob, Uint8List data, Uint8List signatureBlob) async {
  try {
    final key = SshPublicKey.parseBlob(publicKeyBlob).plainKey;
    final sig = decodeSshSignatureBlob(signatureBlob);
    switch (key.type) {
      case SshKeyType.ed25519:
        if (sig.algorithm != SshKeyType.ed25519.wireName) return false;
        return await _verifyEd25519(key, data, sig.signature);
      case SshKeyType.ecdsaP256:
      case SshKeyType.ecdsaP384:
      case SshKeyType.ecdsaP521:
        if (sig.algorithm != key.type.wireName) return false;
        return _verifyEcdsa(key, data, sig.signature);
      case SshKeyType.rsa:
        final hash = _rsaHashForWireName(sig.algorithm);
        if (hash == null) return false;
        return _verifyRsa(key, hash, data, sig.signature);
      default:
        return false;
    }
  } catch (_) {
    // Every failure above means the signature does not verify. The cause is not reported, so nothing about the input
    // leaks through the result.
    return false;
  }
}

SshRsaHash? _rsaHashForWireName(String name) => switch (name) {
  'ssh-rsa' => SshRsaHash.sha1,
  'rsa-sha2-256' => SshRsaHash.sha256,
  'rsa-sha2-512' => SshRsaHash.sha512,
  _ => null,
};

Future<bool> _verifyEd25519(SshPlainPublicKey key, Uint8List data, Uint8List signature) async {
  final publicKey = SimplePublicKey(key.ed25519Key!, type: KeyPairType.ed25519);
  return DartEd25519().verify(data, signature: Signature(signature, publicKey: publicKey));
}

bool _verifyEcdsa(SshPlainPublicKey key, Uint8List data, Uint8List signature) {
  final curve = key.curve!;
  final reader = SshReader(signature);
  final r = reader.readMpint(unsigned: true);
  final s = reader.readMpint(unsigned: true);
  reader.expectEnd();
  final domain = pc.ECDomainParameters(curve.domainName);
  final q = domain.curve.createPoint(key.ecdsaX!, key.ecdsaY!);
  final verifier = pc.ECDSASigner(_ecdsaDigest(curve))..init(false, pc.PublicKeyParameter(pc.ECPublicKey(q, domain)));
  return verifier.verifySignature(data, pc.ECSignature(r, s));
}

bool _verifyRsa(SshPlainPublicKey key, SshRsaHash hash, Uint8List data, Uint8List signature) {
  final n = key.rsaModulus!;
  final e = key.rsaExponent!;
  final k = rsaModulusBytes(n);
  if (signature.length != k) return false;
  final s = bigIntFromBigEndian(signature);
  if (s >= n) return false;
  final recovered = bigIntToBigEndian(s.modPow(e, n), k);
  final expected = emsaPkcs1v15Encode(hash, data, k);
  for (var i = 0; i < k; i++) {
    if (recovered[i] != expected[i]) return false;
  }
  return true;
}

/// The hash ECDSA uses for [curve] (OpenSSH `sshkey_ec_nid_to_hash_alg`): 256 with SHA-256, 384 with SHA-384, 521
/// with SHA-512. Each call returns a new digest object, since signers and HMACs keep their own state.
pc.Digest _ecdsaDigest(SshEcdsaCurve curve) => switch (curve) {
  SshEcdsaCurve.nistp256 => pc.SHA256Digest(),
  SshEcdsaCurve.nistp384 => pc.SHA384Digest(),
  SshEcdsaCurve.nistp521 => pc.SHA512Digest(),
};

/// An SSHSIG signature (PROTOCOL.sshsig) as parsed from its armored form.
final class SshSig {
  const SshSig({
    required this.publicKeyBlob,
    required this.namespace,
    required this.reserved,
    required this.hashAlgorithm,
    required this.signatureBlob,
  });

  /// The signer's public key blob.
  final Uint8List publicKeyBlob;
  final String namespace;
  final Uint8List reserved;

  /// `sha256` or `sha512` for a file signed by `ssh-keygen -Y sign`.
  final String hashAlgorithm;

  /// The SSH signature blob over the SSHSIG signed data.
  final Uint8List signatureBlob;
}

const String _sshSigBegin = '-----BEGIN SSH SIGNATURE-----';
const String _sshSigEnd = '-----END SSH SIGNATURE-----';

/// Parses an armored SSHSIG (`-----BEGIN SSH SIGNATURE-----`). Throws [SshWireException] for anything malformed.
SshSig parseSshSig(String armored) {
  final lines = armored.split(RegExp(r'\r?\n')).map((l) => l.trim()).toList();
  final begin = lines.indexOf(_sshSigBegin);
  final end = lines.indexOf(_sshSigEnd);
  if (begin < 0 || end <= begin || lines.lastIndexOf(_sshSigBegin) != begin) {
    throw const SshWireException('SSHSIG armor is missing or malformed');
  }
  final Uint8List blob;
  try {
    blob = base64.decode(lines.sublist(begin + 1, end).where((l) => l.isNotEmpty).join());
  } on FormatException {
    throw const SshWireException('SSHSIG body is not base64');
  }
  final reader = SshReader(blob);
  final magic = reader.readBytes(6);
  if (String.fromCharCodes(magic) != 'SSHSIG') throw const SshWireException('SSHSIG magic is wrong');
  if (reader.readUint32() != 1) throw const SshWireException('SSHSIG version is not 1');
  final publicKey = Uint8List.fromList(reader.readString());
  final namespace = reader.readStringUtf8();
  final reserved = Uint8List.fromList(reader.readString());
  final hashAlgorithm = reader.readStringUtf8();
  final signature = Uint8List.fromList(reader.readString());
  reader.expectEnd();
  return SshSig(
    publicKeyBlob: publicKey,
    namespace: namespace,
    reserved: reserved,
    hashAlgorithm: hashAlgorithm,
    signatureBlob: signature,
  );
}

/// The data an SSHSIG signature covers: `"SSHSIG" || string namespace || string reserved || string hash_algorithm ||
/// string H(message)`.
Uint8List sshSigSignedData({
  required String namespace,
  required Uint8List reserved,
  required String hashAlgorithm,
  required Uint8List messageDigest,
}) {
  final writer = SshWriter()
    ..writeRaw(utf8.encode('SSHSIG'))
    ..writeStringUtf8(namespace)
    ..writeString(reserved)
    ..writeStringUtf8(hashAlgorithm)
    ..writeString(messageDigest);
  return writer.toBytes();
}

/// Verifies [sig] over [message] for [namespace] with the public key [publicKeyBlob]. The key in the SSHSIG must be
/// exactly [publicKeyBlob], and only `sha256` and `sha512` message hashes are accepted.
Future<bool> verifySshSig({
  required SshSig sig,
  required Uint8List publicKeyBlob,
  required String namespace,
  required Uint8List message,
}) async {
  if (sig.namespace != namespace) return false;
  if (!bytesEqual(sig.publicKeyBlob, publicKeyBlob)) return false;
  final Uint8List digest;
  switch (sig.hashAlgorithm) {
    case 'sha256':
      digest = Uint8List.fromList(crypto.sha256.convert(message).bytes);
    case 'sha512':
      digest = Uint8List.fromList(crypto.sha512.convert(message).bytes);
    default:
      return false;
  }
  final signed = sshSigSignedData(
    namespace: sig.namespace,
    reserved: sig.reserved,
    hashAlgorithm: sig.hashAlgorithm,
    messageDigest: digest,
  );
  return verifySshSignature(publicKeyBlob, signed, sig.signatureBlob);
}
