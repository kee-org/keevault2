import 'dart:convert';
import 'dart:typed_data';

/// Thrown by [SshReader], [SshWriter] and the protocol parsers for any malformed, truncated or out-of-range
/// wire data. Parsers never let a `RangeError` or `FormatException` escape: callers catch this type alone.
///
/// The message describes the problem (offset, lengths, field name) and never contains the data itself, so it is safe
/// to log.
class SshWireException implements Exception {
  const SshWireException(this.message);

  final String message;

  @override
  String toString() => 'SshWireException: $message';
}

/// Largest value a uint32 field can hold.
const int _maxUint32 = 0xFFFFFFFF;

final BigInt _maxUint64 = (BigInt.one << 64) - BigInt.one;

/// Reads SSH wire-format fields (RFC 4251 section 5) from a byte buffer.
///
/// Every read checks the remaining bytes first. A length prefix is checked against the bytes left before anything
/// is allocated or sliced, so a hostile length cannot cause a large allocation.
///
/// [readString], [readBytes] and [readRest] return **views** over the underlying buffer, not copies. Callers that keep
/// the result after the buffer is reused must copy it (`Uint8List.fromList`).
class SshReader {
  SshReader(Uint8List data, {int start = 0, int? end}) : _data = data, _end = end ?? data.length, _pos = start {
    if (start < 0 || _end < start || _end > data.length) {
      throw SshWireException('invalid reader bounds');
    }
  }

  final Uint8List _data;
  final int _end;
  int _pos;

  /// Offset of the next unread byte, relative to the start of the underlying buffer.
  int get position => _pos;

  /// Bytes not yet read.
  int get remaining => _end - _pos;

  bool get isAtEnd => _pos == _end;

  int readByte() {
    _need(1, 'byte');
    return _data[_pos++];
  }

  /// Reads an SSH boolean. Only 0 (false) and 1 (true) are valid; any other value is malformed.
  bool readBool() {
    final value = readByte();
    if (value == 0) return false;
    if (value == 1) return true;
    throw const SshWireException('boolean is neither 0 nor 1');
  }

  int readUint32() {
    _need(4, 'uint32');
    final value = ByteData.sublistView(_data, _pos, _pos + 4).getUint32(0, Endian.big);
    _pos += 4;
    return value;
  }

  /// Reads a uint64. Returned as a [BigInt] so the value is exact on every platform (the web's `int` is 53 bits).
  BigInt readUint64() {
    _need(8, 'uint64');
    // Byte by byte: ByteData.getUint64 is not available when compiled to JavaScript.
    var value = BigInt.zero;
    for (var i = 0; i < 8; i++) {
      value = (value << 8) | BigInt.from(_data[_pos + i]);
    }
    _pos += 8;
    return value;
  }

  /// Reads exactly [length] raw bytes as a view.
  Uint8List readBytes(int length) {
    if (length < 0) throw const SshWireException('negative length');
    _need(length, 'bytes');
    final view = Uint8List.sublistView(_data, _pos, _pos + length);
    _pos += length;
    return view;
  }

  /// Reads an SSH `string` (uint32 length, then bytes) as a view. The length is checked against the bytes left
  /// before anything is sliced.
  Uint8List readString() {
    final length = readUint32();
    if (length > remaining) {
      throw SshWireException('string length $length exceeds remaining $remaining bytes');
    }
    return readBytes(length);
  }

  /// Reads an SSH `string` and decodes it as strict UTF-8. Invalid UTF-8 is malformed.
  String readStringUtf8() {
    final bytes = readString();
    try {
      return utf8.decode(bytes);
    } on FormatException {
      throw const SshWireException('string is not valid UTF-8');
    }
  }

  /// Reads an SSH `mpint` (RFC 4251 section 5).
  ///
  /// Zero is the empty string. Negative values use two's complement. Non-minimal encodings (a redundant leading zero
  /// or 0xff byte, or a single 0x00 byte) are rejected. With [unsigned] set, a negative value is rejected too.
  BigInt readMpint({bool unsigned = false}) {
    final data = readString();
    if (data.isEmpty) return BigInt.zero;
    if (data.length == 1 && data[0] == 0) {
      throw const SshWireException('non-minimal mpint (single zero byte)');
    }
    if (data.length > 1) {
      if (data[0] == 0 && (data[1] & 0x80) == 0) {
        throw const SshWireException('non-minimal mpint (redundant leading zero)');
      }
      if (data[0] == 0xFF && (data[1] & 0x80) != 0) {
        throw const SshWireException('non-minimal mpint (redundant leading 0xff)');
      }
    }
    if ((data[0] & 0x80) != 0) {
      if (unsigned) throw const SshWireException('negative mpint where an unsigned value is required');
      return bigIntFromBytes(data) - (BigInt.one << (8 * data.length));
    }
    return bigIntFromBytes(data);
  }

  /// Reads an SSH `name-list`: a string of comma-separated, non-empty names of printable ASCII (RFC 4251 section 5).
  /// An empty string is an empty list.
  List<String> readNameList() {
    final bytes = readString();
    if (bytes.isEmpty) return const <String>[];
    final names = <String>[];
    var start = 0;
    for (var i = 0; i <= bytes.length; i++) {
      if (i == bytes.length || bytes[i] == 0x2C) {
        if (i == start) throw const SshWireException('empty name in name-list');
        for (var j = start; j < i; j++) {
          if (bytes[j] < 0x21 || bytes[j] > 0x7E) {
            throw const SshWireException('name-list contains a non-printable or non-ASCII byte');
          }
        }
        names.add(String.fromCharCodes(bytes, start, i));
        start = i + 1;
      }
    }
    return names;
  }

  /// Returns the unread bytes as a view and consumes them.
  Uint8List readRest() {
    final view = Uint8List.sublistView(_data, _pos, _end);
    _pos = _end;
    return view;
  }

  /// Throws if any bytes are left unread. Parsers call this at the end of each message.
  void expectEnd() {
    if (_pos != _end) throw SshWireException('$remaining trailing bytes');
  }

  void _need(int count, String what) {
    if (count > remaining) {
      throw SshWireException('truncated $what: need $count bytes, have $remaining');
    }
  }
}

/// Builds SSH wire-format fields.
class SshWriter {
  final BytesBuilder _builder = BytesBuilder(copy: false);

  void writeByte(int value) {
    if (value < 0 || value > 0xFF) throw const SshWireException('byte out of range');
    _builder.addByte(value);
  }

  void writeBool(bool value) => _builder.addByte(value ? 1 : 0);

  void writeUint32(int value) {
    if (value < 0 || value > _maxUint32) throw const SshWireException('uint32 out of range');
    final data = ByteData(4)..setUint32(0, value, Endian.big);
    _builder.add(data.buffer.asUint8List());
  }

  void writeUint64(BigInt value) {
    if (value.isNegative || value > _maxUint64) throw const SshWireException('uint64 out of range');
    final bytes = Uint8List(8);
    for (var i = 7; i >= 0; i--) {
      bytes[i] = ((value >> (8 * (7 - i))) & BigInt.from(0xFF)).toInt();
    }
    _builder.add(bytes);
  }

  /// Writes raw bytes with no length prefix.
  void writeRaw(List<int> bytes) => _builder.add(bytes);

  /// Writes an SSH `string`: a uint32 length, then the bytes.
  void writeString(List<int> bytes) {
    if (bytes.length > _maxUint32) throw const SshWireException('string too long');
    writeUint32(bytes.length);
    _builder.add(bytes);
  }

  /// Writes an SSH `string` containing UTF-8 text.
  void writeStringUtf8(String value) => writeString(utf8.encode(value));

  /// Writes an SSH `mpint` in minimal two's complement form (RFC 4251 section 5).
  void writeMpint(BigInt value) => writeString(encodeMpint(value));

  /// Writes an SSH `name-list`. Names must be non-empty printable ASCII without commas.
  void writeNameList(List<String> names) {
    final buffer = StringBuffer();
    for (var i = 0; i < names.length; i++) {
      final name = names[i];
      if (name.isEmpty) throw const SshWireException('empty name in name-list');
      for (final unit in name.codeUnits) {
        if (unit < 0x21 || unit > 0x7E || unit == 0x2C) {
          throw const SshWireException('name-list name is not printable ASCII without commas');
        }
      }
      if (i > 0) buffer.write(',');
      buffer.write(name);
    }
    writeStringUtf8(buffer.toString());
  }

  /// The bytes written so far.
  Uint8List toBytes() => _builder.toBytes();
}

/// Minimal two's complement bytes of [value] as an SSH `mpint` body (without the length prefix).
Uint8List encodeMpint(BigInt value) {
  if (value == BigInt.zero) return Uint8List(0);
  if (value.isNegative) {
    var length = 1;
    while (value < -(BigInt.one << (8 * length - 1))) {
      length++;
    }
    return _fixedBytes(value + (BigInt.one << (8 * length)), length);
  }
  final magnitude = _unsignedBytes(value);
  if ((magnitude[0] & 0x80) == 0) return magnitude;
  final padded = Uint8List(magnitude.length + 1)..setRange(1, magnitude.length + 1, magnitude);
  return padded;
}

/// Big-endian unsigned integer from [bytes]. Empty input is zero.
BigInt bigIntFromBytes(List<int> bytes) {
  var result = BigInt.zero;
  for (final b in bytes) {
    result = (result << 8) | BigInt.from(b);
  }
  return result;
}

Uint8List _unsignedBytes(BigInt value) {
  if (value == BigInt.zero) return Uint8List(0);
  var hex = value.toRadixString(16);
  if (hex.length.isOdd) hex = '0$hex';
  return _fixedBytes(value, hex.length ~/ 2);
}

Uint8List _fixedBytes(BigInt value, int length) {
  final bytes = Uint8List(length);
  var remaining = value;
  final byteMask = BigInt.from(0xFF);
  for (var i = length - 1; i >= 0; i--) {
    bytes[i] = (remaining & byteMask).toInt();
    remaining = remaining >> 8;
  }
  return bytes;
}
