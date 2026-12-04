import 'dart:convert';
import 'dart:typed_data';

import 'package:argon2_ffi_base/argon2_ffi_base.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:keevault/import/import_exceptions.dart';
import 'package:keevault/kdf/argon2_factory.dart';
import 'package:pointycastle/api.dart';
import 'package:pointycastle/block/aes.dart';
import 'package:pointycastle/block/modes/cbc.dart';
import 'package:pointycastle/digests/sha256.dart';
import 'package:pointycastle/key_derivators/api.dart';
import 'package:pointycastle/key_derivators/pbkdf2.dart';
import 'package:pointycastle/macs/hmac.dart';
import 'package:pointycastle/padded_block_cipher/padded_block_cipher_impl.dart';
import 'package:pointycastle/paddings/pkcs7.dart';

/// Decryption of password-protected Bitwarden JSON exports.
///
/// Nothing here logs or reports the password, keys or plaintext. Only [ImportWrongPassword] and
/// [ImportFormatException] escape [decryptBitwardenExport]; any other failure is a bug.

/// Largest iteration count accepted for either KDF. Bitwarden's own default is 600,000 for PBKDF2.
const _maxIterations = 10000000;

/// Largest Argon2 memory cost accepted, in MiB (Bitwarden's default is 64 MiB).
const _maxArgon2MemoryMiB = 2048;

/// Largest Argon2 parallelism accepted.
const _maxArgon2Parallelism = 16;

/// Argon2 version 0x13 (1.3), the only one KDBX and Bitwarden use.
const _argon2Version = 0x13;

/// Argon2 type number for Argon2id as used by KDBX (0 = Argon2d, 2 = Argon2id).
const _argon2idType = 2;

/// Length of every derived key (master, encryption and MAC keys) in bytes.
const _keyLength = 32;

/// Length of an HMAC-SHA256 tag.
const _macLength = 32;

/// Decrypts a password-protected Bitwarden export ([container] is the decoded outer JSON object) and returns the inner
/// unencrypted export JSON as text.
///
/// The password is checked by decrypting `encKeyValidation_DO_NOT_EDIT` first: a wrong password throws
/// [ImportWrongPassword]. A file that is damaged (or whose `data` does not authenticate) throws
/// [ImportFormatException]. [argon2] is used for kdfType 1 and defaults to [createArgon2]; callers that run on a
/// background isolate must pass an implementation that works there.
Future<String> decryptBitwardenExport(Map<String, dynamic> container, String password, {Argon2? argon2}) async {
  final salt = container['salt'];
  if (salt is! String) throw _malformed('salt');

  final masterKey = await bitwardenMasterKey(container, password, salt, argon2);
  final encKey = hkdfExpandSha256(masterKey, utf8.encode('enc'));
  final macKey = hkdfExpandSha256(masterKey, utf8.encode('mac'));

  final validation = _parseEncString(container['encKeyValidation_DO_NOT_EDIT']);
  if (_open(validation, encKey, macKey) == null) throw const ImportWrongPassword();

  final data = _parseEncString(container['data']);
  final plain = _open(data, encKey, macKey);
  if (plain == null) throw const ImportFormatException(ImportErrorCodes.unrecognised, detail: 'corrupt');
  try {
    return utf8.decode(plain);
  } on FormatException {
    throw const ImportFormatException(ImportErrorCodes.unrecognised, detail: 'corrupt');
  }
}

/// HKDF-Expand with SHA-256 and no extract step, as Bitwarden does: T(1) = HMAC(prk, info || 0x01), and so on.
/// Returns [length] bytes (at most 255 blocks).
Uint8List hkdfExpandSha256(List<int> prk, List<int> info, {int length = _keyLength}) {
  final out = BytesBuilder(copy: false);
  var previous = Uint8List(0);
  var counter = 1;
  while (out.length < length) {
    final input = [...previous, ...info, counter];
    previous = Uint8List.fromList(crypto.Hmac(crypto.sha256, prk).convert(input).bytes);
    out.add(previous);
    counter++;
  }
  return Uint8List.sublistView(out.takeBytes(), 0, length);
}

/// Compares two byte lists without returning early on the first difference. Lists of different lengths are not equal.
bool constantTimeEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var difference = 0;
  for (var i = 0; i < a.length; i++) {
    difference |= a[i] ^ b[i];
  }
  return difference == 0;
}

/// The master key of an export: PBKDF2-SHA256 (kdfType 0) or Argon2id (kdfType 1, with the salt replaced by its
/// SHA-256 as Bitwarden does). Visible so that the derivation can be checked against independent output. Throws
/// [ImportFormatException] for an unsupported kdf and never reports the password or the key.
Future<Uint8List> bitwardenMasterKey(
  Map<String, dynamic> container,
  String password,
  String salt,
  Argon2? argon2,
) async {
  final passwordBytes = Uint8List.fromList(utf8.encode(password));
  final iterations = _int(container['kdfIterations']);
  switch (_int(container['kdfType'])) {
    case 0:
      if (iterations == null || iterations < 1 || iterations > _maxIterations) throw _unsupportedKdf();
      final pbkdf2 = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64));
      pbkdf2.init(Pbkdf2Parameters(Uint8List.fromList(utf8.encode(salt)), iterations, _keyLength));
      final key = Uint8List(_keyLength);
      pbkdf2.deriveKey(passwordBytes, 0, key, 0);
      return key;
    case 1:
      final memoryMiB = _int(container['kdfMemory']);
      final parallelism = _int(container['kdfParallelism']);
      if (iterations == null || iterations < 1 || iterations > _maxIterations) throw _unsupportedKdf();
      if (memoryMiB == null || memoryMiB < 1 || memoryMiB > _maxArgon2MemoryMiB) throw _unsupportedKdf();
      if (parallelism == null || parallelism < 1 || parallelism > _maxArgon2Parallelism) throw _unsupportedKdf();
      final args = Argon2Arguments(
        passwordBytes,
        Uint8List.fromList(crypto.sha256.convert(utf8.encode(salt)).bytes),
        memoryMiB * 1024,
        iterations,
        _keyLength,
        parallelism,
        _argon2idType,
        _argon2Version,
      );
      return await (argon2 ?? createArgon2()).argon2Async(args);
    default:
      throw _unsupportedKdf();
  }
}

/// One `2.<iv>|<ciphertext>|<mac>` value, decoded. Only the type 2 (AES-256-CBC with HMAC-SHA256) is supported.
class _EncString {
  const _EncString(this.iv, this.ciphertext, this.mac);

  final Uint8List iv;
  final Uint8List ciphertext;
  final Uint8List mac;
}

_EncString _parseEncString(Object? value) {
  if (value is! String) throw _malformed('encstring');
  final dot = value.indexOf('.');
  if (dot < 0) throw _malformed('encstring');
  if (value.substring(0, dot) != '2') throw _malformed('encstring type');
  final parts = value.substring(dot + 1).split('|');
  if (parts.length != 3) throw _malformed('encstring');
  final iv = _base64(parts[0]);
  final ciphertext = _base64(parts[1]);
  final mac = _base64(parts[2]);
  if (iv.length != 16 || mac.length != _macLength || ciphertext.isEmpty || ciphertext.length % 16 != 0) {
    throw _malformed('encstring');
  }
  return _EncString(iv, ciphertext, mac);
}

/// Checks the MAC in constant time, then decrypts. Returns null when the MAC does not match or the padding is invalid.
Uint8List? _open(_EncString value, Uint8List encKey, Uint8List macKey) {
  final expected = crypto.Hmac(crypto.sha256, macKey).convert([...value.iv, ...value.ciphertext]).bytes;
  if (!constantTimeEquals(expected, value.mac)) return null;
  final cipher = PaddedBlockCipherImpl(PKCS7Padding(), CBCBlockCipher(AESEngine()));
  cipher.init(
    false,
    PaddedBlockCipherParameters<ParametersWithIV<KeyParameter>, Null>(
      ParametersWithIV(KeyParameter(encKey), value.iv),
      null,
    ),
  );
  try {
    return cipher.process(value.ciphertext);
  } on Exception {
    return null;
  }
}

Uint8List _base64(String text) {
  try {
    return base64.decode(text);
  } on FormatException {
    throw _malformed('base64');
  }
}

int? _int(Object? value) => value is int ? value : null;

ImportFormatException _malformed(String what) => ImportFormatException(ImportErrorCodes.unrecognised, detail: what);

ImportFormatException _unsupportedKdf() =>
    const ImportFormatException(ImportErrorCodes.unrecognised, detail: 'unsupported kdf');
