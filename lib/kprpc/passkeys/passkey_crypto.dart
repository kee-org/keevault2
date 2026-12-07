import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/api.dart';
import 'package:pointycastle/digests/sha256.dart';
import 'package:pointycastle/ecc/api.dart';
import 'package:pointycastle/key_generators/api.dart';
import 'package:pointycastle/key_generators/ec_key_generator.dart';
import 'package:pointycastle/macs/hmac.dart';
import 'package:pointycastle/random/fortuna_random.dart';
import 'package:pointycastle/signers/ecdsa_signer.dart';

import 'cose_key.dart';
import 'pkcs8_ec.dart';

/// ES256 key generation and signing with pointycastle (plan 14.4). Port of KeePassRPC `Passkeys/BouncyCastleSigner.cs`
/// and `Passkeys/EcdsaDer` (in `PasskeyCrypto.cs`).
///
/// Keys are read and written only through [Pkcs8Ec], so pointycastle never parses key structures. Signatures are RFC 6979
/// deterministic ECDSA over SHA-256, encoded as minimal DER. There is no low-S normalisation, because the spec does not
/// ask for it and the RFC 6979 vectors must match exactly.
///
/// Web-safe: no dart:io. Nothing here logs keys, data or signatures.
class PasskeyCrypto {
  PasskeyCrypto._();

  /// Generates a P-256 key pair and returns it as a PKCS#8 PEM. The PEM is read back through [Pkcs8Ec.tryReadPem] before it
  /// is returned, so a key that does not validate is never handed out. Throws [StateError] in that case.
  static PasskeyKeyPair generateKeyPair() {
    Uint8List? seed;
    Uint8List? d;
    try {
      seed = _randomBytes(Pkcs8Ec.scalarLength);
      final random = FortunaRandom()..seed(KeyParameter(seed));
      final generator = ECKeyGenerator()..init(ParametersWithRandom(ECKeyGeneratorParameters(Pkcs8Ec.domain), random));
      final pair = generator.generateKeyPair();

      final q = pair.publicKey.Q!;
      d = Pkcs8Ec.fixed32(pair.privateKey.d!);
      final x = Pkcs8Ec.fixed32(q.x!.toBigInteger()!);
      final y = Pkcs8Ec.fixed32(q.y!.toBigInteger()!);

      final pem = Pkcs8Ec.writePkcs8Pem(d, x, y);

      // Read the new key back before it is handed out. A failure here must never store a key.
      final check = Pkcs8Ec.tryReadPem(pem);
      check?.wipe();
      if (check == null) {
        throw StateError('Generated passkey key failed validation');
      }

      return PasskeyKeyPair(x: x, y: y, privateKeyPem: pem);
    } finally {
      seed?.fillRange(0, seed.length, 0);
      d?.fillRange(0, d.length, 0);
    }
  }

  /// Signs SHA-256([data]) with the key in [privateKeyPem] using RFC 6979 deterministic ECDSA, and returns the minimal DER
  /// `SEQUENCE { INTEGER r, INTEGER s }`. Returns null for a null [data] and for any key that [Pkcs8Ec.tryReadPem] rejects.
  /// Never throws.
  static Uint8List? signSha256Der(String? privateKeyPem, Uint8List? data) {
    if (data == null) {
      return null;
    }

    P256Key? key;
    try {
      key = Pkcs8Ec.tryReadPem(privateKeyPem);
      if (key == null) {
        return null;
      }

      // The digest argument is null because the message is hashed here, and the HMac makes the nonce RFC 6979 deterministic.
      final signer = ECDSASigner(null, HMac(SHA256Digest(), 64))
        ..init(true, PrivateKeyParameter(ECPrivateKey(Pkcs8Ec.bigIntFromBytes(key.d), Pkcs8Ec.domain)));
      final signature = signer.generateSignature(_sha256(data)) as ECSignature;
      return EcdsaDer.encode(signature.r, signature.s);
    } catch (_) {
      return null;
    } finally {
      key?.wipe();
    }
  }

  /// The 77-byte canonical ES256 COSE_Key for the public point of [privateKeyPem] (d·G, as recomputed by [Pkcs8Ec.tryReadPem]).
  /// Returns null if the PEM is not a usable P-256 key. The private scalar is wiped before returning. Never throws.
  static Uint8List? publicKeyCose(String? pem) {
    P256Key? key;
    try {
      key = Pkcs8Ec.tryReadPem(pem);
      if (key == null) {
        return null;
      }
      return CoseKey.es256Public(key.x, key.y);
    } catch (_) {
      return null;
    } finally {
      key?.wipe();
    }
  }

  /// True when [privateKeyPem] is a P-256 private key that [Pkcs8Ec.tryReadPem] accepts. Never throws.
  static bool isP256PrivateKey(String? privateKeyPem) {
    final key = Pkcs8Ec.tryReadPem(privateKeyPem);
    key?.wipe();
    return key != null;
  }

  // RFC 6979 A.2.5, P-256 with SHA-256: the key, its public point, and the signatures for "sample" and "test".
  static const String _rfcPrivateHex = 'C9AFA9D845BA75166B5C215767B1D6934E50C3DB36E89B127B8A622B120F6721';
  static const String _rfcPublicXHex = '60FED4BA255A9D31C961EB74C6356D68C049B8923B61FA6CE669622E60F29FB6';
  static const String _rfcPublicYHex = '7903FE1008B8BC99A41AE9E95628BC64F2F1B20C2D7E9F5177A3C294D4462299';
  static const String _rfcSampleRHex = 'EFD48B2AACB6A8FD1140DD9CD45E81D69D2C877B56AAF991C34D0EA84EAF3716';
  static const String _rfcSampleSHex = 'F7CB1C942D657C41D436C7A1B6E29F65F3E900DBB9AFF4064DC4AB2F843ACDA8';

  /// Checks the signer end to end and never throws. Signs the RFC 6979 "sample" message with the RFC key and compares r and
  /// s exactly, then generates a key pair, signs a message and verifies the signature with pointycastle's verifier, using
  /// the public point of the generated key.
  static bool selfTest() {
    Uint8List? d;
    try {
      d = _bytesFromHex(_rfcPrivateHex);
      final x = _bytesFromHex(_rfcPublicXHex);
      final y = _bytesFromHex(_rfcPublicYHex);
      final pem = Pkcs8Ec.writePkcs8Pem(d, x, y);

      final reread = Pkcs8Ec.tryReadPem(pem);
      final sameKey = reread != null && _bytesEqual(reread.x, x) && _bytesEqual(reread.y, y);
      reread?.wipe();
      if (!sameKey) {
        return false;
      }

      final sample = signSha256Der(pem, Uint8List.fromList(ascii.encode('sample')));
      final sampleSig = EcdsaDer.decode(sample);
      if (sampleSig == null ||
          sampleSig.r != BigInt.parse(_rfcSampleRHex, radix: 16) ||
          sampleSig.s != BigInt.parse(_rfcSampleSHex, radix: 16)) {
        return false;
      }

      final pair = generateKeyPair();
      final message = Uint8List.fromList(utf8.encode('kee passkey self-test'));
      final generated = EcdsaDer.decode(signSha256Der(pair.privateKeyPem, message));
      if (generated == null) {
        return false;
      }

      final point = Pkcs8Ec.domain.curve.createPoint(Pkcs8Ec.bigIntFromBytes(pair.x), Pkcs8Ec.bigIntFromBytes(pair.y));
      final verifier = ECDSASigner()..init(false, PublicKeyParameter(ECPublicKey(point, Pkcs8Ec.domain)));
      return verifier.verifySignature(_sha256(message), ECSignature(generated.r, generated.s));
    } catch (_) {
      return false;
    } finally {
      d?.fillRange(0, d.length, 0);
    }
  }

  static Uint8List _sha256(Uint8List data) => SHA256Digest().process(data);

  static Uint8List _randomBytes(int length) {
    final rng = Random.secure();
    final bytes = Uint8List(length);
    for (var i = 0; i < length; i++) {
      bytes[i] = rng.nextInt(256);
    }
    return bytes;
  }

  static Uint8List _bytesFromHex(String hex) {
    final result = Uint8List(hex.length ~/ 2);
    for (var i = 0; i < result.length; i++) {
      result[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return result;
  }

  static bool _bytesEqual(Uint8List left, Uint8List right) {
    if (left.length != right.length) {
      return false;
    }
    var diff = 0;
    for (var i = 0; i < left.length; i++) {
      diff |= left[i] ^ right[i];
    }
    return diff == 0;
  }
}

/// A new key pair as KeePassRPC returns it: the public point and the PKCS#8 PEM of the private key.
class PasskeyKeyPair {
  PasskeyKeyPair({required this.x, required this.y, required this.privateKeyPem});

  final Uint8List x;
  final Uint8List y;
  final String privateKeyPem;
}

/// DER encoding and strict decoding of ECDSA signatures: `SEQUENCE { INTEGER r, INTEGER s }`, with minimal positive
/// INTEGERs (spec 14.4). The encoder is public so that the tests can reach it with arbitrary magnitudes.
class EcdsaDer {
  EcdsaDer._();

  static const int _maxIntegerContent = 33;

  /// Encodes r and s, which must be non-negative.
  static Uint8List encode(BigInt r, BigInt s) {
    return encodeMagnitudes(_unsignedBytes(r), _unsignedBytes(s));
  }

  /// Each magnitude is an unsigned big-endian value. Leading zero bytes are stripped, and a 0x00 is prepended when the high
  /// bit of the first remaining byte is set. Throws [ArgumentError] if a value needs more than 33 bytes.
  static Uint8List encodeMagnitudes(Uint8List r, Uint8List s) {
    final content = <int>[..._encodeInteger(r), ..._encodeInteger(s)];
    if (content.length > 127) {
      throw ArgumentError('signature too long for short-form DER');
    }
    return Uint8List.fromList([0x30, content.length, ...content]);
  }

  /// Strict decoder: one SEQUENCE covering the whole input, two positive minimal INTEGERs, nothing after them. Zero values
  /// are rejected because r and s are in [1, n-1]. Returns null on any deviation (and for null input).
  static ({BigInt r, BigInt s})? decode(Uint8List? der) {
    if (der == null || der.length < 8 || der[0] != 0x30) {
      return null;
    }
    if (der[1] != der.length - 2) {
      return null;
    }

    final first = _readInteger(der, 2);
    if (first == null) {
      return null;
    }
    final second = _readInteger(der, first.next);
    if (second == null || second.next != der.length) {
      return null;
    }
    return (r: first.value, s: second.value);
  }

  static Uint8List _unsignedBytes(BigInt value) {
    if (value.isNegative) {
      throw ArgumentError('signature values must not be negative');
    }
    if (value == BigInt.zero) {
      return Uint8List.fromList([0]);
    }
    final bytes = <int>[];
    var rest = value;
    while (rest > BigInt.zero) {
      bytes.insert(0, (rest & BigInt.from(0xFF)).toInt());
      rest = rest >> 8;
    }
    return Uint8List.fromList(bytes);
  }

  static List<int> _encodeInteger(Uint8List magnitude) {
    final source = magnitude.isEmpty ? Uint8List.fromList([0]) : magnitude;

    var start = 0;
    while (start < source.length - 1 && source[start] == 0) {
      start++;
    }

    final length = source.length - start;
    final pad = (source[start] & 0x80) != 0;
    final contentLength = length + (pad ? 1 : 0);
    if (contentLength > _maxIntegerContent) {
      throw ArgumentError('DER integer longer than 33 bytes');
    }

    return [0x02, contentLength, if (pad) 0x00, ...source.sublist(start)];
  }

  static ({BigInt value, int next})? _readInteger(Uint8List der, int position) {
    if (position + 2 > der.length || der[position] != 0x02) {
      return null;
    }

    final length = der[position + 1];
    final start = position + 2;
    if (length == 0 || (length & 0x80) != 0 || start + length > der.length) {
      return null;
    }
    if ((der[start] & 0x80) != 0) {
      return null;
    }
    if (length > 1 && der[start] == 0x00 && (der[start + 1] & 0x80) == 0) {
      return null;
    }

    final value = Pkcs8Ec.bigIntFromBytes(Uint8List.sublistView(der, start, start + length));
    if (value == BigInt.zero) {
      return null;
    }
    return (value: value, next: start + length);
  }
}
