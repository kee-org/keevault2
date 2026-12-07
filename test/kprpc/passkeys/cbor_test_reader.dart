import 'dart:convert';
import 'dart:typed_data';

/// A deliberately strict, test-only CBOR decoder for the subset the passkey code writes. Port of KeePassRPC's
/// `KeePassRPCTest/CborTestReader.cs`. It is independent of the production writer, so the tests check real round trips.
///
/// Results: integers are [int], byte strings [Uint8List], text strings [String], arrays [List] and maps [List] of
/// [MapEntry] in document order. Rejects indefinite lengths, non-shortest heads, tags, floats, duplicate map keys,
/// trailing bytes, truncated input and nesting deeper than four containers. Integers that do not fit an `int` on the VM
/// (above 2^63 - 1) are rejected too.
class CborTestReader {
  CborTestReader._();

  /// Decodes exactly one item that fills [data].
  static Object? read(Uint8List data) {
    final reader = _Reader(data);
    final item = reader.readItem(0);
    if (reader.offset != data.length) throw const CborTestException('CBOR has trailing bytes.');
    return item;
  }
}

/// Thrown by [CborTestReader] for input it rejects.
class CborTestException implements Exception {
  const CborTestException(this.message);

  final String message;

  @override
  String toString() => 'CborTestException: $message';
}

class _Reader {
  _Reader(this._data);

  static const int _maxContainerDepth = 4;

  final Uint8List _data;
  int offset = 0;

  Object? readItem(int enclosing) {
    final initial = _readByte();
    final major = initial >> 5;
    final info = initial & 0x1f;
    if (info == 31 || major == 6 || major == 7) throw const CborTestException('Unsupported CBOR item.');

    final argument = _readArgument(info);
    switch (major) {
      case 0:
        return argument;
      case 1:
        return -1 - argument;
      case 2:
        return _readBytes(argument);
      case 3:
        try {
          return utf8.decode(_readBytes(argument), allowMalformed: false);
        } on FormatException {
          throw const CborTestException('Invalid UTF-8 in a CBOR text string.');
        }
      case 4:
        return _readArray(argument, enclosing);
      default:
        return _readMap(argument, enclosing);
    }
  }

  List<Object?> _readArray(int count, int enclosing) {
    _checkDepth(enclosing);
    _checkCount(count);

    final items = <Object?>[];
    for (var i = 0; i < count; i++) {
      items.add(readItem(enclosing + 1));
    }
    return items;
  }

  List<MapEntry<Object?, Object?>> _readMap(int count, int enclosing) {
    _checkDepth(enclosing);
    _checkCount(count);

    final pairs = <MapEntry<Object?, Object?>>[];
    for (var i = 0; i < count; i++) {
      final key = readItem(enclosing + 1);
      final value = readItem(enclosing + 1);
      for (final existing in pairs) {
        if (existing.key == key) throw const CborTestException('Duplicate CBOR map key.');
      }
      pairs.add(MapEntry(key, value));
    }
    return pairs;
  }

  int _readArgument(int info) {
    if (info < 24) return info;

    final int byteCount;
    switch (info) {
      case 24:
        byteCount = 1;
      case 25:
        byteCount = 2;
      case 26:
        byteCount = 4;
      case 27:
        byteCount = 8;
      default:
        throw const CborTestException('Reserved CBOR head.');
    }

    var value = 0;
    for (var i = 0; i < byteCount; i++) {
      final byte = _readByte();
      if (i == 0 && byteCount == 8 && byte >= 0x80) {
        throw const CborTestException('CBOR argument is larger than the test reader supports.');
      }
      value = (value << 8) | byte;
    }

    // Shortest form only: a value that fits a smaller head must use that head.
    final shortest =
        (byteCount == 1 && value >= 24) ||
        (byteCount == 2 && value > 0xff) ||
        (byteCount == 4 && value > 0xffff) ||
        (byteCount == 8 && value > 0xffffffff);
    if (!shortest) throw const CborTestException('Non-shortest CBOR head.');
    return value;
  }

  Uint8List _readBytes(int length) {
    _checkCount(length);
    final result = Uint8List.fromList(_data.sublist(offset, offset + length));
    offset += length;
    return result;
  }

  int _readByte() {
    if (offset >= _data.length) throw const CborTestException('Truncated CBOR input.');
    return _data[offset++];
  }

  // Every item needs at least one byte, so a count larger than the remaining input is truncated.
  void _checkCount(int count) {
    if (count > _data.length - offset) throw const CborTestException('Truncated CBOR input.');
  }

  static void _checkDepth(int enclosing) {
    if (enclosing + 1 > _maxContainerDepth) throw const CborTestException('CBOR nesting too deep.');
  }
}
