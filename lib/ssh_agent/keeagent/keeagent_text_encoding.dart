import 'dart:convert';
import 'dart:typed_data';

/// The encodings that a `KeeAgent.settings` attachment can have.
///
/// KeeAgent itself reads and writes UTF-16LE without a BOM. KeePassXC 2.8 writes UTF-8. Both are read; the encoding of
/// the source is remembered so that callers can see it, but Kee Vault always writes [utf16LeNoBom].
enum KeeAgentEncoding {
  /// `FF FE` followed by UTF-16LE text.
  utf16LeBom,

  /// UTF-16LE text starting with `<` followed by a NUL byte, and no BOM (what KeeAgent writes).
  utf16LeNoBom,

  /// `EF BB BF` followed by UTF-8 text.
  utf8Bom,

  /// UTF-8 text with no BOM (starts with `<`).
  utf8,
}

/// A stored `KeeAgent.settings` value (or other KeeAgent XML) that cannot be read.
class KeeAgentFormatException implements Exception {
  const KeeAgentFormatException(this.message);

  /// Describes the problem. It never contains the content of the value.
  final String message;

  @override
  String toString() => 'KeeAgentFormatException: $message';
}

/// Sniffs and converts the text encodings of KeeAgent settings. Dart has no UTF-16 codec, so this is done here by hand.
///
/// Dart strings are sequences of UTF-16 code units, so a surrogate pair in the text is just two code units and needs no
/// special handling. An unpaired surrogate is kept as it is.
class KeeAgentTextEncoding {
  KeeAgentTextEncoding._();

  /// Decodes [bytes], detecting the encoding from the first bytes.
  ///
  /// Throws [KeeAgentFormatException] for an unknown or big-endian encoding, odd-length UTF-16 or invalid UTF-8.
  static ({String text, KeeAgentEncoding encoding}) decode(Uint8List bytes) {
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      return (text: _decodeUtf16Le(bytes, 2), encoding: KeeAgentEncoding.utf16LeBom);
    }
    if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      throw const KeeAgentFormatException('UTF-16BE settings are not supported');
    }
    if (bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) {
      return (text: _decodeUtf8(bytes, 3), encoding: KeeAgentEncoding.utf8Bom);
    }
    if (bytes.length >= 2 && bytes[0] == 0x3C && bytes[1] == 0x00) {
      return (text: _decodeUtf16Le(bytes, 0), encoding: KeeAgentEncoding.utf16LeNoBom);
    }
    if (bytes.isNotEmpty && bytes[0] == 0x3C) {
      return (text: _decodeUtf8(bytes, 0), encoding: KeeAgentEncoding.utf8);
    }
    throw const KeeAgentFormatException('unrecognised text encoding');
  }

  /// Encodes [text] as UTF-16LE with no byte order mark.
  static Uint8List encodeUtf16LeNoBom(String text) {
    final units = text.codeUnits;
    final out = Uint8List(units.length * 2);
    for (var i = 0; i < units.length; i++) {
      final unit = units[i];
      out[2 * i] = unit & 0xFF;
      out[2 * i + 1] = (unit >> 8) & 0xFF;
    }
    return out;
  }

  static String _decodeUtf16Le(Uint8List bytes, int start) {
    final length = bytes.length - start;
    if (length.isOdd) {
      throw const KeeAgentFormatException('UTF-16 settings have an odd number of bytes');
    }
    final units = List<int>.generate(length ~/ 2, (i) {
      final at = start + 2 * i;
      return bytes[at] | (bytes[at + 1] << 8);
    });
    return String.fromCharCodes(units);
  }

  static String _decodeUtf8(Uint8List bytes, int start) {
    try {
      return utf8.decode(Uint8List.sublistView(bytes, start));
    } on FormatException {
      throw const KeeAgentFormatException('UTF-8 settings are not valid UTF-8');
    }
  }
}
