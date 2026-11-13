// Plain Dart (no dart:io, no Flutter), so it runs on every platform and is tested without a widget tree.

/// The most code points a sanitised client name keeps. KeePassRPC has no limit; this is an addition, because the name
/// is shown in the pairing dialog beside the secret pairing code and stored with the key.
const int kprpcClientNameMaxLength = 64;

/// The most code points a sanitised client description keeps. KeePassRPC has no limit; this is an addition for the
/// same reason as [kprpcClientNameMaxLength].
const int kprpcClientDescriptionMaxLength = 200;

// Anything that is not a letter, a decimal digit, a space or a hyphen-minus.
final RegExp _notNameCharacter = RegExp(r'[^\p{L}\p{Nd} \-]', unicode: true);

// Line breaks and tabs become a space instead of vanishing, so two lines do not run their words together. U+0085 is
// the "next line" control and U+2028 / U+2029 are the Unicode line and paragraph separators (categories Zl and Zp, so
// the "Other" pattern below would not remove them).
final RegExp _lineBreakOrTab = RegExp('[\\n\\r\\v\\f\\t\\u0085\\u2028\\u2029]', unicode: true);

// The Unicode "Other" category: control, format (bidirectional overrides, zero-width characters), surrogate (only an
// unpaired one can be matched), private use and unassigned code points.
final RegExp _otherCategory = RegExp(r'\p{C}', unicode: true);

final RegExp _whitespaceRun = RegExp(r'\s+', unicode: true);

/// The display name of a client, made safe to show beside a pairing code. It is the counterpart of
/// `AuthForm.SanitiseClientName` in KeePassRPC.
///
/// A [value] that is not a string gives ''. Otherwise only Unicode letters (`\p{L}`), decimal digits (`\p{Nd}`, which
/// is what C# `char.IsDigit` accepts), the space character (U+0020) and the hyphen-minus are kept. Everything else is
/// removed, including line breaks, punctuation, markup characters, emoji and bidirectional overrides. The result is
/// trimmed and capped at [kprpcClientNameMaxLength] code points (never splitting a surrogate pair). The result is empty
/// when nothing valid is left, and the UI then shows a caution in its place.
String kprpcSanitiseClientName(Object? value) {
  if (value is! String) return '';
  final kept = value.replaceAll(_notNameCharacter, '').trim();
  return _capCodePoints(kept, kprpcClientNameMaxLength).trim();
}

/// The description a client gave of itself, made safe to show beside a pairing code.
///
/// A [value] that is not a string gives ''. Every line break, tab and Unicode line or paragraph separator becomes a
/// space. Every other character in the Unicode "Other" category (`\p{C}`: control, format including bidirectional
/// overrides and zero-width characters, unpaired surrogates, private use and unassigned) is removed. Runs of whitespace
/// collapse to one space, and the result is trimmed and capped at [kprpcClientDescriptionMaxLength] code points (never
/// splitting a surrogate pair). Unlike a name, a description may keep punctuation. The result is empty when nothing is
/// left, and the UI then shows a caution in its place (`AuthForm` does the same for an empty description).
String kprpcSanitiseClientDescription(Object? value) {
  if (value is! String) return '';
  final text = value
      .replaceAll(_lineBreakOrTab, ' ')
      .replaceAll(_otherCategory, '')
      .replaceAll(_whitespaceRun, ' ')
      .trim();
  return _capCodePoints(text, kprpcClientDescriptionMaxLength).trim();
}

String _capCodePoints(String text, int maxCodePoints) {
  // Fast path: a string with no more UTF-16 units than the limit cannot have more code points than the limit.
  if (text.length <= maxCodePoints) return text;
  final runes = text.runes;
  if (runes.length <= maxCodePoints) return text;
  return String.fromCharCodes(runes.take(maxCodePoints));
}
