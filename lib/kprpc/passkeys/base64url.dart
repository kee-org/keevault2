import 'dart:convert';
import 'dart:typed_data';

/// Base64url (RFC 4648 section 5) without padding, as used on the passkey wire protocol, plus a lenient decoder for
/// values stored in KeePass entries. Port of KeePassRPC `Passkeys/Base64Url.cs`.
///
/// Comparisons of credential ids and user handles are made on decoded bytes ([bytesEqual]), never on the strings.
/// Pure Dart with no `dart:io`, so it runs on every platform.
class Base64Url {
  Base64Url._();

  static final RegExp _urlAlphabetOnly = RegExp(r'^[A-Za-z0-9_-]*$');

  /// The whitespace that `Convert.FromBase64String` skips in .NET and Mono. Only the lenient decoder sees it.
  static final RegExp _ignoredWhitespace = RegExp(r'[ \t\n\r]');

  static final RegExp _trailingPadding = RegExp(r'=+$');

  /// Encodes [bytes] as base64url without padding.
  static String encode(Uint8List bytes) => base64Url.encode(bytes).replaceAll('=', '');

  /// Decodes a wire value. Returns null unless the input uses only the URL alphabet, has no padding, has a possible
  /// length, and re-encodes to exactly the same string (so non-zero trailing bits are rejected). The empty string
  /// decodes to an empty array. Null for a null input.
  static Uint8List? decodeStrict(String? value) {
    if (value == null || !_hasOnlyUrlAlphabet(value) || value.length % 4 == 1) return null;

    final Uint8List bytes;
    try {
      bytes = base64Url.decode(_padded(value));
    } on FormatException {
      return null;
    }
    if (encode(bytes) != value) return null;
    return bytes;
  }

  /// Decodes a value read from a KeePass entry. Accepts the URL or the standard alphabet, with or without padding,
  /// and ignores space, tab, LF and CR inside the value as .NET does. Returns null if the value cannot be decoded.
  static Uint8List? decodeLenient(String? value) {
    if (value == null || value.length % 4 == 1) return null;

    // The padding is computed from the length as it was read, including any whitespace, as in the C# code.
    final swapped = value.replaceAll('-', '+').replaceAll('_', '/');
    final standard = swapped.replaceAll(_trailingPadding, '');
    final padded = standard + '=' * ((4 - standard.length % 4) % 4);
    return _decodeStandardIgnoringTrailingBits(padded.replaceAll(_ignoredWhitespace, ''));
  }

  /// Standard-alphabet base64 decoding that, like .NET's, ignores non-zero trailing bits (`A+` and `A/` both give 0x03).
  /// Dart's `base64.decode` rejects them, which would make the lenient decoder stricter than the C# one.
  /// Returns null for a length that is not a multiple of four, a `=` anywhere but the last two characters, or any
  /// character outside the standard alphabet.
  static Uint8List? _decodeStandardIgnoringTrailingBits(String text) {
    if (text.length % 4 != 0) return null;

    var body = text;
    var pads = 0;
    while (pads < 2 && body.endsWith('=')) {
      body = body.substring(0, body.length - 1);
      pads++;
    }

    final out = BytesBuilder(copy: false);
    var buffer = 0; // holds the bits not yet written out: fewer than 8 between characters
    var bits = 0;
    for (final unit in body.codeUnits) {
      final value = _standardSextet(unit);
      if (value < 0) return null;
      buffer = (buffer << 6) | value;
      bits += 6;
      if (bits >= 8) {
        bits -= 8;
        out.addByte((buffer >> bits) & 0xff);
        buffer &= (1 << bits) - 1;
      }
    }
    return out.toBytes();
  }

  // The 6-bit value of a standard-alphabet character, or -1.
  static int _standardSextet(int unit) {
    if (unit >= 0x41 && unit <= 0x5a) return unit - 0x41; // A-Z
    if (unit >= 0x61 && unit <= 0x7a) return unit - 0x61 + 26; // a-z
    if (unit >= 0x30 && unit <= 0x39) return unit - 0x30 + 52; // 0-9
    if (unit == 0x2b) return 62; // +
    if (unit == 0x2f) return 63; // /
    return -1;
  }

  /// Converts base64url text to standard base64 with padding, without validating it: `-` and `_` become `+` and `/`,
  /// any `=` is removed, and the padding is recalculated. Used by the importer, which must not change what it accepts.
  static String toStandardBase64(String value) {
    final standard = value.replaceAll('-', '+').replaceAll('_', '/').replaceAll('=', '');
    return standard.padRight(standard.length + (4 - standard.length % 4) % 4, '=');
  }

  /// Compares two byte arrays by content. Null never equals anything, not even another null.
  static bool bytesEqual(Uint8List? left, Uint8List? right) {
    if (left == null || right == null || left.length != right.length) return false;
    for (var i = 0; i < left.length; i++) {
      if (left[i] != right[i]) return false;
    }
    return true;
  }

  static bool _hasOnlyUrlAlphabet(String value) => _urlAlphabetOnly.hasMatch(value);

  // The value with the padding that `base64Url.decode` needs. The value has no padding and no other `=` at this point.
  static String _padded(String value) => value + '=' * ((4 - value.length % 4) % 4);
}
