/// `Models/HibpStatus.cs`. Plain Dart, no `dart:io` and no Flutter.
///
/// Interprets the password status that the third-party KeePass plugin "HIBP Offline Check"
/// (github.com/mihaifm/HIBPOfflineCheck) stores in a custom string field on each entry. Kee Vault vaults are KDBX files
/// that may also be used with KeePass, so such a field can be present. Kee Vault never checks passwords itself: this
/// only reads the text the plugin wrote. Strictly read-only: nothing here writes to an entry or touches its
/// modification time.
///
/// KeePassRPC takes the field name and the two status texts from the HIBP plugin's own configuration
/// (`HibpStatus.ColumnNameConfigKey`, `InsecureTextConfigKey` and `SecureTextConfigKey` in the KeePass custom
/// configuration). Kee Vault has no such configuration, so the caller always uses the defaults; they remain parameters
/// here, as in C#, to keep the port faithful and testable.
class HibpStatus {
  const HibpStatus({this.leaked, this.count});

  /// No status recorded, or not one the plugin writes.
  static const none = HibpStatus();

  /// The plugin's default status field name ("Column name" setting).
  static const defaultColumnName = 'Have I been pwned?';

  /// The plugin's default status text for a pwned password ("InsecureText" setting).
  static const defaultPwnedText = 'Pwned';

  /// The plugin's default status text for a secure password ("SecureText" setting).
  static const defaultSecureText = 'Secure';

  /// True when the status says pwned, false when it says secure, null when there is no status or it is not one the
  /// plugin writes (for example "Excluded" or an error message).
  final bool? leaked;

  /// The breach count when the status is pwned and carries a count that fits in a 32-bit signed int, otherwise null.
  final int? count;

  /// With the plugin's BreachCountDetails option on (the default), a pwned status is followed by
  /// ` (password count: N)` where N is the number of breaches the password appeared in.
  static final _breachCountSuffix = RegExp(r'^\(\s*password count:\s*([0-9]+)\s*\)$', caseSensitive: false);

  static const _maxInt32 = 2147483647;

  /// `HibpStatus.Parse`. Interprets a status field value.
  ///
  /// [value] is the raw value of the status field (null or empty when the entry has no status). [pwnedText] and
  /// [secureText] are the configured texts, or null or blank for the plugin default.
  ///
  /// C# `Trim` and `IsNullOrWhiteSpace` use the Unicode white space set; Dart's `trim` and `\s` are close enough
  /// (they differ only for a few exotic separators), and case-insensitive comparison uses Dart's `toLowerCase` where C#
  /// uses ordinal upper-casing, which differs only for a few characters that no status text contains.
  static HibpStatus parse(String? value, {String? pwnedText, String? secureText}) {
    if (value == null || value.trim().isEmpty) return none;

    final text = value.trim();
    final pwned = (pwnedText == null || pwnedText.trim().isEmpty) ? defaultPwnedText : pwnedText.trim();
    final secure = (secureText == null || secureText.trim().isEmpty) ? defaultSecureText : secureText.trim();

    if (text.toLowerCase() == secure.toLowerCase()) return const HibpStatus(leaked: false);

    if (text.length < pwned.length || text.substring(0, pwned.length).toLowerCase() != pwned.toLowerCase()) {
      return none;
    }

    // The pwned text must be followed by nothing or by a parenthesised suffix, so that a value such as "Pwnedxyz" is
    // not mistaken for a pwned status.
    final suffix = text.substring(pwned.length).trim();
    if (suffix.isNotEmpty && suffix[0] != '(') return none;

    if (suffix.isEmpty) return const HibpStatus(leaked: true);

    final match = _breachCountSuffix.firstMatch(suffix);
    return HibpStatus(leaked: true, count: match == null ? null : _parseInt32(match.group(1)!));
  }

  /// `HibpStatus.ReadEntry`. Reads an entry's status field with [readString] (which returns null or an empty string
  /// when the entry has no such field) and interprets it. Read-only: the entry is not modified.
  ///
  /// [columnName] is the status field name, or null or blank for the plugin default.
  static HibpStatus readEntry(
    String? Function(String fieldName) readString, {
    String? columnName,
    String? pwnedText,
    String? secureText,
  }) {
    final fieldName = (columnName == null || columnName.trim().isEmpty) ? defaultColumnName : columnName;
    return parse(readString(fieldName), pwnedText: pwnedText, secureText: secureText);
  }

  /// C# `int.TryParse` with `NumberStyles.None` and the invariant culture, on a string of ASCII digits: null when the
  /// number does not fit in an int. The length check keeps the result the same where Dart ints are JavaScript numbers.
  static int? _parseInt32(String digits) {
    final significant = digits.replaceFirst(RegExp(r'^0+'), '');
    if (significant.length > 10) return null;
    final parsed = significant.isEmpty ? 0 : int.tryParse(significant);
    if (parsed == null || parsed > _maxInt32) return null;
    return parsed;
  }

  @override
  bool operator ==(Object other) => other is HibpStatus && other.leaked == leaked && other.count == count;

  @override
  int get hashCode => Object.hash(leaked, count);

  @override
  String toString() => 'HibpStatus(leaked: $leaked, count: $count)';
}
