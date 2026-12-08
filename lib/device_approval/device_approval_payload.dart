import 'package:keevault/device_approval/device_approval_relay.dart';

/// What an approved sign-in hands to the locked requester: the same values `QuickUnlocker` stores
/// (see `lib/credentials/expiring_cached_credential_hash.dart`) plus who they are for.
///
/// These are the vault credentials. Never log them, never show them, and never put them in a
/// `toString`. The requester checks [userId] and [emailHashed] before it uses anything else.
class DeviceApprovalPayload {
  final int v = 1;
  final String userId;
  final String emailHashed;
  final String kdbxBase64Hash;
  final String kdbxKdfCacheKey;
  final String kdbxKdfResultBase64;
  final String userPassKey;

  const DeviceApprovalPayload({
    required this.userId,
    required this.emailHashed,
    required this.kdbxBase64Hash,
    required this.kdbxKdfCacheKey,
    required this.kdbxKdfResultBase64,
    required this.userPassKey,
  });

  Map<String, dynamic> toJson() => {
    'v': v,
    'userId': userId,
    'emailHashed': emailHashed,
    'kdbxBase64Hash': kdbxBase64Hash,
    'kdbxKdfCacheKey': kdbxKdfCacheKey,
    'kdbxKdfResultBase64': kdbxKdfResultBase64,
    'userPassKey': userPassKey,
  };

  factory DeviceApprovalPayload.fromJson(Map<String, dynamic> json) {
    if (json['v'] != 1) {
      throw DeviceApprovalException('corrupt');
    }
    String field(String name) {
      final value = json[name];
      if (value is! String || value.isEmpty) {
        throw DeviceApprovalException('corrupt');
      }
      return value;
    }

    return DeviceApprovalPayload(
      userId: field('userId'),
      emailHashed: field('emailHashed'),
      kdbxBase64Hash: field('kdbxBase64Hash'),
      kdbxKdfCacheKey: field('kdbxKdfCacheKey'),
      kdbxKdfResultBase64: field('kdbxKdfResultBase64'),
      userPassKey: field('userPassKey'),
    );
  }

  // Deliberately has no secret content.
  @override
  String toString() => 'DeviceApprovalPayload(v: $v)';
}
