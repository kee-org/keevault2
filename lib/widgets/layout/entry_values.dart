import 'package:collection/collection.dart';
import 'package:kdbx/kdbx.dart';

import '../../model/entry.dart';
import '../../otpauth.dart';

/// The values that can be copied from an entry without opening it.
class EntryValues {
  const EntryValues({required this.username, required this.password, required this.url, this.totpUri});

  final String username;
  final String password;
  final String url;

  /// The `otpauth:` URI, if the entry has a one-time password
  final String? totpUri;

  factory EntryValues.fromKdbx(KdbxEntry entry) {
    String text(KdbxKey key) => entry.getString(key)?.getText() ?? '';
    return EntryValues(
      username: text(KdbxKeyCommon.USER_NAME),
      password: text(KdbxKeyCommon.PASSWORD),
      url: text(KdbxKeyCommon.URL),
      // The view model also understands the TOTP formats of other KeePass apps
      totpUri: EditEntryViewModel.fromKdbxEntry(entry).fields.firstWhereOrNull((f) => f.isTotp)?.textValue,
    );
  }

  /// Includes changes that have not been saved yet
  factory EntryValues.fromViewModel(EditEntryViewModel entry) {
    String text(KdbxKey key) => entry.fields.firstWhereOrNull((f) => f.key == key)?.textValue ?? '';
    return EntryValues(
      username: text(KdbxKeyCommon.USER_NAME),
      password: text(KdbxKeyCommon.PASSWORD),
      url: text(KdbxKeyCommon.URL),
      totpUri: entry.fields.firstWhereOrNull((f) => f.isTotp)?.textValue,
    );
  }

  /// The code valid now, or null if there is no one-time password or it cannot be understood
  String? totpCode({DateTime? now}) {
    final uri = totpUri;
    if (uri == null || !uri.startsWith(OtpAuth.URI_PREFIX)) return null;
    try {
      return OtpAuth.fromUri(Uri.parse(uri)).currentCode(now: now);
    } on Exception {
      return null;
    }
  }

  /// A URL that can be opened in a browser, adding https:// when the entry holds just a host name
  Uri? get launchableUri {
    final text = url.trim();
    if (text.isEmpty) return null;
    final uri = Uri.tryParse(text.contains('://') ? text : 'https://$text');
    return uri != null && (uri.scheme == 'http' || uri.scheme == 'https') && uri.host.isNotEmpty ? uri : null;
  }
}
