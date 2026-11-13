import 'dart:convert';
import 'dart:typed_data';

/// The decoded text of an import file.
class DecodedText {
  final String text;

  /// True when the Windows-1252 fallback was used because the bytes were not valid UTF-8.
  final bool lossy;

  /// One of 'utf-8', 'utf-16le', 'utf-16be', 'windows-1252'.
  final String encoding;

  const DecodedText(this.text, {required this.lossy, required this.encoding});
}

/// Decodes the bytes of an import file to text.
///
/// A BOM decides the encoding (UTF-8, UTF-16LE or UTF-16BE) and is stripped. Without a BOM the bytes must be
/// strict UTF-8, otherwise they are decoded as Windows-1252 and [DecodedText.lossy] is set.
DecodedText decodeImportText(Uint8List bytes) {
  final n = bytes.length;
  if (n >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) {
    return _decodeUtf8(Uint8List.sublistView(bytes, 3));
  }
  if (n >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
    return DecodedText(_decodeUtf16(bytes, 2, littleEndian: true), lossy: false, encoding: 'utf-16le');
  }
  if (n >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
    return DecodedText(_decodeUtf16(bytes, 2, littleEndian: false), lossy: false, encoding: 'utf-16be');
  }
  return _decodeUtf8(bytes);
}

DecodedText _decodeUtf8(Uint8List bytes) {
  try {
    final text = Utf8Decoder(allowMalformed: false).convert(bytes);
    return DecodedText(text, lossy: false, encoding: 'utf-8');
  } on FormatException {
    return DecodedText(_decodeWindows1252(bytes), lossy: true, encoding: 'windows-1252');
  }
}

/// Decodes UTF-16 code units by hand. An odd trailing byte is ignored. Surrogates are kept as they are.
String _decodeUtf16(Uint8List bytes, int start, {required bool littleEndian}) {
  final unitCount = (bytes.length - start) ~/ 2;
  final units = List<int>.filled(unitCount, 0);
  for (var i = 0; i < unitCount; i++) {
    final at = start + i * 2;
    final a = bytes[at];
    final b = bytes[at + 1];
    units[i] = littleEndian ? (b << 8) | a : (a << 8) | b;
  }
  return String.fromCharCodes(units);
}

/// Windows-1252 code points for bytes 0x80 to 0x9F. Zero means undefined (mapped to U+FFFD).
const List<int> _windows1252High = [
  0x20AC, 0xFFFD, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, //
  0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0xFFFD, 0x017D, 0xFFFD, //
  0xFFFD, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, //
  0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0xFFFD, 0x017E, 0x0178, //
];

/// Windows-1252. Bytes 0x00 to 0x7F and 0xA0 to 0xFF map to the same code points.
String _decodeWindows1252(Uint8List bytes) {
  final units = List<int>.filled(bytes.length, 0);
  for (var i = 0; i < bytes.length; i++) {
    final b = bytes[i];
    units[i] = (b >= 0x80 && b <= 0x9F) ? _windows1252High[b - 0x80] : b;
  }
  return String.fromCharCodes(units);
}
