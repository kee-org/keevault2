// PuTTY private key files (PPK), format versions 2 and 3, per PuTTY's documentation appendix C (0.83).
//
// File layout (lines, LF or CRLF): `PuTTY-User-Key-File-<2|3>: <algorithm>`, `Encryption: <aes256-cbc|none>`,
// `Comment: <text>`, `Public-Lines: n` and n base64 lines (the SSH public key blob), then for an encrypted v3 file
// `Key-Derivation: Argon2d|Argon2i|Argon2id`, `Argon2-Memory`, `Argon2-Passes`, `Argon2-Parallelism`, `Argon2-Salt`
// (hex); then `Private-Lines: m` and m base64 lines (the private blob, encrypted if the file is), and
// `Private-MAC: <hex>` (40 hex digits for v2, 64 for v3).
//
// Keys (PuTTY appendix C):
// - v2, encrypted: AES-256 key = first 32 bytes of SHA-1(uint32 0 || pass) || SHA-1(uint32 1 || pass); IV zero.
//   MAC key = SHA-1("putty-private-key-file-mac-key" || pass). Unencrypted: the passphrase is empty.
// - v3, encrypted: Argon2 (empty secret and associated data, `Argon2-Salt`, the given memory, passes and parallelism,
//   version 0x13) gives 80 bytes: AES-256 key = bytes 0..31, IV = 32..47, MAC key = 48..79. Unencrypted: no Argon2
//   and an empty MAC key.
// - MAC = HMAC-SHA-1 (v2) or HMAC-SHA-256 (v3) over the SSH strings: algorithm name, encryption name, comment, public
//   blob, and the private blob as decrypted (padding included).
//
// Private blobs: RSA: mpint d, p, q, iqmp. ECDSA: mpint d. Ed25519: a string of the 32-byte seed. The MAC is checked
// (constant time) before any field is used. A MAC failure with a passphrase is a wrong passphrase.
//
// Web-safe: no dart:io.

import 'dart:convert';
import 'dart:typed_data';

import 'package:argon2_ffi_base/argon2_ffi_base.dart' show Argon2Arguments;
import 'package:crypto/crypto.dart' as crypto;
import 'package:keevault/kdf/argon2_factory.dart';
import 'package:keevault/kprpc/session/constant_time.dart';
import 'package:keevault/ssh_agent/keys/key_file_step.dart';
import 'package:keevault/ssh_agent/keys/key_type.dart';
import 'package:keevault/ssh_agent/keys/kdf_limits.dart';
import 'package:keevault/ssh_agent/keys/pem_key.dart' show cbcDecryptRaw;
import 'package:keevault/ssh_agent/keys/private_key.dart';
import 'package:keevault/ssh_agent/keys/public_key.dart';
import 'package:keevault/ssh_agent/protocol/ssh_wire.dart';
import 'package:pointycastle/export.dart' as pc;

const String _ppkMacLabel = 'putty-private-key-file-mac-key';
const int _aesBlock = 16;
const int _argon2Output = 80;
const int _argon2Version = 0x13;

/// Parses a PuTTY PPK file. Returns [KeyFileReady] or [KeyFileDeferred] (Argon2 for encrypted v3; Ed25519 always).
///
/// Throws [KeyFileException] (invalid, needsPassphrase or wrongPassphrase) and [SshUnsupportedKeyTypeException] for a
/// DSA or other unsupported algorithm. Caps on the Argon2 parameters are checked before Argon2 runs.
KeyFileStep parsePpkPrivateKey(Uint8List fileBytes, {String? passphrase}) {
  try {
    return _parse(fileBytes, passphrase);
  } on SshWireException catch (error) {
    throw KeyFileException(KeyFileFailure.invalid, error.message);
  } on SshKeyException catch (error) {
    throw KeyFileException(KeyFileFailure.invalid, error.message);
  }
}

KeyFileStep _parse(Uint8List fileBytes, String? passphrase) {
  final lines = latin1.decode(fileBytes).split('\n').map((line) => line.replaceAll('\r', '')).toList();
  var index = 0;

  String nextLine(String what) {
    if (index >= lines.length) throw _invalid('missing $what');
    return lines[index++];
  }

  String header(String name) {
    final line = nextLine(name);
    final prefix = '$name: ';
    if (!line.startsWith(prefix)) throw _invalid('expected $name');
    return line.substring(prefix.length);
  }

  final versionMatch = RegExp(r'^PuTTY-User-Key-File-([23]): (\S+)$').firstMatch(nextLine('version line'));
  if (versionMatch == null) throw _invalid('not a PuTTY private key file');
  final version = int.parse(versionMatch.group(1)!);
  final algorithmName = versionMatch.group(2)!;
  final algorithmType = _plainTypeFor(algorithmName);

  final encryption = header('Encryption');
  if (encryption != 'aes256-cbc' && encryption != 'none') throw _invalid('unsupported PPK encryption');
  final encrypted = encryption == 'aes256-cbc';

  final commentBytes = Uint8List.fromList(latin1.encode(header('Comment')));
  final comment = utf8.decode(commentBytes, allowMalformed: true);

  final publicLines = _count(header('Public-Lines'), 'Public-Lines');
  final publicBlob = _base64Lines(lines, () => nextLine('public line'), publicLines);

  String? kdfName;
  int memory = 0;
  int passes = 0;
  int parallelism = 0;
  Uint8List salt = Uint8List(0);
  if (encrypted && version == 3) {
    kdfName = header('Key-Derivation');
    memory = _count(header('Argon2-Memory'), 'Argon2-Memory');
    passes = _count(header('Argon2-Passes'), 'Argon2-Passes');
    parallelism = _count(header('Argon2-Parallelism'), 'Argon2-Parallelism');
    salt = _hexDecode(header('Argon2-Salt'), 'Argon2-Salt');
  }

  final privateLines = _count(header('Private-Lines'), 'Private-Lines');
  final privateBlob = _base64Lines(lines, () => nextLine('private line'), privateLines);
  final mac = _hexDecode(header('Private-MAC'), 'Private-MAC');
  while (index < lines.length) {
    if (lines[index].isNotEmpty) throw _invalid('unexpected data after the MAC');
    index++;
  }

  if (version == 2 && mac.length != 20) throw _invalid('MAC is not 20 bytes');
  if (version == 3 && mac.length != 32) throw _invalid('MAC is not 32 bytes');
  if (encrypted && privateBlob.length % _aesBlock != 0) {
    throw _invalid('encrypted data is not a whole number of blocks');
  }
  if (!encrypted && privateBlob.isEmpty) throw _invalid('private blob is empty');
  if (kdfName != null && kdfName != 'Argon2d' && kdfName != 'Argon2i' && kdfName != 'Argon2id') {
    throw _invalid('unsupported PPK key derivation');
  }

  // Unsupported algorithms are reported before any passphrase is asked for.
  if (algorithmType == null) throw _invalid('unknown PPK algorithm');
  final public = SshPublicKey.parseBlob(publicBlob, comment: comment);
  if (public is! SshPlainPublicKey || public.type != algorithmType) {
    throw _invalid('the public key does not match the PPK algorithm');
  }

  if (encrypted && (passphrase == null || passphrase.isEmpty)) {
    throw const KeyFileException(KeyFileFailure.needsPassphrase, 'the key is encrypted');
  }

  final _Container container = _Container(
    version: version,
    algorithmName: algorithmName,
    encrypted: encrypted,
    comment: commentBytes,
    publicBlob: publicBlob,
    privateBlob: privateBlob,
    mac: mac,
    algorithmType: algorithmType,
    publicKey: public,
  );

  if (!encrypted) {
    return _finish(container, cipherKey: null, iv: null, macKey: version == 3 ? Uint8List(0) : _ppkMacKey(''));
  }

  final password = Uint8List.fromList(utf8.encode(passphrase!));
  if (version == 2) {
    final material = _v2KeyMaterial(password);
    final macKey = _ppkMacKey(passphrase);
    final result = _finish(
      container,
      cipherKey: Uint8List.sublistView(material, 0, 32),
      iv: Uint8List(_aesBlock),
      macKey: macKey,
    );
    wipeBytes(material);
    wipeBytes(macKey);
    wipeBytes(password);
    return result;
  }

  // v3: Argon2 is asynchronous, so the rest of the work is deferred.
  final argonType = switch (kdfName!) {
    'Argon2d' => 0,
    'Argon2i' => 1,
    _ => 2,
  };
  _checkArgon2(memory: memory, passes: passes, parallelism: parallelism, salt: salt);
  return KeyFileDeferred(
    encrypted: true,
    run: () async {
      final output = await createArgon2().argon2Async(
        Argon2Arguments(password, salt, memory, passes, _argon2Output, parallelism, argonType, _argon2Version),
      );
      try {
        if (output.length != _argon2Output) throw _invalid('Argon2 returned the wrong length');
        final step = _finish(
          container,
          cipherKey: Uint8List.sublistView(output, 0, 32),
          iv: Uint8List.sublistView(output, 32, 48),
          macKey: Uint8List.sublistView(output, 48, 80),
        );
        return switch (step) {
          KeyFileReady(:final key) => key,
          KeyFileDeferred(:final run) => await run(),
        };
      } finally {
        wipeBytes(output);
        wipeBytes(password);
      }
    },
  );
}

/// Decrypts (encrypted files), checks the MAC in constant time and reads the private fields of the key.
KeyFileStep _finish(_Container c, {required Uint8List? cipherKey, required Uint8List? iv, required Uint8List macKey}) {
  final Uint8List priv;
  if (c.encrypted) {
    priv = cbcDecryptRaw(pc.AESEngine(), cipherKey!, iv!, c.privateBlob);
  } else {
    priv = c.privateBlob;
  }

  final macInput =
      (SshWriter()
            ..writeStringUtf8(c.algorithmName)
            ..writeStringUtf8(c.encrypted ? 'aes256-cbc' : 'none')
            ..writeString(c.comment)
            ..writeString(c.publicBlob)
            ..writeString(priv))
          .toBytes();
  final Uint8List expected = c.version == 3
      ? Uint8List.fromList(crypto.Hmac(crypto.sha256, macKey).convert(macInput).bytes)
      : Uint8List.fromList(crypto.Hmac(crypto.sha1, macKey).convert(macInput).bytes);
  wipeBytes(macInput);
  if (!constantTimeEquals(expected, c.mac)) {
    wipeBytes(priv);
    throw c.encrypted
        ? const KeyFileException(KeyFileFailure.wrongPassphrase, 'the PPK MAC does not match')
        : const KeyFileException(KeyFileFailure.invalid, 'the PPK MAC does not match');
  }

  try {
    return _readPrivate(c, priv);
  } finally {
    wipeBytes(priv);
  }
}

KeyFileStep _readPrivate(_Container c, Uint8List priv) {
  final reader = SshReader(priv);
  final pub = c.publicKey as SshPlainPublicKey;
  final KeyFileStep step;
  switch (c.algorithmType!) {
    case SshKeyType.rsa:
      final d = reader.readMpint(unsigned: true);
      final p = reader.readMpint(unsigned: true);
      final q = reader.readMpint(unsigned: true);
      final iqmp = reader.readMpint(unsigned: true);
      _checkTrailing(reader, c.encrypted);
      final key = SshRsaPrivateKey(
        n: pub.rsaModulus!,
        e: pub.rsaExponent!,
        d: d,
        p: p,
        q: q,
        iqmp: iqmp,
        comment: c.commentText,
      );
      key.validate();
      step = KeyFileReady(key, encrypted: c.encrypted);
    case SshKeyType.ecdsaP256:
    case SshKeyType.ecdsaP384:
    case SshKeyType.ecdsaP521:
      final d = reader.readMpint(unsigned: true);
      _checkTrailing(reader, c.encrypted);
      final point = _ecPoint(c.publicBlob, c.algorithmType!);
      final key = SshEcdsaPrivateKey(
        curve: SshEcdsaCurve.forKeyType(c.algorithmType!),
        d: d,
        publicPoint: point,
        comment: c.commentText,
      );
      key.validate();
      step = KeyFileReady(key, encrypted: c.encrypted);
    case SshKeyType.ed25519:
      final seed = Uint8List.fromList(reader.readString());
      _checkTrailing(reader, c.encrypted);
      if (seed.length != 32) throw _invalid('ed25519 seed is not 32 bytes');
      step = KeyFileDeferred(encrypted: c.encrypted, run: () => finishEd25519(seed, pub.ed25519Key, c.commentText));
    default:
      throw SshUnsupportedKeyTypeException(c.algorithmType!.wireName);
  }
  return step;
}

void _checkTrailing(SshReader reader, bool encrypted) {
  // Encrypted private blobs are padded to the block size with random bytes; the padding is inside the MAC.
  if (reader.remaining >= _aesBlock || (!encrypted && reader.remaining != 0)) {
    throw _invalid('unexpected data after the private key');
  }
}

/// The uncompressed point of an ECDSA public blob (type, curve name, point).
Uint8List _ecPoint(Uint8List blob, SshKeyType type) {
  final reader = SshReader(blob);
  reader.readStringUtf8();
  reader.readStringUtf8();
  final point = Uint8List.fromList(reader.readString());
  reader.expectEnd();
  final curve = SshEcdsaCurve.forKeyType(type);
  if (point.length != 1 + 2 * curve.coordinateBytes || point[0] != 0x04) {
    throw _invalid('ecdsa public point is malformed');
  }
  return point;
}

/// The v2 MAC key: SHA-1 of the label and the passphrase.
Uint8List _ppkMacKey(String passphrase) {
  final input = Uint8List.fromList([...utf8.encode(_ppkMacLabel), ...utf8.encode(passphrase)]);
  final digest = Uint8List.fromList(crypto.sha1.convert(input).bytes);
  wipeBytes(input);
  return digest;
}

/// The v2 key material: SHA-1(uint32 0 || pass) || SHA-1(uint32 1 || pass). The first 32 bytes are the AES key.
Uint8List _v2KeyMaterial(Uint8List password) {
  final out = Uint8List(40);
  for (var counter = 0; counter < 2; counter++) {
    final input = Uint8List(4 + password.length)
      ..[3] = counter
      ..setRange(4, 4 + password.length, password);
    out.setRange(20 * counter, 20 * counter + 20, crypto.sha1.convert(input).bytes);
    wipeBytes(input);
  }
  return out;
}

void _checkArgon2({required int memory, required int passes, required int parallelism, required Uint8List salt}) {
  if (parallelism < 1 || parallelism > sshArgon2MaxParallelism) throw _invalid('Argon2 parallelism is out of range');
  if (passes < 1 || passes > sshArgon2MaxPasses) throw _invalid('Argon2 passes are out of range');
  if (memory < 8 * parallelism || memory > sshArgon2MaxMemoryKiB) throw _invalid('Argon2 memory is out of range');
  if (salt.isEmpty || salt.length > 256) throw _invalid('Argon2 salt length is out of range');
}

/// The plain key type for a PPK algorithm name. Unsupported known names throw [SshUnsupportedKeyTypeException].
SshKeyType? _plainTypeFor(String name) {
  final type = SshKeyType.fromWireName(name);
  if (type == null) return null;
  if (!type.supported || type.certificate) throw SshUnsupportedKeyTypeException(name);
  return type;
}

Uint8List _base64Lines(List<String> lines, String Function() next, int count) {
  final text = StringBuffer();
  for (var i = 0; i < count; i++) {
    text.write(next().trim());
  }
  try {
    return base64.decode(text.toString());
  } on FormatException {
    throw _invalid('a PPK base64 block is malformed');
  }
}

int _count(String value, String what) {
  if (!RegExp(r'^[0-9]{1,6}$').hasMatch(value)) throw _invalid('$what is not a number');
  final count = int.parse(value);
  if (count < 1 && what.endsWith('Lines')) throw _invalid('$what is zero');
  return count;
}

Uint8List _hexDecode(String text, String what) {
  if (text.length.isOdd || !RegExp(r'^[0-9a-fA-F]*$').hasMatch(text)) throw _invalid('$what is not hex');
  final out = Uint8List(text.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(text.substring(2 * i, 2 * i + 2), radix: 16);
  }
  return out;
}

KeyFileException _invalid(String message) => KeyFileException(KeyFileFailure.invalid, message);

/// The parsed PPK file, shared by the synchronous and the deferred steps.
final class _Container {
  _Container({
    required this.version,
    required this.algorithmName,
    required this.encrypted,
    required this.comment,
    required this.publicBlob,
    required this.privateBlob,
    required this.mac,
    required this.algorithmType,
    required this.publicKey,
  });

  final int version;
  final String algorithmName;
  final bool encrypted;
  final Uint8List comment;
  final Uint8List publicBlob;
  final Uint8List privateBlob;
  final Uint8List mac;
  final SshKeyType? algorithmType;
  final SshPublicKey publicKey;

  String get commentText => utf8.decode(comment, allowMalformed: true);
}
