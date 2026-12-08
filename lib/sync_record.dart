import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'vault_backend/user.dart';

/// What this device last synchronised with the server: the server copy's ETag and version id, and a hash of its bytes.
///
/// Only a change made elsewhere should make the app download and merge the server's copy. A copy that is byte for
/// byte the one this device last uploaded or downloaded is not a change, however its ETag compares: merging it again
/// would at best waste time and at worst (with changes open) show "Save needed" for changes that do not exist, which is
/// how saving used to go round in circles.
abstract final class SyncRecord {
  static String _key(User user, String name) => 'user.${user.email}.$name';

  /// The form in which ETags are compared and stored: without the quotes and any weak validator prefix (`W/`) that
  /// servers and HTTP stacks add or keep inconsistently, as Kee Vault 1 did
  static String normaliseEtag(String etag) {
    var value = etag.trim();
    if (value.startsWith('W/')) value = value.substring(2);
    return value.replaceAll('"', '');
  }

  /// Whether two ETags name the same version
  static bool sameEtag(String? a, String? b) => a != null && b != null && normaliseEtag(a) == normaliseEtag(b);

  static String contentHash(Uint8List bytes) => sha256.convert(bytes).toString();

  static String? lastEtag(SharedPreferences prefs, User user) {
    try {
      return prefs.getString(_key(user, 'lastRemoteEtag'));
    } on Exception {
      return null;
    }
  }

  /// Records that the server's copy is now [bytes], with [etag] and [versionId] when they are known
  static Future<void> remember(
    SharedPreferences prefs,
    User user, {
    required String? etag,
    required String? versionId,
    required Uint8List bytes,
  }) async {
    if (etag != null) await prefs.setString(_key(user, 'lastRemoteEtag'), normaliseEtag(etag));
    if (versionId != null) await prefs.setString(_key(user, 'lastRemoteVersionId'), versionId);
    await prefs.setString(_key(user, 'lastRemoteSha256'), contentHash(bytes));
  }

  /// Whether [bytes] are exactly the server copy this device last synchronised with
  static bool isLastSynchronised(SharedPreferences prefs, User user, Uint8List bytes) {
    String? hash;
    try {
      hash = prefs.getString(_key(user, 'lastRemoteSha256'));
    } on Exception {
      return false;
    }
    return hash != null && hash == contentHash(bytes);
  }
}
