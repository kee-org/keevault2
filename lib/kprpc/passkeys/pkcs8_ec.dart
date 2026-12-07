import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/ecc/api.dart';
import 'package:pointycastle/ecc/curves/prime256v1.dart';

/// Fixed-shape PKCS#8 and SEC1 encoding of P-256 private keys (plan sections 14.4 and 14.6, rule C6). Port of
/// KeePassRPC `Passkeys/Pkcs8Ec.cs`.
///
/// The reader checks the DER and PEM structure and the prime256v1 OID itself, before pointycastle is called. Pointycastle
/// is used only for the group order and for d·G. Rejections are reported as null, and nothing throws out of [Pkcs8Ec.tryReadPem].
///
/// Web-safe: no dart:io. Nothing here logs keys, scalars or encoded data.
class Pkcs8Ec {
  Pkcs8Ec._();

  /// The length of the private scalar, and of each public coordinate, in bytes.
  static const int scalarLength = 32;

  static const String _pkcs8Begin = '-----BEGIN PRIVATE KEY-----';
  static const String _pkcs8End = '-----END PRIVATE KEY-----';
  static const String _sec1Begin = '-----BEGIN EC PRIVATE KEY-----';
  static const String _sec1End = '-----END EC PRIVATE KEY-----';
  static const int _pemLineLength = 64;

  static const int _tagInteger = 0x02;
  static const int _tagBitString = 0x03;
  static const int _tagOctetString = 0x04;
  static const int _tagOid = 0x06;
  static const int _tagSequence = 0x30;
  static const int _tagContext0 = 0xA0;
  static const int _tagContext1 = 0xA1;

  /// OID contents (without the 0x06 tag and length).
  static final Uint8List ecPublicKeyOid = Uint8List.fromList([0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x02, 0x01]);
  static final Uint8List prime256v1Oid = Uint8List.fromList([0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x03, 0x01, 0x07]);

  /// The P-256 domain parameters. Built directly, not through pointycastle's name registry.
  static final ECDomainParameters domain = ECCurve_prime256v1();

  /// Writes the fixed 138-byte PKCS#8 PrivateKeyInfo for P-256 with the public key included (spec 14.4):
  /// `30 81 87 | 02 01 00 | 30 13 06 07 <ecPublicKey> 06 08 <prime256v1> | 04 6D 30 6B 02 01 01 04 20 d A1 44 03 42 00 04 x y`.
  static Uint8List encodePkcs8(Uint8List d, Uint8List x, Uint8List y) {
    _checkLength(d, 'd');
    _checkLength(x, 'x');
    _checkLength(y, 'y');

    final der = _concat([
      Uint8List.fromList([0x30, 0x81, 0x87]),
      Uint8List.fromList([0x02, 0x01, 0x00]),
      Uint8List.fromList([0x30, 0x13, 0x06, 0x07]),
      ecPublicKeyOid,
      Uint8List.fromList([0x06, 0x08]),
      prime256v1Oid,
      Uint8List.fromList([0x04, 0x6D, 0x30, 0x6B, 0x02, 0x01, 0x01, 0x04, 0x20]),
      d,
      Uint8List.fromList([0xA1, 0x44, 0x03, 0x42, 0x00, 0x04]),
      x,
      y,
    ]);

    if (der.length != 138) {
      throw StateError('PKCS#8 P-256 layout must be 138 bytes');
    }
    return der;
  }

  /// Writes the PKCS#8 PEM that is stored in KPEX_PASSKEY_PRIVATE_KEY_PEM: header and footer lines, base64 lines of 64
  /// characters, each ending in LF, and a trailing LF.
  static String writePkcs8Pem(Uint8List d, Uint8List x, Uint8List y) {
    final der = encodePkcs8(d, x, y);
    try {
      return _encodePem(_pkcs8Begin, _pkcs8End, der);
    } finally {
      der.fillRange(0, der.length, 0);
    }
  }

  /// Parses a PKCS#8 (BEGIN PRIVATE KEY) or SEC1 (BEGIN EC PRIVATE KEY) PEM of a P-256 private key.
  ///
  /// Returns null for anything that is not a valid P-256 key: encrypted or other PEM labels, other curves or key types,
  /// explicit curve parameters, malformed DER, trailing data, d = 0, d >= n, or a public key that does not equal d·G.
  /// Never throws.
  static P256Key? tryReadPem(String? pem) {
    Uint8List? der;
    try {
      if (pem == null) {
        return null;
      }
      final decoded = _decodePem(pem);
      if (decoded == null) {
        return null;
      }
      der = decoded.der;
      return decoded.sec1 ? _parseEcPrivateKeyDer(der) : _parsePkcs8Der(der);
    } catch (_) {
      return null;
    } finally {
      if (der != null) {
        der.fillRange(0, der.length, 0);
      }
    }
  }

  static void _checkLength(Uint8List value, String name) {
    if (value.length != scalarLength) {
      throw ArgumentError.value(value.length, name, '$name must be 32 bytes');
    }
  }

  static Uint8List _concat(List<Uint8List> parts) {
    var total = 0;
    for (final part in parts) {
      total += part.length;
    }
    final result = Uint8List(total);
    var offset = 0;
    for (final part in parts) {
      result.setRange(offset, offset + part.length, part);
      offset += part.length;
    }
    return result;
  }

  static String _encodePem(String begin, String end, Uint8List der) {
    final b64 = base64.encode(der);
    final sb = StringBuffer()
      ..write(begin)
      ..write('\n');
    for (var i = 0; i < b64.length; i += _pemLineLength) {
      final stop = i + _pemLineLength < b64.length ? i + _pemLineLength : b64.length;
      sb.write(b64.substring(i, stop));
      sb.write('\n');
    }
    sb.write(end);
    sb.write('\n');
    return sb.toString();
  }

  // PEM decoding is deliberately strict about the layout: exactly one block, one of the two accepted labels, and a
  // canonical base64 body. Blank lines and CRLF line endings are tolerated.
  static _DecodedPem? _decodePem(String pem) {
    final lines = <String>[];
    for (final raw in pem.split('\n')) {
      final line = raw.trim();
      if (line.isNotEmpty) {
        lines.add(line);
      }
    }
    if (lines.length < 3) {
      return null;
    }

    final bool sec1;
    final String end;
    if (lines.first == _pkcs8Begin) {
      sec1 = false;
      end = _pkcs8End;
    } else if (lines.first == _sec1Begin) {
      sec1 = true;
      end = _sec1End;
    } else {
      return null;
    }

    if (lines.last != end) {
      return null;
    }

    final body = lines.sublist(1, lines.length - 1).join();
    if (body.isEmpty || body.length % 4 != 0) {
      return null;
    }
    for (final unit in body.codeUnits) {
      if (!_isBase64Unit(unit)) {
        return null;
      }
    }

    final Uint8List decoded;
    try {
      decoded = base64.decode(body);
    } on FormatException {
      return null;
    }
    if (base64.encode(decoded) != body) {
      decoded.fillRange(0, decoded.length, 0);
      return null;
    }
    return _DecodedPem(decoded, sec1);
  }

  static bool _isBase64Unit(int unit) {
    return (unit >= 0x41 && unit <= 0x5A) || // A-Z
        (unit >= 0x61 && unit <= 0x7A) || // a-z
        (unit >= 0x30 && unit <= 0x39) || // 0-9
        unit == 0x2B || // +
        unit == 0x2F || // /
        unit == 0x3D; // = (padding; the canonical round trip checks its position)
  }

  static P256Key? _parsePkcs8Der(Uint8List der) {
    final outer = _readWhole(der, 0, der.length);
    if (outer == null || outer.tag != _tagSequence) {
      return null;
    }

    final items = _children(der, outer);
    if (items == null || items.length != 3) {
      return null;
    }
    if (!_isSmallInteger(der, items[0], 0)) {
      return null;
    }

    if (items[1].tag != _tagSequence) {
      return null;
    }
    final algorithm = _children(der, items[1]);
    if (algorithm == null || algorithm.length != 2) {
      return null;
    }
    if (algorithm[0].tag != _tagOid || !_contentEquals(der, algorithm[0], ecPublicKeyOid)) {
      return null;
    }
    if (algorithm[1].tag != _tagOid || !_contentEquals(der, algorithm[1], prime256v1Oid)) {
      return null;
    }

    if (items[2].tag != _tagOctetString) {
      return null;
    }
    final sec1 = _readWhole(der, items[2].offset, items[2].length);
    if (sec1 == null) {
      return null;
    }
    return _parseSec1Sequence(der, sec1);
  }

  static P256Key? _parseEcPrivateKeyDer(Uint8List der) {
    final outer = _readWhole(der, 0, der.length);
    if (outer == null) {
      return null;
    }
    return _parseSec1Sequence(der, outer);
  }

  // SEC1 ECPrivateKey: SEQUENCE { INTEGER 1, OCTET STRING d, [0] OID prime256v1 OPTIONAL, [1] BIT STRING Q OPTIONAL }.
  static P256Key? _parseSec1Sequence(Uint8List der, _Tlv sequence) {
    if (sequence.tag != _tagSequence) {
      return null;
    }

    final items = _children(der, sequence);
    if (items == null || items.length < 2 || items.length > 4) {
      return null;
    }
    if (!_isSmallInteger(der, items[0], 1)) {
      return null;
    }

    final scalar = items[1];
    if (scalar.tag != _tagOctetString || scalar.length < 1 || scalar.length > scalarLength) {
      return null;
    }

    var index = 2;
    if (index < items.length && items[index].tag == _tagContext0) {
      if (!_isPrime256v1Wrapper(der, items[index])) {
        return null;
      }
      index++;
    }

    _Tlv? publicWrapper;
    if (index < items.length && items[index].tag == _tagContext1) {
      publicWrapper = items[index];
      index++;
    }
    if (index != items.length) {
      return null;
    }

    // The scalar is left-padded into a 32-byte array that becomes the key's d. It is wiped if the key is rejected.
    final d = Uint8List(scalarLength);
    var accepted = false;
    try {
      d.setRange(scalarLength - scalar.length, scalarLength, der, scalar.offset);

      // Only now does pointycastle run: the group order and d·G.
      final value = bigIntFromBytes(d);
      if (value == BigInt.zero || value >= domain.n) {
        return null;
      }

      final q = domain.G * value;
      if (q == null || q.isInfinity) {
        return null;
      }
      final x = fixed32(q.x!.toBigInteger()!);
      final y = fixed32(q.y!.toBigInteger()!);

      if (publicWrapper != null && !_publicKeyMatches(der, publicWrapper, x, y)) {
        return null;
      }

      accepted = true;
      return P256Key(d: d, x: x, y: y);
    } finally {
      if (!accepted) {
        d.fillRange(0, d.length, 0);
      }
    }
  }

  // [1] { BIT STRING: 00 04 x y }. The bit string must be uncompressed and must equal (x, y) exactly.
  static bool _publicKeyMatches(Uint8List der, _Tlv wrapper, Uint8List x, Uint8List y) {
    final bits = _readWhole(der, wrapper.offset, wrapper.length);
    if (bits == null || bits.tag != _tagBitString || bits.length != 66) {
      return false;
    }
    if (der[bits.offset] != 0x00 || der[bits.offset + 1] != 0x04) {
      return false;
    }
    for (var i = 0; i < scalarLength; i++) {
      if (der[bits.offset + 2 + i] != x[i] || der[bits.offset + 2 + scalarLength + i] != y[i]) {
        return false;
      }
    }
    return true;
  }

  static bool _isPrime256v1Wrapper(Uint8List der, _Tlv wrapper) {
    final oid = _readWhole(der, wrapper.offset, wrapper.length);
    return oid != null && oid.tag == _tagOid && _contentEquals(der, oid, prime256v1Oid);
  }

  static bool _isSmallInteger(Uint8List der, _Tlv element, int value) {
    return element.tag == _tagInteger && element.length == 1 && der[element.offset] == value;
  }

  static bool _contentEquals(Uint8List der, _Tlv element, Uint8List expected) {
    if (element.length != expected.length) {
      return false;
    }
    for (var i = 0; i < expected.length; i++) {
      if (der[element.offset + i] != expected[i]) {
        return false;
      }
    }
    return true;
  }

  /// Reads one definite-length DER element starting at [pos] and ending no later than [end]. Only single-byte tags,
  /// minimal definite lengths (up to 4 length bytes) and no indefinite lengths are accepted.
  ///
  /// Lengths are accumulated with multiplication, not shifts, so that the arithmetic is exact when compiled to JavaScript.
  static _Tlv? _readOne(Uint8List buf, int pos, int end) {
    if (pos < 0 || end > buf.length || pos + 2 > end) {
      return null;
    }

    final tag = buf[pos];
    if ((tag & 0x1F) == 0x1F) {
      return null;
    }

    final lengthByte = buf[pos + 1];
    final int length;
    final int contentStart;
    if (lengthByte < 0x80) {
      length = lengthByte;
      contentStart = pos + 2;
    } else {
      final count = lengthByte & 0x7F;
      if (count == 0 || count > 4 || pos + 2 + count > end) {
        return null;
      }
      if (buf[pos + 2] == 0) {
        return null;
      }

      var value = 0;
      for (var i = 0; i < count; i++) {
        value = value * 256 + buf[pos + 2 + i];
      }
      if (value < 0x80) {
        return null;
      }
      length = value;
      contentStart = pos + 2 + count;
    }

    if (length > end - contentStart) {
      return null;
    }
    return _Tlv(tag, contentStart, length);
  }

  /// Reads exactly one element that spans [offset, offset + length).
  static _Tlv? _readWhole(Uint8List buf, int offset, int length) {
    final element = _readOne(buf, offset, offset + length);
    if (element == null || element.end != offset + length) {
      return null;
    }
    return element;
  }

  /// The child elements of a constructed element, or null if its content is not a sequence of whole elements.
  static List<_Tlv>? _children(Uint8List buf, _Tlv parent) {
    final children = <_Tlv>[];
    final end = parent.offset + parent.length;
    var pos = parent.offset;
    while (pos < end) {
      final child = _readOne(buf, pos, end);
      if (child == null) {
        return null;
      }
      children.add(child);
      pos = child.end;
    }
    return children;
  }

  static BigInt bigIntFromBytes(Uint8List bytes) {
    var value = BigInt.zero;
    for (final b in bytes) {
      value = (value << 8) | BigInt.from(b);
    }
    return value;
  }

  /// Big-endian, left-padded to 32 bytes. The value must be below 2^256.
  static Uint8List fixed32(BigInt value) {
    if (value.isNegative || value.bitLength > scalarLength * 8) {
      throw ArgumentError('value does not fit in 32 bytes');
    }
    final result = Uint8List(scalarLength);
    var rest = value;
    for (var i = scalarLength - 1; i >= 0; i--) {
      result[i] = (rest & BigInt.from(0xFF)).toInt();
      rest = rest >> 8;
    }
    return result;
  }
}

/// A validated P-256 private key. [d] is the secret 32-byte big-endian scalar; [x] and [y] are the 32-byte public
/// coordinates. Call [wipe] when the key is no longer needed.
class P256Key {
  P256Key({required this.d, required this.x, required this.y});

  final Uint8List d;
  final Uint8List x;
  final Uint8List y;

  /// Overwrites the private scalar with zeros. The BigInt values made while checking the key cannot be wiped in Dart.
  void wipe() {
    d.fillRange(0, d.length, 0);
  }
}

class _DecodedPem {
  _DecodedPem(this.der, this.sec1);

  final Uint8List der;
  final bool sec1;
}

/// A DER element inside a buffer: its tag, the offset and length of its content, and the offset just past it.
class _Tlv {
  _Tlv(this.tag, this.offset, this.length) : end = offset + length;

  final int tag;
  final int offset;
  final int length;
  final int end;
}
