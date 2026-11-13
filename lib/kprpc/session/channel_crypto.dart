import 'dart:convert';
import 'dart:typed_data';

import 'package:convert/convert.dart' show hex;
import 'package:crypto/crypto.dart' as crypto;
import 'package:keevault/kprpc/session/constant_time.dart';
import 'package:keevault/kprpc/session/srp_server.dart' show RandomBytes, secureRandomBytes;
import 'package:pointycastle/api.dart';
import 'package:pointycastle/block/aes.dart';
import 'package:pointycastle/block/modes/cbc.dart';
import 'package:pointycastle/padded_block_cipher/padded_block_cipher_impl.dart';
import 'package:pointycastle/paddings/pkcs7.dart';

/// The `{message, iv, hmac}` container of a `jsonrpc` message. All three fields are standard base64 with padding. `iv`
/// is the raw IV, not hex (`KeePassRPCClientConnection.Encrypt` and `Decrypt`, `kprpcClient.ts:1011-1012`).
final class KprpcEncryptedContainer {
  const KprpcEncryptedContainer({required this.message, required this.iv, required this.hmac});

  final String message;
  final String iv;
  final String hmac;

  Map<String, String> toJson() => {'message': message, 'iv': iv, 'hmac': hmac};

  /// Reads a container from decoded JSON. Returns null if the value is not an object with three string members.
  static KprpcEncryptedContainer? fromJson(Object? json) {
    if (json is! Map) return null;
    final message = json['message'];
    final iv = json['iv'];
    final hmac = json['hmac'];
    if (message is! String || iv is! String || hmac is! String) return null;
    return KprpcEncryptedContainer(message: message, iv: iv, hmac: hmac);
  }
}

/// KeePassRPC's message encryption, as in `KeePassRPCClientConnection.Encrypt` and `Decrypt`.
///
/// * AES-256-CBC with PKCS#7 padding. The key is the 32 raw bytes of the session key K (hex decoded). The IV is 16
///   random bytes, one per message. The plaintext is the UTF-8 bytes of the JSON text.
/// * The "HMAC" is not an HMAC. It is `SHA-1(SHA-1(rawK) || ciphertext || iv)` over raw bytes, sent as base64. The
///   KeePassRPC and extension code both compute it this way, so it is replicated here exactly.
/// * [decrypt] checks the MAC in constant time before it touches the ciphertext (MAC then decrypt), so a forged
///   message gets no padding oracle.
final class KprpcChannelCrypto {
  KprpcChannelCrypto({required String keyHex, RandomBytes? random})
    : _key = _decodeKey(keyHex),
      _random = random ?? secureRandomBytes {
    _hmacKey = Uint8List.fromList(crypto.sha1.convert(_key).bytes);
  }

  static const int _blockSize = 16;

  final Uint8List _key;
  late final Uint8List _hmacKey;
  final RandomBytes _random;

  /// Encrypts [plaintext] with a fresh random IV. Throws [ArgumentError] for an empty string: KeePassRPC never sends
  /// one (`Encrypt` returns null for it).
  KprpcEncryptedContainer encrypt(String plaintext) {
    if (plaintext.isEmpty) throw ArgumentError.value(plaintext, 'plaintext', 'must not be empty');
    final iv = _random(_blockSize);
    if (iv.length != _blockSize) throw StateError('IV source returned ${iv.length} bytes');
    final cipher = _cipher(forEncryption: true, iv: iv);
    final ciphertext = cipher.process(Uint8List.fromList(utf8.encode(plaintext)));
    return KprpcEncryptedContainer(
      message: base64.encode(ciphertext),
      iv: base64.encode(iv),
      hmac: base64.encode(_mac(ciphertext, iv)),
    );
  }

  /// Decrypts [container]. Returns null when a field is missing or not base64, the IV is not 16 bytes, the ciphertext
  /// is not a whole number of blocks, the MAC does not match, the padding is invalid, or the plaintext is not UTF-8.
  /// The caller drops the message in each case. Nothing is logged here, because the input may be sensitive.
  String? decrypt(KprpcEncryptedContainer container) {
    final ciphertext = _decodeBase64(container.message);
    final iv = _decodeBase64(container.iv);
    final mac = _decodeBase64(container.hmac);
    if (ciphertext == null || iv == null || mac == null) return null;
    if (iv.length != _blockSize || ciphertext.isEmpty || ciphertext.length % _blockSize != 0) return null;

    if (!constantTimeEquals(_mac(ciphertext, iv), mac)) return null;

    final Uint8List plaintext;
    try {
      plaintext = _cipher(forEncryption: false, iv: iv).process(ciphertext);
    } on ArgumentError {
      return null; // invalid PKCS#7 padding
    } on Exception {
      return null;
    }
    try {
      return utf8.decode(plaintext);
    } on FormatException {
      return null;
    }
  }

  /// SHA-1(SHA-1(rawK) || ciphertext || iv), raw bytes (the `HmacKey` and `ourHmac` values of
  /// `KeePassRPCClientConnection.Encrypt` and `Decrypt`).
  Uint8List _mac(Uint8List ciphertext, Uint8List iv) {
    final input = Uint8List(_hmacKey.length + ciphertext.length + iv.length)
      ..setRange(0, _hmacKey.length, _hmacKey)
      ..setRange(_hmacKey.length, _hmacKey.length + ciphertext.length, ciphertext)
      ..setRange(_hmacKey.length + ciphertext.length, _hmacKey.length + ciphertext.length + iv.length, iv);
    return Uint8List.fromList(crypto.sha1.convert(input).bytes);
  }

  PaddedBlockCipher _cipher({required bool forEncryption, required Uint8List iv}) {
    final cipher = PaddedBlockCipherImpl(PKCS7Padding(), CBCBlockCipher(AESEngine()));
    cipher.init(
      forEncryption,
      PaddedBlockCipherParameters<ParametersWithIV<KeyParameter>, Null>(ParametersWithIV(KeyParameter(_key), iv), null),
    );
    return cipher;
  }

  static Uint8List _decodeKey(String keyHex) {
    if (keyHex.length != 64 || !RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(keyHex)) {
      throw ArgumentError.value('<redacted>', 'keyHex', 'must be 64 hex characters');
    }
    return Uint8List.fromList(hex.decode(keyHex));
  }

  static Uint8List? _decodeBase64(String text) {
    if (text.isEmpty) return null;
    try {
      return Uint8List.fromList(base64.decode(text));
    } on FormatException {
      return null;
    }
  }
}
