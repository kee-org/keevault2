import 'base64url.dart';

/// The canonical clientDataJSON string for a same-origin WebAuthn ceremony. Port of KeePassRPC
/// `Passkeys/ClientDataCanonical.cs`.
///
/// It is built by concatenation with a fixed member order and no whitespace (plan sections 8.5 and 14.3). The server
/// builds the expected string the same way and compares it ordinally with what the extension sent (SI-4). Only
/// strictly validated characters are accepted, so no JSON escaping is ever needed.
class ClientDataCanonical {
  ClientDataCanonical._();

  static const String typeCreate = 'webauthn.create';
  static const String typeGet = 'webauthn.get';

  /// The canonical string. Throws [ArgumentError] for an unknown [type], a [challenge] that is not strict base64url
  /// (or is empty), or an [origin] that is empty or contains anything outside printable ASCII except `"` and `\`.
  static String build(String type, String challenge, String origin) {
    if (type != typeCreate && type != typeGet) {
      throw ArgumentError.value(type, 'type', 'Unknown WebAuthn ceremony type.');
    }
    if (challenge.isEmpty || Base64Url.decodeStrict(challenge) == null) {
      throw ArgumentError.value(challenge, 'challenge', 'The challenge must be strict base64url.');
    }
    if (!_isPlainAscii(origin)) {
      throw ArgumentError.value(origin, 'origin', 'The origin must be plain ASCII without quotes or backslashes.');
    }

    return '{"type":"$type",'
        '"challenge":"$challenge",'
        '"origin":"$origin",'
        '"crossOrigin":false}';
  }

  /// True only if [received] is ordinally equal to the canonical string. Null, and any input [build] rejects, is false.
  static bool matches(String? received, String type, String challenge, String origin) {
    if (received == null) return false;

    final String expected;
    try {
      expected = build(type, challenge, origin);
    } on ArgumentError {
      return false;
    }
    return received == expected;
  }

  static bool _isPlainAscii(String value) {
    if (value.isEmpty) return false;
    for (final unit in value.codeUnits) {
      if (unit < 0x21 || unit > 0x7e || unit == 0x22 || unit == 0x5c) return false;
    }
    return true;
  }
}
