import 'dart:typed_data';

/// What kind of item a source entry represents. Parsers map their own types onto these.
enum ImportItemKind { login, note, card, identity, bankAccount, document, sshKey, wifi, other }

/// Stable ids for the supported import formats. [key] is used in routes and analytics.
enum ImportFormatId {
  csv('csv'),
  chrome('chrome'),
  firefox('firefox'),
  apple('apple'),
  lastpass('lastpass'),
  dashlane('dashlane'),
  onepassword('1password'),
  bitwarden('bitwarden');

  const ImportFormatId(this.key);

  final String key;

  static ImportFormatId? fromKey(String key) {
    for (final id in values) {
      if (id.key == key) return id;
    }
    return null;
  }
}

/// A custom field of an imported item, in source order.
class ImportedField {
  final String name;
  final String value;
  final bool protected;

  const ImportedField(this.name, this.value, {this.protected = false});
}

/// A previous password of an item, with the time it was replaced when the source knows it.
class ImportedPasswordHistory {
  final String password;
  final DateTime? time;

  const ImportedPasswordHistory(this.password, {this.time});
}

/// A file attached to an item.
class ImportedAttachment {
  final String name;
  final Uint8List bytes;

  ImportedAttachment(this.name, this.bytes);
}

/// A passkey (WebAuthn credential) of an item, in the form KeePassXC stores it. Any source can supply one.
///
/// The KeePassXC encoding (`KPEX_PASSKEY_*` attributes) is done by the builder, not by the parser.
class ImportedPasskey {
  /// Already base64url, without padding. See `credentialIdToBase64Url` in mapping/passkeys.dart.
  final String credentialId;

  /// Complete PEM text (`-----BEGIN PRIVATE KEY-----` ... ). See `pkcs8PemFromBase64` in mapping/passkeys.dart.
  final String privateKeyPem;

  /// The relying party id, usually a domain.
  final String relyingParty;
  final String? username;

  /// Passed through unchanged from the source, as KeePassXC does.
  final String? userHandle;

  const ImportedPasskey({
    required this.credentialId,
    required this.privateKeyPem,
    required this.relyingParty,
    this.username,
    this.userHandle,
  });
}

/// A per-row or per-item warning, or a file-level warning. [detail] must never contain secrets.
class ImportIssue {
  final String code;
  final int? row;
  final String? detail;

  const ImportIssue(this.code, {this.row, this.detail});
}

/// Stable issue codes. The UI maps these to localised messages.
abstract final class ImportIssueCodes {
  static const notUtf8 = 'notUtf8';
  static const rowTooShort = 'rowTooShort';
  static const rowTooLong = 'rowTooLong';
  static const otpNotRecognised = 'otpNotRecognised';
  static const urlNotRecognised = 'urlNotRecognised';
  static const htmlEntitiesDecoded = 'htmlEntitiesDecoded';
  static const skippedEmptyRow = 'skippedEmptyRow';
  static const skippedFirefoxAccount = 'skippedFirefoxAccount';
  static const skippedTrashed = 'skippedTrashed';
  static const skippedPasskey = 'skippedPasskey';
  static const skippedUnsupported = 'skippedUnsupported';
  static const passkeyKept = 'passkeyKept';
  static const steamOtp = 'steamOtp';
  static const iosAppDropped = 'iosAppDropped';
  static const formFillProfiles = 'formFillProfiles';
  static const largeAttachments = 'largeAttachments';
  static const controlCharsRemoved = 'controlCharsRemoved';

  /// An sshKey item's private key could not be converted to a KeeAgent key (encrypted, unsupported, or needs async
  /// reading). The string field is still imported. The detail is the item's sourceId.
  static const sshKeyNotConverted = 'sshKeyNotConverted';
}

/// One item from a source file, in a neutral form that holds only plain Dart data.
///
/// [sourceId] is for messages only (for example, quoting a row). It is never stored in the vault.
class ImportedItem {
  String title;
  String? username;
  String? password;
  String? notes;

  /// In source order, first is the primary.
  List<String> urls;

  /// Package names already extracted from Android app URLs.
  List<String> androidPackages;

  /// Raw OTP value as found in the source. It is normalised by the builder.
  String? otp;

  /// Empty means the top of the import group.
  List<String> groupPath;
  List<String> tags;
  bool favourite;
  bool archived;
  DateTime? created;
  DateTime? modified;
  List<ImportedField> fields;
  List<ImportedPasswordHistory> passwordHistory;
  List<ImportedAttachment> attachments;

  /// Passkeys in source order. The builder stores the first on the entry and each further one on its own entry.
  List<ImportedPasskey> passkeys;

  /// The HTTP authentication realm, stored in the entry's browser settings (not as a field). Null when there is none.
  String? httpRealm;
  ImportItemKind kind;

  /// Identifies the source row or item for messages only. Never stored in the vault.
  String? sourceId;

  ImportedItem({
    this.title = '',
    this.username,
    this.password,
    this.notes,
    List<String>? urls,
    List<String>? androidPackages,
    this.otp,
    List<String>? groupPath,
    List<String>? tags,
    this.favourite = false,
    this.archived = false,
    this.created,
    this.modified,
    List<ImportedField>? fields,
    List<ImportedPasswordHistory>? passwordHistory,
    List<ImportedAttachment>? attachments,
    List<ImportedPasskey>? passkeys,
    this.httpRealm,
    this.kind = ImportItemKind.login,
    this.sourceId,
  }) : urls = urls ?? [],
       androidPackages = androidPackages ?? [],
       groupPath = groupPath ?? [],
       tags = tags ?? [],
       fields = fields ?? [],
       passwordHistory = passwordHistory ?? [],
       attachments = attachments ?? [],
       passkeys = passkeys ?? [];
}

/// The result of parsing one file: the items, the warnings and what was skipped.
class ImportBatch {
  final ImportFormatId format;
  final List<ImportedItem> items;

  /// Per-row and per-item warnings, skipped items with a reason, and file-level warnings.
  final List<ImportIssue> issues;

  /// Trashed items, passkeys, unsupported types and empty rows.
  int skippedCount;

  /// Count of skipped items per reason code.
  final Map<String, int> skippedReasons;

  ImportBatch(
    this.format, {
    List<ImportedItem>? items,
    List<ImportIssue>? issues,
    this.skippedCount = 0,
    Map<String, int>? skippedReasons,
  }) : items = items ?? [],
       issues = issues ?? [],
       skippedReasons = skippedReasons ?? {};

  /// Counts one skipped item under [reasonCode].
  void skip(String reasonCode, {int count = 1}) {
    skippedCount += count;
    skippedReasons[reasonCode] = (skippedReasons[reasonCode] ?? 0) + count;
  }
}
