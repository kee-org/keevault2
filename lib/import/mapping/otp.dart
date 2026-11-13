import 'package:base32/base32.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/otpauth.dart';

/// The result of normalising one OTP value from a source file.
class OtpMapping {
  /// A validated `otpauth://` URI, or null when the value was not recognised.
  final String? uri;

  /// The trimmed input, when it could not be turned into a valid URI. The caller keeps it in a protected custom
  /// field so nothing is lost.
  final String? unrecognised;

  /// [ImportIssueCodes.otpNotRecognised] or [ImportIssueCodes.steamOtp], or null when there is no issue.
  final String? issueCode;

  const OtpMapping({this.uri, this.unrecognised, this.issueCode});
}

/// Turns a raw OTP value into a validated `otpauth://totp/` URI.
///
/// - An existing `otpauth://` URI is kept (trimmed) when [OtpAuth] accepts it.
/// - `steam://` values cannot be represented, so they are returned unrecognised with [ImportIssueCodes.steamOtp].
/// - Anything else is treated as a base32 secret (spaces, hyphens, lower case and padding are tolerated). The URI
///   is labelled `issuer:account`, using [fallbackHost] as the issuer when [issuer] is missing.
OtpMapping normaliseOtp(String raw, {String? issuer, String? account, String? fallbackHost}) {
  final value = raw.trim();
  if (value.isEmpty) return const OtpMapping();

  final lower = value.toLowerCase();
  if (lower.startsWith('otpauth://')) {
    final uri = Uri.tryParse(value);
    if (uri != null && _isValid(uri)) return OtpMapping(uri: value);
    return OtpMapping(unrecognised: value, issueCode: ImportIssueCodes.otpNotRecognised);
  }

  if (lower.startsWith('steam://')) {
    return OtpMapping(unrecognised: value, issueCode: ImportIssueCodes.steamOtp);
  }

  final secret = value.replaceAll(RegExp(r'[\s-]'), '').toUpperCase().replaceAll(RegExp(r'=+$'), '');
  if (!_isPlausibleBase32Secret(secret)) {
    return OtpMapping(unrecognised: value, issueCode: ImportIssueCodes.otpNotRecognised);
  }

  final issuerName = _nonEmpty(issuer) ?? _nonEmpty(fallbackHost);
  final accountName = _nonEmpty(account);
  final labelParts = [
    if (issuerName != null) Uri.encodeComponent(issuerName),
    if (accountName != null) Uri.encodeComponent(accountName),
  ];
  final label = labelParts.isEmpty ? 'Imported' : labelParts.join(':');
  final issuerParam = issuerName == null ? '' : '&issuer=${Uri.encodeComponent(issuerName)}';
  final built = 'otpauth://totp/$label?secret=$secret$issuerParam';

  final uri = Uri.tryParse(built);
  if (uri != null && _isValid(uri)) return OtpMapping(uri: built);
  return OtpMapping(unrecognised: value, issueCode: ImportIssueCodes.otpNotRecognised);
}

String? _nonEmpty(String? s) {
  final t = s?.trim();
  return (t == null || t.isEmpty) ? null : t;
}

/// At least 8 base32 characters (about 40 bits) and decodable.
bool _isPlausibleBase32Secret(String secret) {
  if (secret.length < 8) return false;
  try {
    base32.decode(secret);
    return true;
  } catch (_) {
    return false;
  }
}

bool _isValid(Uri uri) {
  try {
    OtpAuth.fromUri(uri);
    return true;
  } catch (_) {
    return false;
  }
}
