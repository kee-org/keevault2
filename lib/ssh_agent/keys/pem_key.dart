// Legacy PEM private keys: `-----BEGIN RSA PRIVATE KEY-----` (PKCS#1, RFC 8017 A.1.2) and `-----BEGIN EC PRIVATE KEY-----`
// (SEC1, RFC 5915), unencrypted or with the OpenSSL `Proc-Type: 4,ENCRYPTED` / `DEK-Info` header.
//
// The encryption is OpenSSL's: the key is EVP_BytesToKey(MD5, passphrase, salt = first 8 bytes of the IV, count 1),
// and the body is CBC with PKCS#7 padding. There is no MAC, so a padding error or a DER failure after decryption
// means the passphrase is wrong (documented in the report of stage 1E).
//
// The shared helpers here (PEM armour, CBC with PKCS#7, the curve OIDs, PKCS#1 and SEC1 parsing) are used by
// pkcs8_key.dart too. Web-safe: no dart:io.

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:keevault/ssh_agent/keys/der.dart';
import 'package:keevault/ssh_agent/keys/key_file_step.dart';
import 'package:keevault/ssh_agent/keys/private_key.dart';
import 'package:keevault/ssh_agent/keys/public_key.dart';
import 'package:keevault/ssh_agent/protocol/ssh_wire.dart' show bigIntFromBytes;
import 'package:pointycastle/export.dart' as pc;

/// A PEM block: its label, its headers and the decoded body.
final class PemBlock {
  const PemBlock(this.label, this.headers, this.body);

  final String label;
  final Map<String, String> headers;
  final Uint8List body;
}

/// Reads the single PEM block in [fileBytes]. Lines may end in LF or CRLF. Headers are `Name: value` lines before the
/// first blank line. Anything after the END line is ignored, as OpenSSH does. Throws [KeyFileException] (invalid).
PemBlock readPemBlock(Uint8List fileBytes) {
  // latin1 maps every byte to one character, so junk fails the base64 check instead of throwing here.
  final lines = latin1.decode(fileBytes).split('\n').map((line) => line.trimRight()).toList();
  var start = 0;
  while (start < lines.length && !lines[start].startsWith('-----BEGIN ')) {
    start++;
  }
  if (start == lines.length) throw _invalid('no PEM block found');
  final beginLine = lines[start];
  if (!beginLine.endsWith('-----')) throw _invalid('malformed PEM begin line');
  final label = beginLine.substring('-----BEGIN '.length, beginLine.length - 5);
  final endLine = '-----END $label-----';

  var end = start + 1;
  while (end < lines.length && lines[end] != endLine) {
    end++;
  }
  if (end == lines.length) throw _invalid('PEM end line is missing');

  final headers = <String, String>{};
  final body = StringBuffer();
  var inHeaders = true;
  for (var i = start + 1; i < end; i++) {
    final line = lines[i];
    if (inHeaders) {
      if (line.isEmpty) {
        inHeaders = false;
        continue;
      }
      final colon = line.indexOf(':');
      if (colon > 0) {
        final name = line.substring(0, colon);
        if (headers.containsKey(name)) throw _invalid('duplicate PEM header');
        headers[name] = line.substring(colon + 1).trim();
        continue;
      }
      inHeaders = false;
    }
    if (line.isEmpty) continue;
    body.write(line.trim());
  }
  try {
    return PemBlock(label, headers, base64.decode(body.toString()));
  } on FormatException {
    throw _invalid('the PEM body is not valid base64');
  }
}

/// The OpenSSL cipher names allowed in a legacy PEM `DEK-Info` header, with key and IV lengths in bytes.
final class LegacyPemCipher {
  const LegacyPemCipher(this.keyLength, this.ivLength, this.aes);

  final int keyLength;
  final int ivLength;

  /// True for AES, false for DES-EDE3.
  final bool aes;

  static LegacyPemCipher? byName(String name) => switch (name) {
    'AES-128-CBC' => const LegacyPemCipher(16, 16, true),
    'AES-192-CBC' => const LegacyPemCipher(24, 16, true),
    'AES-256-CBC' => const LegacyPemCipher(32, 16, true),
    'DES-EDE3-CBC' => const LegacyPemCipher(24, 8, false),
    _ => null,
  };
}

/// OpenSSL's EVP_BytesToKey with MD5, one iteration: D_1 = MD5(pass || salt), D_i = MD5(D_{i-1} || pass || salt).
Uint8List evpBytesToKeyMd5(Uint8List password, Uint8List salt, int length) {
  final out = BytesBuilder();
  var previous = Uint8List(0);
  while (out.length < length) {
    final input = Uint8List(previous.length + password.length + salt.length)
      ..setRange(0, previous.length, previous)
      ..setRange(previous.length, previous.length + password.length, password)
      ..setRange(previous.length + password.length, previous.length + password.length + salt.length, salt);
    final digest = Uint8List.fromList(crypto.md5.convert(input).bytes);
    wipeBytes(input);
    wipeBytes(previous);
    previous = digest;
    out.add(digest);
  }
  final bytes = Uint8List.fromList(out.toBytes().sublist(0, length));
  wipeBytes(previous);
  return bytes;
}

/// Decrypts a CBC body with [engine] (AES or DES-EDE) and removes PKCS#7 padding. The body must be a whole number of
/// blocks. Padding that does not check out throws [KeyFileException] with [KeyFileFailure.wrongPassphrase]: the caller
/// only decrypts when a passphrase was given, so bad padding means that passphrase is wrong.
Uint8List cbcDecryptPkcs7(pc.BlockCipher engine, Uint8List key, Uint8List iv, Uint8List body) {
  final block = engine.blockSize;
  if (body.isEmpty || body.length % block != 0) throw _invalid('encrypted data is not a whole number of blocks');
  final cbc = pc.CBCBlockCipher(engine)..init(false, pc.ParametersWithIV(pc.KeyParameter(key), iv));
  final out = Uint8List(body.length);
  for (var offset = 0; offset < body.length; offset += block) {
    cbc.processBlock(body, offset, out, offset);
  }
  final padCount = out[out.length - 1];
  var padOk = padCount >= 1 && padCount <= block && padCount <= out.length;
  if (padOk) {
    for (var i = out.length - padCount; i < out.length; i++) {
      if (out[i] != padCount) padOk = false;
    }
  }
  if (!padOk) {
    wipeBytes(out);
    throw const KeyFileException(KeyFileFailure.wrongPassphrase, 'bad padding after decryption');
  }
  final plain = Uint8List.fromList(Uint8List.sublistView(out, 0, out.length - padCount));
  wipeBytes(out);
  return plain;
}

/// Decrypts a CBC body without removing padding (PPK files pad with random bytes and keep them in the MAC).
Uint8List cbcDecryptRaw(pc.BlockCipher engine, Uint8List key, Uint8List iv, Uint8List body) {
  final block = engine.blockSize;
  if (body.isEmpty || body.length % block != 0) throw _invalid('encrypted data is not a whole number of blocks');
  final cbc = pc.CBCBlockCipher(engine)..init(false, pc.ParametersWithIV(pc.KeyParameter(key), iv));
  final out = Uint8List(body.length);
  for (var offset = 0; offset < body.length; offset += block) {
    cbc.processBlock(body, offset, out, offset);
  }
  return out;
}

/// The curves for the ECDSA private keys (named curve OIDs, RFC 5480).
SshEcdsaCurve? curveForOid(String oid) => switch (oid) {
  '1.2.840.10045.3.1.7' => SshEcdsaCurve.nistp256,
  '1.3.132.0.34' => SshEcdsaCurve.nistp384,
  '1.3.132.0.35' => SshEcdsaCurve.nistp521,
  _ => null,
};

/// Reads a PKCS#1 RSAPrivateKey (two-prime, version 0). The public exponent and modulus come with it; the CRT
/// values dp and dq are checked against d. Throws [DerException] for DER problems and [SshKeyException] for an
/// inconsistent key. Stage 1E: used by PEM and PKCS#8.
SshRsaPrivateKey parseRsaPrivateKeyDer(Uint8List der, {String comment = ''}) {
  final top = DerReader(der);
  final seq = top.sequence();
  top.expectEnd();
  if (seq.smallInteger() != 0) throw const SshKeyException('RSA private key is not a two-prime key');
  final n = seq.integer();
  final e = seq.integer();
  final d = seq.integer();
  final p = seq.integer();
  final q = seq.integer();
  final dp = seq.integer();
  final dq = seq.integer();
  final qinv = seq.integer();
  seq.expectEnd();
  final key = SshRsaPrivateKey(n: n, e: e, d: d, p: p, q: q, iqmp: qinv, comment: comment);
  key.validate();
  if (dp != key.dP || dq != key.dQ) throw const SshKeyException('RSA CRT exponents do not match d');
  return key;
}

/// Reads a SEC1 ECPrivateKey (RFC 5915). The curve comes from the parameters inside the structure, or from
/// [expectedCurve] (PKCS#8 names the curve in its algorithm identifier). A missing public key is derived as d*G.
/// Throws [DerException] for DER problems and [SshKeyException] for a bad scalar or point.
SshEcdsaPrivateKey parseSec1PrivateKeyDer(Uint8List der, {SshEcdsaCurve? expectedCurve, String comment = ''}) {
  final top = DerReader(der);
  final seq = top.sequence();
  top.expectEnd();
  if (seq.smallInteger() != 1) throw const SshKeyException('EC private key has an unknown version');
  final scalarBytes = seq.octetString();

  SshEcdsaCurve? curve;
  if (seq.peekTag(derContextTag(0))) {
    final params = DerReader(seq.readElement().value);
    final oid = params.oid();
    params.expectEnd();
    curve = curveForOid(oid);
    if (curve == null) throw const SshKeyException('EC curve is not supported');
  }
  Uint8List? point;
  if (seq.peekTag(derContextTag(1))) {
    final bits = DerReader(seq.readElement().value);
    point = bits.bitString();
    bits.expectEnd();
  }
  seq.expectEnd();

  if (curve == null) {
    curve = expectedCurve;
  } else if (expectedCurve != null && curve != expectedCurve) {
    throw const SshKeyException('EC curve does not match the PKCS#8 algorithm');
  }
  if (curve == null) throw const SshKeyException('EC curve is missing');

  final d = bigIntFromBytes(scalarBytes);
  final domain = pc.ECDomainParameters(curve.domainName);
  if (d <= BigInt.zero || d >= domain.n) throw const SshKeyException('ecdsa private scalar is out of range');
  final publicPoint = point ?? _encodeUncompressed(curve, domain.G * d);
  final key = SshEcdsaPrivateKey(curve: curve, d: d, publicPoint: publicPoint, comment: comment);
  key.validate();
  return key;
}

Uint8List _encodeUncompressed(SshEcdsaCurve curve, pc.ECPoint? point) {
  if (point == null || point.isInfinity) throw const SshKeyException('ecdsa scalar gives the point at infinity');
  final size = curve.coordinateBytes;
  final x = point.x!.toBigInteger()!;
  final y = point.y!.toBigInteger()!;
  final out = Uint8List(1 + 2 * size)..[0] = 0x04;
  for (var i = 0; i < size; i++) {
    out[size - i] = ((x >> (8 * i)) & BigInt.from(0xff)).toInt();
    out[1 + 2 * size - 1 - i] = ((y >> (8 * i)) & BigInt.from(0xff)).toInt();
  }
  return out;
}

/// Parses a legacy PEM private key file (`RSA PRIVATE KEY` or `EC PRIVATE KEY`).
///
/// Returns [KeyFileReady]. Throws [KeyFileException]: invalid for a malformed file, needsPassphrase for an encrypted
/// file without a passphrase, wrongPassphrase when the padding or the DER structure does not check out after
/// decryption.
KeyFileStep parseLegacyPemPrivateKey(Uint8List fileBytes, {String? passphrase}) {
  final block = readPemBlock(fileBytes);
  final isRsa = block.label == 'RSA PRIVATE KEY';
  if (!isRsa && block.label != 'EC PRIVATE KEY') throw _invalid('not a legacy RSA or EC private key');

  final procType = block.headers['Proc-Type'];
  final dekInfo = block.headers['DEK-Info'];
  final encrypted = procType != null;
  if (encrypted != (dekInfo != null) || block.headers.keys.any((k) => k != 'Proc-Type' && k != 'DEK-Info')) {
    throw _invalid('unexpected PEM headers');
  }

  var der = block.body;
  if (encrypted) {
    if (procType != '4,ENCRYPTED') throw _invalid('unsupported PEM Proc-Type');
    final parts = dekInfo!.split(',');
    if (parts.length != 2) throw _invalid('malformed DEK-Info');
    final cipher = LegacyPemCipher.byName(parts[0]);
    if (cipher == null) throw _invalid('unsupported PEM cipher');
    final iv = _hexDecode(parts[1]);
    if (iv == null || iv.length != cipher.ivLength) throw _invalid('DEK-Info IV has the wrong length');
    if (passphrase == null || passphrase.isEmpty) {
      throw const KeyFileException(KeyFileFailure.needsPassphrase, 'the key is encrypted');
    }
    final password = Uint8List.fromList(utf8.encode(passphrase));
    final key = evpBytesToKeyMd5(password, Uint8List.sublistView(iv, 0, 8), cipher.keyLength);
    wipeBytes(password);
    final engine = cipher.aes ? pc.AESEngine() : pc.DESedeEngine();
    try {
      der = cbcDecryptPkcs7(engine, key, iv, der);
    } finally {
      wipeBytes(key);
    }
  }

  try {
    final key = isRsa ? parseRsaPrivateKeyDer(der) : parseSec1PrivateKeyDer(der);
    return KeyFileReady(key, encrypted: encrypted);
  } on DerException catch (error) {
    // After decryption a DER failure means the passphrase was wrong; without encryption it is a bad file.
    throw KeyFileException(encrypted ? KeyFileFailure.wrongPassphrase : KeyFileFailure.invalid, error.message);
  }
}

Uint8List? _hexDecode(String text) {
  if (text.length.isOdd) return null;
  final out = Uint8List(text.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    final value = int.tryParse(text.substring(2 * i, 2 * i + 2), radix: 16);
    if (value == null) return null;
    out[i] = value;
  }
  return out;
}

KeyFileException _invalid(String message) => KeyFileException(KeyFileFailure.invalid, message);
