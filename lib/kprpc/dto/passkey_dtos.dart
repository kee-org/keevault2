/// Wire shapes of the passkey methods (plan 14.2; port of KeePassRPC `Models/DataExchange/V2/PasskeyDtos.cs`).
///
/// Member names are the C# field names, camelCase. Binary values are base64url without padding and are checked by the
/// service, not here. A null member is omitted on export and read as null on import (see `json_support.dart`).
///
/// A request that has a member of the wrong JSON type throws a [FormatException] that names the member, never its
/// value. The service turns that into `PASSKEY_INVALID_ARGUMENT`.
library;

import 'package:keevault/kprpc/dto/json_support.dart';

/// `PasskeyFindRequest`. A null or empty [credentialIds] means every passkey for [rpId]. A null or empty [dbFileName]
/// means the vault.
class PasskeyFindRequest {
  PasskeyFindRequest.fromJson(Map<String, dynamic> json) : this._read(KprpcJsonReader('PasskeyFindRequest', json));

  PasskeyFindRequest._read(KprpcJsonReader r)
    : rpId = r.string('rpId'),
      origin = r.string('origin'),
      credentialIds = r.stringList('credentialIds'),
      dbFileName = r.string('dbFileName');

  final String? rpId;
  final String? origin;
  final List<String>? credentialIds;
  final String? dbFileName;
}

/// `PasskeyCreateRequest`.
class PasskeyCreateRequest {
  PasskeyCreateRequest.fromJson(Map<String, dynamic> json) : this._read(KprpcJsonReader('PasskeyCreateRequest', json));

  PasskeyCreateRequest._read(KprpcJsonReader r)
    : requestId = r.string('requestId'),
      dbFileName = r.string('dbFileName'),
      parentGroupUuid = r.string('parentGroupUuid'),
      existingEntryUuid = r.string('existingEntryUuid'),
      mediation = r.string('mediation'),
      rpId = r.string('rpId'),
      rpName = r.string('rpName'),
      userHandle = r.string('userHandle'),
      userName = r.string('userName'),
      userDisplayName = r.string('userDisplayName'),
      origin = r.string('origin'),
      challenge = r.string('challenge'),
      clientDataJson = r.string('clientDataJson'),
      excludeCredentialIds = r.stringList('excludeCredentialIds'),
      uv = r.string('uv');

  final String? requestId;
  final String? dbFileName;
  final String? parentGroupUuid;
  final String? existingEntryUuid;

  /// `null` (normal), or `"conditional"` (F4): an automatic upgrade that needs [existingEntryUuid] and sets no UP flag.
  /// Any other value is refused by the service as `PASSKEY_INVALID_ARGUMENT`.
  final String? mediation;
  final String? rpId;
  final String? rpName;
  final String? userHandle;
  final String? userName;
  final String? userDisplayName;
  final String? origin;
  final String? challenge;
  final String? clientDataJson;
  final List<String>? excludeCredentialIds;
  final String? uv;
}

/// `RemovePasskey` request (section 2b of the V2 contract). [mode] is `passkey` or `entry`; anything else is refused by
/// the service as `PASSKEY_INVALID_ARGUMENT`.
class PasskeyRemoveRequest {
  PasskeyRemoveRequest.fromJson(Map<String, dynamic> json) : this._read(KprpcJsonReader('PasskeyRemoveRequest', json));

  PasskeyRemoveRequest._read(KprpcJsonReader r)
    : requestId = r.string('requestId'),
      dbFileName = r.string('dbFileName'),
      entryUuid = r.string('entryUuid'),
      credentialId = r.string('credentialId'),
      mode = r.string('mode');

  final String? requestId;
  final String? dbFileName;
  final String? entryUuid;
  final String? credentialId;
  final String? mode;
}

/// `SignalPasskeys` request (section 4 of the V2 contract, F6). [kind] is `unknownCredential`, `allAcceptedCredentials` or
/// `currentUserDetails`; anything else is refused by the service as `PASSKEY_INVALID_ARGUMENT`. Which of the optional
/// members a kind needs is checked by the service.
class PasskeySignalRequest {
  PasskeySignalRequest.fromJson(Map<String, dynamic> json) : this._read(KprpcJsonReader('PasskeySignalRequest', json));

  PasskeySignalRequest._read(KprpcJsonReader r)
    : requestId = r.string('requestId'),
      rpId = r.string('rpId'),
      origin = r.string('origin'),
      kind = r.string('kind'),
      credentialId = r.string('credentialId'),
      userHandle = r.string('userHandle'),
      acceptedCredentialIds = r.stringList('acceptedCredentialIds'),
      name = r.string('name'),
      displayName = r.string('displayName');

  final String? requestId;
  final String? rpId;
  final String? origin;
  final String? kind;
  final String? credentialId;
  final String? userHandle;
  final List<String>? acceptedCredentialIds;
  final String? name;
  final String? displayName;
}

/// `Entry2.passkey` (section 2a of the V2 contract): the passkey of a full v2 entry, for clients that have
/// `KPRPC_FEATURE_PASSKEYS`. It holds no key material. [siteUnknown] is the site-unknown marker (false until it
/// exists).
class EntryPasskeySummary implements KprpcJsonObject {
  const EntryPasskeySummary({
    required this.rpId,
    required this.userName,
    required this.credentialId,
    required this.siteUnknown,
  });

  factory EntryPasskeySummary.fromJson(Map<String, dynamic> json) {
    final r = KprpcJsonReader('EntryPasskeySummary', json);
    return EntryPasskeySummary(
      rpId: r.string('rpId') ?? '',
      userName: r.string('userName') ?? '',
      credentialId: r.string('credentialId') ?? '',
      siteUnknown: r.boolean('siteUnknown') ?? false,
    );
  }

  final String rpId;
  final String userName;

  /// The credential id, canonical base64url without padding, as FindPasskeys gives it.
  final String credentialId;
  final bool siteUnknown;

  @override
  Map<String, dynamic> toJson() => {
    'rpId': rpId,
    'userName': userName,
    'credentialId': credentialId,
    'siteUnknown': siteUnknown,
  };
}

/// `PasskeyAssertionRequest`.
class PasskeyAssertionRequest {
  PasskeyAssertionRequest.fromJson(Map<String, dynamic> json)
    : this._read(KprpcJsonReader('PasskeyAssertionRequest', json));

  PasskeyAssertionRequest._read(KprpcJsonReader r)
    : requestId = r.string('requestId'),
      dbFileName = r.string('dbFileName'),
      entryUuid = r.string('entryUuid'),
      credentialId = r.string('credentialId'),
      rpId = r.string('rpId'),
      origin = r.string('origin'),
      challenge = r.string('challenge'),
      clientDataJson = r.string('clientDataJson'),
      uv = r.string('uv'),
      includeUserHandle = r.boolean('includeUserHandle') ?? false;

  final String? requestId;
  final String? dbFileName;
  final String? entryUuid;
  final String? credentialId;
  final String? rpId;
  final String? origin;
  final String? challenge;
  final String? clientDataJson;
  final String? uv;
  final bool includeUserHandle;
}

/// `PasskeyInfo`: one matching passkey. It never holds the private key or anything derived from it.
class PasskeyInfo implements KprpcJsonObject {
  const PasskeyInfo({
    required this.entryUuid,
    required this.dbFileName,
    required this.dbName,
    required this.groupPath,
    required this.title,
    required this.username,
    required this.credentialId,
    required this.rpId,
    required this.createdAt,
    required this.lastUsedAt,
    required this.backupEligible,
    required this.alg,
  });

  final String entryUuid;
  final String dbFileName;
  final String dbName;
  final String groupPath;
  final String title;
  final String username;
  final String credentialId;
  final String rpId;

  /// ISO 8601 UTC (`yyyy-MM-ddTHH:mm:ssZ`), or null.
  final String? createdAt;

  /// ISO 8601 UTC (`yyyy-MM-ddTHH:mm:ssZ`), or null.
  final String? lastUsedAt;
  final bool backupEligible;

  /// The COSE algorithm of the stored key (V2-C2). `-7` (ES256) today, because the store lists only P-256 keys.
  final int alg;

  @override
  Map<String, dynamic> toJson() => kprpcJsonMap({
    'entryUuid': entryUuid,
    'dbFileName': dbFileName,
    'dbName': dbName,
    'groupPath': groupPath,
    'title': title,
    'username': username,
    'credentialId': credentialId,
    'rpId': rpId,
    'createdAt': createdAt,
    'lastUsedAt': lastUsedAt,
    'backupEligible': backupEligible,
    'alg': alg,
  });
}

/// `PasskeyDbInfo`: one database that was searched.
class PasskeyDbInfo implements KprpcJsonObject {
  const PasskeyDbInfo({
    required this.dbFileName,
    required this.dbName,
    required this.canCreate,
    required this.userVerification,
  });

  final String dbFileName;
  final String dbName;
  final bool canCreate;

  /// The user verification methods available for this database (V2-C2). Always `[]` today.
  final List<String> userVerification;

  @override
  Map<String, dynamic> toJson() => kprpcJsonMap({
    'dbFileName': dbFileName,
    'dbName': dbName,
    'canCreate': canCreate,
    'userVerification': userVerification,
  });
}

/// `PasskeyCapabilities`: what the server can do with passkeys now (V2-C2, `GetPasskeyCapabilities`). A member that is
/// missing means "not available": the extension reads a missing `userVerification` as `[]` and a missing `algorithms`
/// as `[-7]`.
class PasskeyCapabilities implements KprpcJsonObject {
  const PasskeyCapabilities({required this.userVerification, required this.algorithms});

  /// The user verification methods this server can perform now. Always `[]` today (F9 is not built).
  final List<String> userVerification;

  /// The COSE algorithms this server can create and sign with. Always contains -7. Today exactly `[-7]`.
  final List<int> algorithms;

  @override
  Map<String, dynamic> toJson() => {'userVerification': userVerification, 'algorithms': algorithms};
}

/// `PasskeyFindResponse`.
class PasskeyFindResponse implements KprpcJsonObject {
  const PasskeyFindResponse({required this.passkeys, required this.databases});

  final List<PasskeyInfo> passkeys;
  final List<PasskeyDbInfo> databases;

  @override
  Map<String, dynamic> toJson() => {
    'passkeys': [for (final passkey in passkeys) passkey.toJson()],
    'databases': [for (final database in databases) database.toJson()],
  };
}

/// `PasskeyCreateResponse`.
class PasskeyCreateResponse implements KprpcJsonObject {
  const PasskeyCreateResponse({
    required this.credentialId,
    required this.attestationObject,
    required this.entryUuid,
    required this.dbFileName,
  });

  final String credentialId;
  final String attestationObject;
  final String entryUuid;
  final String dbFileName;

  @override
  Map<String, dynamic> toJson() => kprpcJsonMap({
    'credentialId': credentialId,
    'attestationObject': attestationObject,
    'entryUuid': entryUuid,
    'dbFileName': dbFileName,
  });
}

/// `PasskeyAssertionResponse`. [userHandle] is null unless the request asked for it.
class PasskeyAssertionResponse implements KprpcJsonObject {
  const PasskeyAssertionResponse({
    required this.credentialId,
    required this.authenticatorData,
    required this.signature,
    required this.credentialPublicKey,
    this.userHandle,
  });

  final String credentialId;
  final String authenticatorData;
  final String signature;

  /// base64url of the 77-byte ES256 COSE_Key derived from the stored private key; never stored. The extension verifies the
  /// signature with it before the page sees the result.
  final String credentialPublicKey;
  final String? userHandle;

  @override
  Map<String, dynamic> toJson() => kprpcJsonMap({
    'credentialId': credentialId,
    'authenticatorData': authenticatorData,
    'signature': signature,
    'credentialPublicKey': credentialPublicKey,
    'userHandle': userHandle,
  });
}
