import 'dart:convert';

final _hexAndDashes = RegExp(r'^[0-9a-fA-F-]+$');
final _trailingPadding = RegExp(r'=+$');
final _whitespace = RegExp(r'\s');

/// The credential id as unpadded base64url.
///
/// A UUID or other hex string (32 hex digits once the dashes are removed) is decoded from hex first. This is what
/// KeePassXC's Bitwarden reader does. Anything else is assumed to be base64url already, and only its padding is removed.
String credentialIdToBase64Url(String id) {
  final trimmed = id.trim();
  if (_hexAndDashes.hasMatch(trimmed)) {
    final hex = trimmed.replaceAll('-', '');
    if (hex.length == 32) {
      final bytes = [for (var i = 0; i < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)];
      return base64UrlEncode(bytes).replaceAll(_trailingPadding, '');
    }
  }
  return trimmed.replaceAll(_trailingPadding, '');
}

/// A PKCS#8 private key as PEM text, for the KeePassXC `KPEX_PASSKEY_PRIVATE_KEY_PEM` attribute.
///
/// [key] is base64 or base64url of the DER bytes, or PEM already (returned trimmed). Null when [key] is missing or empty.
String? pkcs8PemFromBase64(String? key) {
  final trimmed = key?.trim();
  if (trimmed == null || trimmed.isEmpty) return null;
  if (trimmed.startsWith('-----BEGIN')) return trimmed;
  final base64 = trimmed.replaceAll(_whitespace, '').replaceAll('-', '+').replaceAll('_', '/').replaceAll('=', '');
  if (base64.isEmpty) return null;
  final padded = base64.padRight(base64.length + (4 - base64.length % 4) % 4, '=');
  final lines = [
    for (var i = 0; i < padded.length; i += 64) padded.substring(i, i + 64 > padded.length ? padded.length : i + 64),
  ];
  return '-----BEGIN PRIVATE KEY-----\n${lines.join('\n')}\n-----END PRIVATE KEY-----';
}
