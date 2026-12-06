import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;

/// The three RSA signature hashes an SSH agent offers. Used by the signer and by the verifier.
enum SshRsaHash {
  sha1('ssh-rsa', [0x30, 0x21, 0x30, 0x09, 0x06, 0x05, 0x2b, 0x0e, 0x03, 0x02, 0x1a, 0x05, 0x00, 0x04, 0x14]),
  sha256('rsa-sha2-256', [
    0x30,
    0x31,
    0x30,
    0x0d,
    0x06,
    0x09,
    0x60,
    0x86,
    0x48,
    0x01,
    0x65,
    0x03,
    0x04,
    0x02,
    0x01,
    0x05,
    0x00,
    0x04,
    0x20,
  ]),
  sha512('rsa-sha2-512', [
    0x30,
    0x51,
    0x30,
    0x0d,
    0x06,
    0x09,
    0x60,
    0x86,
    0x48,
    0x01,
    0x65,
    0x03,
    0x04,
    0x02,
    0x03,
    0x05,
    0x00,
    0x04,
    0x40,
  ]);

  const SshRsaHash(this.wireName, this._digestInfoPrefix);

  /// The algorithm name in an SSH signature blob.
  final String wireName;

  /// DER DigestInfo prefix (RFC 8017 section 9.2 note 1) for this hash, without the digest.
  final List<int> _digestInfoPrefix;

  /// The hash of [message].
  Uint8List digest(Uint8List message) => switch (this) {
    SshRsaHash.sha1 => Uint8List.fromList(crypto.sha1.convert(message).bytes),
    SshRsaHash.sha256 => Uint8List.fromList(crypto.sha256.convert(message).bytes),
    SshRsaHash.sha512 => Uint8List.fromList(crypto.sha512.convert(message).bytes),
  };

  /// Length of the digest in bytes.
  int get digestLength => switch (this) {
    SshRsaHash.sha1 => 20,
    SshRsaHash.sha256 => 32,
    SshRsaHash.sha512 => 64,
  };
}

/// EMSA-PKCS1-v1_5 encoding (RFC 8017 section 9.2) of [message] for a modulus of [modulusBytes] bytes:
/// `00 01 FF..FF 00 || DigestInfo || H(message)`. Throws [ArgumentError] when the modulus is too small for the hash.
Uint8List emsaPkcs1v15Encode(SshRsaHash hash, Uint8List message, int modulusBytes) {
  final prefix = hash._digestInfoPrefix;
  final tLength = prefix.length + hash.digestLength;
  if (modulusBytes < tLength + 11) {
    throw ArgumentError.value(modulusBytes, 'modulusBytes', 'too small for the digest');
  }
  final encoded = Uint8List(modulusBytes);
  encoded[1] = 0x01;
  final paddingEnd = modulusBytes - tLength - 1;
  encoded.fillRange(2, paddingEnd, 0xFF);
  encoded[paddingEnd] = 0x00;
  encoded.setRange(paddingEnd + 1, paddingEnd + 1 + prefix.length, prefix);
  encoded.setRange(modulusBytes - hash.digestLength, modulusBytes, hash.digest(message));
  return encoded;
}

/// Big-endian unsigned integer from [bytes].
BigInt bigIntFromBigEndian(List<int> bytes) {
  var result = BigInt.zero;
  for (final b in bytes) {
    result = (result << 8) | BigInt.from(b);
  }
  return result;
}

/// [value] as exactly [length] big-endian bytes. Throws [ArgumentError] when it does not fit.
Uint8List bigIntToBigEndian(BigInt value, int length) {
  if (value.isNegative || value.bitLength > length * 8) {
    throw ArgumentError.value(length, 'length', 'value does not fit');
  }
  final bytes = Uint8List(length);
  var remaining = value;
  final byteMask = BigInt.from(0xFF);
  for (var i = length - 1; i >= 0; i--) {
    bytes[i] = (remaining & byteMask).toInt();
    remaining = remaining >> 8;
  }
  return bytes;
}

/// Length of the RSA modulus [n] in bytes.
int rsaModulusBytes(BigInt n) => (n.bitLength + 7) ~/ 8;
