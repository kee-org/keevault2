// OpenSSH `openssh-key-v1` private key files: the format `ssh-keygen` writes by default (PROTOCOL.key and
// sshkey.c `sshkey_parse_private2` / `private2_decrypt` / `sshkey_private_to_blob2`).
//
// Reading supports the ciphers `none`, `aes256-ctr`, `aes256-cbc`, `aes256-gcm@openssh.com` and
// `chacha20-poly1305@openssh.com`, with the `bcrypt` KDF (or `none` with cipher `none`). The two AEAD ciphers carry a
// 16-byte tag after the length-prefixed encrypted block, and it is checked before any decrypted byte is used.
// Writing produces `none`, or `bcrypt` with `aes256-ctr`: the one encrypted profile the other clients read.
//
// Web-safe: no dart:io. Errors are thrown as [OpenSshKeyException], [SshWireException], [SshKeyException] or
// [SshUnsupportedKeyTypeException]; key_file.dart turns them into results.

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:keevault/kprpc/session/constant_time.dart';
import 'package:keevault/ssh_agent/keys/bcrypt_pbkdf.dart';
import 'package:keevault/ssh_agent/keys/key_type.dart';
import 'package:keevault/ssh_agent/keys/kdf_limits.dart';
import 'package:keevault/ssh_agent/keys/private_key.dart';
import 'package:keevault/ssh_agent/keys/public_key.dart';
import 'package:keevault/ssh_agent/protocol/ssh_wire.dart';
import 'package:pointycastle/export.dart' as pc;

const String _pemBegin = '-----BEGIN OPENSSH PRIVATE KEY-----';
const String _pemEnd = '-----END OPENSSH PRIVATE KEY-----';
const int _pemLineLength = 70;
const int _saltLength = 16;

/// `openssh-key-v1` followed by a NUL byte.
final Uint8List _authMagic = Uint8List.fromList([...utf8.encode('openssh-key-v1'), 0]);

/// Why an OpenSSH key file could not be read.
enum OpenSshFailure {
  /// The file is malformed, or its contents are not a usable key.
  invalid,

  /// The file is encrypted and no passphrase was given.
  needsPassphrase,

  /// The file is encrypted and the passphrase does not open it (check ints or AEAD tag mismatch).
  wrongPassphrase,
}

/// Thrown by [parseOpenSshPrivateKey]. The message never contains key material.
class OpenSshKeyException implements Exception {
  const OpenSshKeyException(this.failure, this.message);

  final OpenSshFailure failure;
  final String message;

  @override
  String toString() => 'OpenSshKeyException(${failure.name}): $message';
}

/// The result of reading an OpenSSH key file.
final class OpenSshKeyFile {
  const OpenSshKeyFile({required this.key, required this.encrypted});

  /// The private key. The caller owns it and should [SshPrivateKey.wipe] it when done.
  final SshPrivateKey key;

  /// Whether the file was encrypted (any KDF other than `none`).
  final bool encrypted;
}

enum _CipherKind { none, aesCtr, aesCbc, aesGcm, chachaPoly }

class _CipherSpec {
  const _CipherSpec(this.name, this.kind, this.blockSize, this.keyLength, this.ivLength, this.authLength);

  final String name;
  final _CipherKind kind;
  final int blockSize;
  final int keyLength;
  final int ivLength;
  final int authLength;
}

const Map<String, _CipherSpec> _ciphers = {
  'none': _CipherSpec('none', _CipherKind.none, 8, 0, 0, 0),
  'aes256-ctr': _CipherSpec('aes256-ctr', _CipherKind.aesCtr, 16, 32, 16, 0),
  'aes256-cbc': _CipherSpec('aes256-cbc', _CipherKind.aesCbc, 16, 32, 16, 0),
  'aes256-gcm@openssh.com': _CipherSpec('aes256-gcm@openssh.com', _CipherKind.aesGcm, 16, 32, 12, 16),
  // OpenSSH's chacha20-poly1305 takes a 64-byte key and no IV (cipher.c: ivlen is the block size, the key is 2x32).
  'chacha20-poly1305@openssh.com': _CipherSpec('chacha20-poly1305@openssh.com', _CipherKind.chachaPoly, 8, 64, 0, 16),
};

/// Reads an `openssh-key-v1` file (PEM armour around the binary format).
///
/// [passphrase] is the UTF-8 passphrase; null or empty means none. Throws [OpenSshKeyException] (invalid,
/// needsPassphrase or wrongPassphrase), [SshUnsupportedKeyTypeException] for a DSA or FIDO key, and [SshWireException]
/// or [SshKeyException] for malformed contents.
OpenSshKeyFile parseOpenSshPrivateKey(Uint8List fileBytes, {String? passphrase}) {
  final blob = _decodeArmour(fileBytes);
  final reader = SshReader(blob);

  final magic = reader.readBytes(_authMagic.length);
  if (!_sameBytes(magic, _authMagic)) throw _invalid('not an openssh-key-v1 file');
  final cipherName = reader.readStringUtf8();
  final kdfName = reader.readStringUtf8();
  final kdfOptions = Uint8List.fromList(reader.readString());
  final keyCount = reader.readUint32();
  if (keyCount != 1) throw _invalid('the file must hold exactly one key');

  // The public key is in the clear. An unsupported type is reported here, before any passphrase is asked for.
  final headerBlob = Uint8List.fromList(reader.readString());
  final headerKey = SshPublicKey.parseBlob(headerBlob);
  if (headerKey is! SshPlainPublicKey) throw _invalid('a certificate is not a private key');

  final encryptedLength = reader.readUint32();
  final encrypted = Uint8List.fromList(reader.readBytes(encryptedLength));

  if (kdfName != 'none' && kdfName != 'bcrypt') throw _invalid('unsupported key derivation');
  final cipher = _ciphers[cipherName];
  if (cipher == null) throw _invalid('unsupported cipher');
  if (kdfName == 'none' && cipherName != 'none') throw _invalid('a cipher needs a key derivation');
  final tag = Uint8List.fromList(reader.readBytes(cipher.authLength));
  reader.expectEnd();

  final isEncrypted = kdfName != 'none';
  if (isEncrypted && (passphrase == null || passphrase.isEmpty)) {
    throw const OpenSshKeyException(OpenSshFailure.needsPassphrase, 'the key is encrypted');
  }
  if (encrypted.isEmpty || encrypted.length < cipher.blockSize || encrypted.length % cipher.blockSize != 0) {
    throw _invalid('encrypted block is not a multiple of the cipher block size');
  }

  var keyMaterial = Uint8List(0);
  try {
    if (kdfName == 'bcrypt') {
      final options = SshReader(kdfOptions);
      final salt = Uint8List.fromList(options.readString());
      final rounds = options.readUint32();
      options.expectEnd();
      // Refused before bcrypt runs: an attacker-chosen round count is the cost of opening the file.
      if (!isAcceptableBcryptRounds(rounds)) throw _invalid('bcrypt rounds are out of range');
      if (salt.isEmpty) throw _invalid('bcrypt salt is empty');
      keyMaterial = bcryptPbkdf(
        Uint8List.fromList(utf8.encode(passphrase!)),
        salt,
        cipher.keyLength + cipher.ivLength,
        rounds,
      );
    }

    final plain = _decrypt(cipher, keyMaterial, encrypted, tag);
    try {
      return _readPrivateSection(plain, headerKey, isEncrypted: isEncrypted);
    } finally {
      plain.fillRange(0, plain.length, 0);
    }
  } finally {
    keyMaterial.fillRange(0, keyMaterial.length, 0);
  }
}

/// Decrypts the private section. For the AEAD ciphers the tag is checked first, and nothing is returned unless it
/// matches. Returns a fresh buffer the caller must zero.
Uint8List _decrypt(_CipherSpec cipher, Uint8List keyMaterial, Uint8List encrypted, Uint8List tag) {
  switch (cipher.kind) {
    case _CipherKind.none:
      return Uint8List.fromList(encrypted);
    case _CipherKind.aesCtr:
      return _decryptCtr(keyMaterial, encrypted);
    case _CipherKind.aesCbc:
      return _decryptCbc(keyMaterial, encrypted);
    case _CipherKind.aesGcm:
      return _decryptGcm(keyMaterial, encrypted, tag);
    case _CipherKind.chachaPoly:
      return _decryptChaChaPoly(keyMaterial, encrypted, tag);
  }
}

Uint8List _decryptCtr(Uint8List keyMaterial, Uint8List encrypted) {
  final key = Uint8List.sublistView(keyMaterial, 0, 32);
  final iv = Uint8List.sublistView(keyMaterial, 32, 48);
  final ctr = pc.CTRStreamCipher(pc.AESEngine())..init(true, pc.ParametersWithIV(pc.KeyParameter(key), iv));
  final out = Uint8List(encrypted.length);
  ctr.processBytes(encrypted, 0, encrypted.length, out, 0);
  return out;
}

Uint8List _decryptCbc(Uint8List keyMaterial, Uint8List encrypted) {
  final key = Uint8List.sublistView(keyMaterial, 0, 32);
  final iv = Uint8List.sublistView(keyMaterial, 32, 48);
  final cbc = pc.CBCBlockCipher(pc.AESEngine())..init(false, pc.ParametersWithIV(pc.KeyParameter(key), iv));
  final out = Uint8List(encrypted.length);
  for (var offset = 0; offset < encrypted.length; offset += 16) {
    cbc.processBlock(encrypted, offset, out, offset);
  }
  return out;
}

/// AES-256-GCM with an empty AAD. The tag is verified by doFinal; output is only returned after that succeeds.
Uint8List _decryptGcm(Uint8List keyMaterial, Uint8List encrypted, Uint8List tag) {
  final key = Uint8List.sublistView(keyMaterial, 0, 32);
  final iv = Uint8List.sublistView(keyMaterial, 32, 44);
  final gcm = pc.GCMBlockCipher(pc.AESEngine())
    ..init(false, pc.AEADParameters(pc.KeyParameter(key), 128, iv, Uint8List(0)));
  final input = Uint8List(encrypted.length + tag.length)
    ..setRange(0, encrypted.length, encrypted)
    ..setRange(encrypted.length, encrypted.length + tag.length, tag);
  final out = Uint8List(input.length);
  try {
    var written = gcm.processBytes(input, 0, input.length, out, 0);
    written += gcm.doFinal(out, written);
    return Uint8List.fromList(Uint8List.sublistView(out, 0, written));
  } on pc.InvalidCipherTextException {
    throw const OpenSshKeyException(OpenSshFailure.wrongPassphrase, 'authentication tag does not match');
  } finally {
    out.fillRange(0, out.length, 0);
  }
}

/// OpenSSH's chacha20-poly1305@openssh.com for a key file (cipher-chachapoly.c, `chachapoly_crypt` with aadlen 0
/// and sequence number 0). The 64-byte key is two halves: the first 32 bytes (the "main" key) make the Poly1305 key
/// and the payload key; the last 32 bytes (the "header" key) only encrypt packet lengths and are not used here.
/// The Poly1305 key is the first 32 bytes of ChaCha20 block 0; the payload is ChaCha20 from block 1; the tag is
/// Poly1305 over the ciphertext.
Uint8List _decryptChaChaPoly(Uint8List keyMaterial, Uint8List encrypted, Uint8List tag) {
  final mainKey = Uint8List.fromList(Uint8List.sublistView(keyMaterial, 0, 32));
  final zeroNonce = Uint8List(8);
  try {
    final block0 = pc.ChaCha20Engine()..init(true, pc.ParametersWithIV(pc.KeyParameter(mainKey), zeroNonce));
    final keyBlock = Uint8List(64);
    block0.processBytes(Uint8List(64), 0, 64, keyBlock, 0);
    final polyKey = Uint8List.fromList(keyBlock.sublist(0, 32));
    keyBlock.fillRange(0, keyBlock.length, 0);

    final mac = pc.Poly1305()..init(pc.KeyParameter(polyKey));
    mac.update(encrypted, 0, encrypted.length);
    final expectedTag = Uint8List(16);
    mac.doFinal(expectedTag, 0);
    polyKey.fillRange(0, polyKey.length, 0);
    // The check is on the tag before anything is decrypted.
    if (!constantTimeEquals(expectedTag, tag)) {
      throw const OpenSshKeyException(OpenSshFailure.wrongPassphrase, 'authentication tag does not match');
    }

    final payload = pc.ChaCha20Engine()..init(true, pc.ParametersWithIV(pc.KeyParameter(mainKey), zeroNonce));
    // Skip block 0 so the payload starts at block 1.
    payload.processBytes(Uint8List(64), 0, 64, Uint8List(64), 0);
    final out = Uint8List(encrypted.length);
    payload.processBytes(encrypted, 0, encrypted.length, out, 0);
    return out;
  } finally {
    mainKey.fillRange(0, mainKey.length, 0);
  }
}

typedef _KeyBuilder = SshPrivateKey Function(String comment);

/// Reads the check ints, the private key and its comment from the decrypted section, checks the padding and the
/// public key against the header.
OpenSshKeyFile _readPrivateSection(Uint8List plain, SshPlainPublicKey headerKey, {required bool isEncrypted}) {
  final reader = SshReader(plain);
  final check1 = reader.readBytes(4);
  final check2 = reader.readBytes(4);
  if (!constantTimeEquals(check1, check2)) {
    throw isEncrypted
        ? const OpenSshKeyException(OpenSshFailure.wrongPassphrase, 'check bytes do not match')
        : _invalid('check bytes do not match');
  }

  final typeName = reader.readStringUtf8();
  if (typeName != headerKey.type.wireName) {
    final known = SshKeyType.fromWireName(typeName);
    if (known != null && !known.supported) throw SshUnsupportedKeyTypeException(typeName);
    throw _invalid('the private key type does not match the public key');
  }

  final builder = switch (headerKey.type) {
    SshKeyType.ed25519 => _readEd25519(reader),
    SshKeyType.ecdsaP256 || SshKeyType.ecdsaP384 || SshKeyType.ecdsaP521 => _readEcdsa(reader, headerKey.type),
    SshKeyType.rsa => _readRsa(reader),
    _ => throw SshUnsupportedKeyTypeException(typeName),
  };

  final comment = utf8.decode(reader.readString(), allowMalformed: true);

  var padIndex = 0;
  while (!reader.isAtEnd) {
    padIndex++;
    if (reader.readByte() != (padIndex & 0xff)) throw _invalid('bad padding after the private key');
  }

  final key = builder(comment);
  if (!constantTimeEquals(key.publicKey.blob, headerKey.blob)) {
    throw _invalid('the private key does not match the public key in the file');
  }
  if (key is SshEcdsaPrivateKey) key.validate();
  if (key is SshRsaPrivateKey) key.validate();
  return OpenSshKeyFile(key: key, encrypted: isEncrypted);
}

_KeyBuilder _readEd25519(SshReader reader) {
  final publicKey = Uint8List.fromList(reader.readString());
  final privateBlock = Uint8List.fromList(reader.readString());
  if (publicKey.length != 32) throw _invalid('ed25519 public key is not 32 bytes');
  if (privateBlock.length != 64) throw _invalid('ed25519 private key is not 64 bytes');
  if (!constantTimeEquals(Uint8List.sublistView(privateBlock, 32), publicKey)) {
    throw _invalid('ed25519 private key does not contain its public key');
  }
  final seed = Uint8List.fromList(Uint8List.sublistView(privateBlock, 0, 32));
  privateBlock.fillRange(0, privateBlock.length, 0);
  return (comment) => SshEd25519PrivateKey(seed: seed, publicKey: publicKey, comment: comment);
}

_KeyBuilder _readEcdsa(SshReader reader, SshKeyType type) {
  final curve = SshEcdsaCurve.forKeyType(type);
  if (reader.readStringUtf8() != curve.curveName) throw _invalid('ecdsa curve does not match the key type');
  final point = Uint8List.fromList(reader.readString());
  final scalar = reader.readMpint(unsigned: true);
  return (comment) => SshEcdsaPrivateKey(curve: curve, d: scalar, publicPoint: point, comment: comment);
}

_KeyBuilder _readRsa(SshReader reader) {
  final n = reader.readMpint(unsigned: true);
  final e = reader.readMpint(unsigned: true);
  final d = reader.readMpint(unsigned: true);
  final iqmp = reader.readMpint(unsigned: true);
  final p = reader.readMpint(unsigned: true);
  final q = reader.readMpint(unsigned: true);
  return (comment) => SshRsaPrivateKey(n: n, e: e, d: d, p: p, q: q, iqmp: iqmp, comment: comment);
}

/// Writes a private key as an `openssh-key-v1` file, PEM-armoured. Without a passphrase the file is unencrypted; with
/// one it uses bcrypt ([rounds] rounds, a random 16-byte salt) and `aes256-ctr`. Random salt and check ints come from
/// [random] (a secure generator by default).
Uint8List writeOpenSshPrivateKey(
  SshPrivateKey key, {
  String? passphrase,
  int rounds = sshBcryptDefaultRounds,
  Random? random,
}) {
  final encrypt = passphrase != null && passphrase.isNotEmpty;
  if (encrypt && !isAcceptableBcryptRounds(rounds)) {
    throw ArgumentError.value(rounds, 'rounds', 'out of range');
  }
  final rng = random ?? Random.secure();
  final cipher = encrypt ? _ciphers['aes256-ctr']! : _ciphers['none']!;
  final publicBlob = key.publicKey.blob;

  final section = SshWriter();
  final check = rng.nextInt(0x100000000);
  section
    ..writeUint32(check)
    ..writeUint32(check)
    ..writeStringUtf8(key.type.wireName);
  _writeFields(section, key);
  section.writeString(utf8.encode(key.comment));
  final unpadded = section.toBytes();
  final padCount = (cipher.blockSize - unpadded.length % cipher.blockSize) % cipher.blockSize;
  final plain = Uint8List(unpadded.length + padCount)..setRange(0, unpadded.length, unpadded);
  for (var i = 0; i < padCount; i++) {
    plain[unpadded.length + i] = (i + 1) & 0xff;
  }

  String kdfName;
  Uint8List kdfOptions;
  Uint8List body;
  if (encrypt) {
    final salt = Uint8List.fromList(List<int>.generate(_saltLength, (_) => rng.nextInt(256)));
    final keyMaterial = bcryptPbkdf(
      Uint8List.fromList(utf8.encode(passphrase)),
      salt,
      cipher.keyLength + cipher.ivLength,
      rounds,
    );
    final ctr = pc.CTRStreamCipher(pc.AESEngine())
      ..init(
        true,
        pc.ParametersWithIV(
          pc.KeyParameter(Uint8List.sublistView(keyMaterial, 0, 32)),
          Uint8List.sublistView(keyMaterial, 32, 48),
        ),
      );
    body = Uint8List(plain.length);
    ctr.processBytes(plain, 0, plain.length, body, 0);
    plain.fillRange(0, plain.length, 0);
    keyMaterial.fillRange(0, keyMaterial.length, 0);
    kdfName = 'bcrypt';
    kdfOptions =
        (SshWriter()
              ..writeString(salt)
              ..writeUint32(rounds))
            .toBytes();
  } else {
    body = plain;
    kdfName = 'none';
    kdfOptions = Uint8List(0);
  }

  final file = SshWriter()
    ..writeRaw(_authMagic)
    ..writeStringUtf8(cipher.name)
    ..writeStringUtf8(kdfName)
    ..writeString(kdfOptions)
    ..writeUint32(1)
    ..writeString(publicBlob)
    ..writeString(body);
  final encoded = base64.encode(file.toBytes());
  final lines = <String>[];
  for (var i = 0; i < encoded.length; i += _pemLineLength) {
    lines.add(encoded.substring(i, min(i + _pemLineLength, encoded.length)));
  }
  final text = '$_pemBegin\n${lines.join('\n')}\n$_pemEnd\n';
  return Uint8List.fromList(ascii.encode(text));
}

void _writeFields(SshWriter writer, SshPrivateKey key) {
  switch (key) {
    case SshEd25519PrivateKey(:final seed):
      final publicKey = key.publicKey.ed25519Key!;
      final block = Uint8List(64)
        ..setRange(0, 32, seed)
        ..setRange(32, 64, publicKey);
      writer
        ..writeString(publicKey)
        ..writeString(block);
    case SshEcdsaPrivateKey(:final curve, :final d):
      final pub = key.publicKey;
      final size = curve.coordinateBytes;
      final point = Uint8List(1 + 2 * size)
        ..[0] = 0x04
        ..setRange(1, 1 + size, _fixedLength(pub.ecdsaX!, size))
        ..setRange(1 + size, 1 + 2 * size, _fixedLength(pub.ecdsaY!, size));
      writer
        ..writeStringUtf8(curve.curveName)
        ..writeString(point)
        ..writeMpint(d);
    case SshRsaPrivateKey(:final n, :final e, :final d, :final iqmp, :final p, :final q):
      writer
        ..writeMpint(n)
        ..writeMpint(e)
        ..writeMpint(d)
        ..writeMpint(iqmp)
        ..writeMpint(p)
        ..writeMpint(q);
  }
}

Uint8List _fixedLength(BigInt value, int length) {
  final out = Uint8List(length);
  var remaining = value;
  final byteMask = BigInt.from(0xff);
  for (var i = length - 1; i >= 0; i--) {
    out[i] = (remaining & byteMask).toInt();
    remaining = remaining >> 8;
  }
  return out;
}

/// Strips the PEM armour and decodes the base64 body. Anything after the end line is ignored, as in OpenSSH.
Uint8List _decodeArmour(Uint8List fileBytes) {
  // latin1 maps every byte to one character, so non-ASCII junk fails the base64 check instead of throwing here.
  final text = latin1.decode(fileBytes);
  var start = 0;
  if (text.startsWith('ï»¿')) start = 3;
  while (start < text.length && _isWhitespace(text.codeUnitAt(start))) {
    start++;
  }
  if (!text.startsWith(_pemBegin, start)) throw _invalid('not an OpenSSH private key file');
  final bodyStart = start + _pemBegin.length;
  final bodyEnd = text.indexOf(_pemEnd, bodyStart);
  if (bodyEnd < 0) throw _invalid('the OpenSSH private key end line is missing');
  final body = StringBuffer();
  for (var i = bodyStart; i < bodyEnd; i++) {
    if (!_isWhitespace(text.codeUnitAt(i))) body.writeCharCode(text.codeUnitAt(i));
  }
  try {
    return base64.decode(body.toString());
  } on FormatException {
    throw _invalid('the key body is not valid base64');
  }
}

bool _isWhitespace(int unit) => unit == 0x20 || unit == 0x09 || unit == 0x0a || unit == 0x0d;

bool _sameBytes(List<int> a, List<int> b) => constantTimeEquals(a, b);

OpenSshKeyException _invalid(String message) => OpenSshKeyException(OpenSshFailure.invalid, message);

/// Reads only the public key that an `openssh-key-v1` file carries in its clear header, without decrypting anything.
/// It is the public key of an encrypted file too, so a key can be listed before its passphrase is known. The result is
/// not checked against the private section, which only a successful decryption can do.
///
/// Throws [OpenSshKeyException] for a file that is not an OpenSSH key, [SshWireException] for a malformed header, and
/// [SshUnsupportedKeyTypeException] for an unsupported key type. A certificate in the header is refused.
SshPlainPublicKey readOpenSshPublicKey(Uint8List fileBytes) {
  final blob = _decodeArmour(fileBytes);
  final reader = SshReader(blob);
  final magic = reader.readBytes(_authMagic.length);
  if (!_sameBytes(magic, _authMagic)) throw _invalid('not an openssh-key-v1 file');
  reader.readStringUtf8(); // cipher name
  reader.readStringUtf8(); // kdf name
  reader.readString(); // kdf options
  if (reader.readUint32() != 1) throw _invalid('the file must hold exactly one key');
  final headerBlob = Uint8List.fromList(reader.readString());
  final headerKey = SshPublicKey.parseBlob(headerBlob);
  if (headerKey is! SshPlainPublicKey) throw _invalid('a certificate is not a private key');
  return headerKey;
}
