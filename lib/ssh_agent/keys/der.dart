// A strict, minimal ASN.1 DER reader for the key file formats Kee Vault reads: PKCS#1 (RFC 8017 A.1.2), SEC1 (RFC 5915),
// PKCS#8 and EncryptedPrivateKeyInfo (RFC 5958, RFC 8018). Web-safe: no dart:io.
//
// Strictness: single-byte tags only, definite lengths only (no indefinite form, no non-minimal length encoding), every
// length checked against the bytes that remain, INTEGERs minimal, and trailing data rejected by [DerReader.expectEnd].
// Errors are [DerException]; the messages never contain the data that was read.

import 'dart:typed_data';

import 'package:keevault/ssh_agent/protocol/ssh_wire.dart' show bigIntFromBytes;

/// Thrown for malformed or non-canonical DER. The message names the problem only.
class DerException implements Exception {
  const DerException(this.message);

  final String message;

  @override
  String toString() => 'DerException: $message';
}

const int derInteger = 0x02;
const int derBitString = 0x03;
const int derOctetString = 0x04;
const int derNull = 0x05;
const int derObjectIdentifier = 0x06;
const int derSequence = 0x30;

/// The tag of a context-specific element [number]: constructed (`[n] EXPLICIT`) or primitive (`[n] IMPLICIT`).
int derContextTag(int number, {bool constructed = true}) => (constructed ? 0xa0 : 0x80) | number;

/// One parsed element: its tag and its contents (a view on the input).
final class DerElement {
  const DerElement(this.tag, this.value);

  final int tag;
  final Uint8List value;
}

/// Reads DER elements from [data] in order. A reader is cheap: nested structures get their own reader over the
/// contents of the element.
final class DerReader {
  DerReader(Uint8List data) : _data = data;

  final Uint8List _data;
  int _pos = 0;

  bool get isAtEnd => _pos >= _data.length;

  /// Whether the next element has [tag]. False at the end.
  bool peekTag(int tag) => !isAtEnd && _data[_pos] == tag;

  /// Reads the next element, whatever its tag.
  DerElement readElement() {
    if (isAtEnd) throw const DerException('unexpected end of data');
    final tag = _data[_pos++];
    if ((tag & 0x1f) == 0x1f) throw const DerException('high tag numbers are not supported');
    final length = _readLength();
    if (length > _data.length - _pos) throw const DerException('element length exceeds the data');
    final value = Uint8List.sublistView(_data, _pos, _pos + length);
    _pos += length;
    return DerElement(tag, value);
  }

  /// Reads the next element, which must have [tag].
  DerElement expect(int tag) {
    final element = readElement();
    if (element.tag != tag) {
      throw DerException('expected tag 0x${tag.toRadixString(16)}, found 0x${element.tag.toRadixString(16)}');
    }
    return element;
  }

  /// Reads a SEQUENCE and returns a reader over its contents.
  DerReader sequence() => DerReader(expect(derSequence).value);

  /// Reads an INTEGER. Must be minimal. Returns the signed value.
  BigInt integer() {
    final value = expect(derInteger).value;
    _checkMinimal(value);
    final unsigned = bigIntFromBytes(value);
    if ((value[0] & 0x80) != 0) return unsigned - (BigInt.one << (8 * value.length));
    return unsigned;
  }

  /// Reads an INTEGER that must be a non-negative int of at most 31 bits (versions, counts, lengths).
  int smallInteger() {
    final value = integer();
    if (value < BigInt.zero || value > BigInt.from(0x7fffffff)) {
      throw const DerException('integer is out of the expected range');
    }
    return value.toInt();
  }

  Uint8List octetString() => Uint8List.fromList(expect(derOctetString).value);

  /// Reads a BIT STRING whose unused-bits count is zero (every key format here uses whole bytes) and returns the bytes.
  Uint8List bitString() {
    final value = expect(derBitString).value;
    if (value.isEmpty || value[0] != 0) throw const DerException('bit string has unused bits');
    return Uint8List.fromList(Uint8List.sublistView(value, 1));
  }

  void nullValue() {
    if (expect(derNull).value.isNotEmpty) throw const DerException('NULL has contents');
  }

  /// Reads an OBJECT IDENTIFIER and returns it in dotted form.
  String oid() {
    final value = expect(derObjectIdentifier).value;
    if (value.isEmpty) throw const DerException('empty object identifier');
    final arcs = <int>[];
    var current = 0;
    var inArc = false;
    for (final byte in value) {
      if (!inArc && byte == 0x80) throw const DerException('non-minimal object identifier arc');
      current = (current << 7) | (byte & 0x7f);
      if (current > 0x0fffffff) throw const DerException('object identifier arc is too large');
      inArc = (byte & 0x80) != 0;
      if (!inArc) {
        arcs.add(current);
        current = 0;
      }
    }
    if (inArc) throw const DerException('truncated object identifier');
    final first = arcs[0];
    final head = first < 40
        ? [0, first]
        : first < 80
        ? [1, first - 40]
        : [2, first - 80];
    return [...head, ...arcs.skip(1)].join('.');
  }

  void expectEnd() {
    if (!isAtEnd) throw const DerException('trailing data after the element');
  }

  int _readLength() {
    if (isAtEnd) throw const DerException('unexpected end of data');
    final first = _data[_pos++];
    if (first < 0x80) return first;
    if (first == 0x80) throw const DerException('indefinite lengths are not allowed');
    final count = first & 0x7f;
    if (count > 4) throw const DerException('length is too large');
    if (count > _data.length - _pos) throw const DerException('unexpected end of data');
    var length = 0;
    for (var i = 0; i < count; i++) {
      length = (length << 8) | _data[_pos++];
    }
    // Long form only when the short form cannot hold the value, and no leading zero bytes.
    if (length < 0x80 || (count > 1 && length < (1 << (8 * (count - 1))))) {
      throw const DerException('non-minimal length encoding');
    }
    return length;
  }

  static void _checkMinimal(Uint8List value) {
    if (value.isEmpty) throw const DerException('empty integer');
    if (value.length > 1) {
      if (value[0] == 0x00 && (value[1] & 0x80) == 0) throw const DerException('non-minimal integer');
      if (value[0] == 0xff && (value[1] & 0x80) != 0) throw const DerException('non-minimal integer');
    }
  }
}
