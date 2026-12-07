import 'dart:convert';
import 'dart:typed_data';

/// Writes the small CBOR subset used by WebAuthn attestation objects and COSE keys. Port of KeePassRPC
/// `Passkeys/Cbor.cs` (the writer only; the test reader lives in the tests).
///
/// Unsigned and negative integers, byte strings, text strings, arrays and maps. Every item uses a definite length and
/// the shortest head encoding (RFC 8949 section 4.2.1). Map entries are written in the order the caller supplies, so
/// the caller is responsible for CTAP2 canonical key order.
///
/// Integers are Dart `int`s. On the web (JavaScript numbers) they are exact only up to 2^53 - 1, which covers every
/// value this writer is used for (lengths, COSE labels and small algorithm ids).
class CborWriter {
  static const int _majorUnsigned = 0;
  static const int _majorNegative = 1;
  static const int _majorBytes = 2;
  static const int _majorText = 3;
  static const int _majorArray = 4;
  static const int _majorMap = 5;

  final BytesBuilder _buffer = BytesBuilder(copy: false);

  /// Writes a non-negative integer.
  void writeUnsigned(int value) {
    if (value < 0) {
      throw ArgumentError.value(value, 'value', 'Unsigned CBOR integers cannot be negative.');
    }
    _writeHead(_majorUnsigned, value);
  }

  /// Writes a negative integer. The value must be below zero (CBOR encodes -1 - n).
  void writeNegative(int value) {
    if (value >= 0) {
      throw ArgumentError.value(value, 'value', 'Negative CBOR integers must be below zero.');
    }
    _writeHead(_majorNegative, -(value + 1));
  }

  /// Writes a byte string.
  void writeBytes(Uint8List value) {
    _writeHead(_majorBytes, value.length);
    _buffer.add(value);
  }

  /// Writes a text string as UTF-8.
  void writeText(String value) {
    final encoded = utf8.encode(value);
    _writeHead(_majorText, encoded.length);
    _buffer.add(encoded);
  }

  /// Writes the head of an array. The caller then writes exactly [count] items.
  void writeArrayHeader(int count) => _writeHead(_majorArray, _countOf(count));

  /// Writes the head of a map. The caller then writes exactly [count] key/value pairs.
  void writeMapHeader(int count) => _writeHead(_majorMap, _countOf(count));

  /// Everything written so far.
  Uint8List toBytes() => _buffer.toBytes();

  static int _countOf(int count) {
    if (count < 0) {
      throw ArgumentError.value(count, 'count', 'CBOR item counts cannot be negative.');
    }
    return count;
  }

  void _writeHead(int major, int value) {
    final initial = major << 5;
    if (value < 24) {
      _buffer.addByte(initial | value);
    } else if (value <= 0xff) {
      _buffer.addByte(initial | 24);
      _writeBigEndian(value, 1);
    } else if (value <= 0xffff) {
      _buffer.addByte(initial | 25);
      _writeBigEndian(value, 2);
    } else if (value <= 0xffffffff) {
      _buffer.addByte(initial | 26);
      _writeBigEndian(value, 4);
    } else {
      _buffer.addByte(initial | 27);
      _writeBigEndian(value, 8);
    }
  }

  // Divides rather than shifts so that the arithmetic is exact for every int a JavaScript number can hold.
  void _writeBigEndian(int value, int byteCount) {
    final bytes = Uint8List(byteCount);
    var remaining = value;
    for (var i = byteCount - 1; i >= 0; i--) {
      bytes[i] = remaining % 256;
      remaining ~/= 256;
    }
    _buffer.add(bytes);
  }
}
