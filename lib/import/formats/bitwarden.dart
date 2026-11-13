import 'dart:convert';

import 'package:keevault/import/formats/bitwarden_crypto.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_exceptions.dart';
import 'package:keevault/import/import_format.dart';
import 'package:keevault/import/input/csv_reader.dart';
import 'package:keevault/import/input/import_input.dart';
import 'package:keevault/import/mapping/passkeys.dart';
import 'package:keevault/import/mapping/text_clean.dart';
import 'package:keevault/import/mapping/urls.dart';

/// Bitwarden exports: unencrypted JSON, password-protected JSON, personal CSV and organisation CSV.
class BitwardenFormat extends ImportFormat {
  BitwardenFormat();

  @override
  ImportFormatId get id => ImportFormatId.bitwarden;

  @override
  List<String> get fileExtensions => const ['json', 'csv'];

  @override
  ImportDetection detect(ImportInput input) {
    try {
      final text = input.text.trim();
      if (text.startsWith('{')) {
        final json = _jsonObject(text);
        if (json == null) return ImportDetection.no;
        return _isBitwardenJson(json) ? ImportDetection.yes : ImportDetection.no;
      }
      return _isBitwardenCsv(readCsv(input.text)) ? ImportDetection.yes : ImportDetection.no;
    } on ImportFormatException {
      return ImportDetection.no;
    }
  }

  @override
  bool needsPassword(ImportInput input) {
    final json = _jsonObject(input.text.trim());
    return json != null && _isPasswordProtected(json);
  }

  /// Argon2 (kdfType 1) must run on the calling isolate, see [ImportFormat.useIsolate].
  @override
  bool useIsolate(ImportInput input) {
    final json = _jsonObject(input.text.trim());
    return !(json != null && _isPasswordProtected(json) && json['kdfType'] == 1);
  }

  @override
  Future<ImportBatch> parse(ImportInput input, {String? password}) async {
    input.checkLimits();
    final json = _jsonObject(input.text.trim());
    final ImportBatch batch;
    if (json != null) {
      if (json['encrypted'] == true) {
        if (!_isPasswordProtected(json)) {
          throw const ImportFormatException(ImportErrorCodes.bitwardenAccountRestricted);
        }
        if (password == null) throw const ImportPasswordRequired();
        final inner = _jsonObject((await decryptBitwardenExport(json, password)).trim());
        if (inner == null || inner['encrypted'] == true || inner['items'] is! List) {
          throw const ImportFormatException(ImportErrorCodes.unrecognised, detail: 'corrupt');
        }
        batch = parseBitwardenJsonData(inner);
      } else {
        if (json['items'] is! List) {
          throw const ImportFormatException(ImportErrorCodes.unrecognised);
        }
        batch = parseBitwardenJsonData(json);
      }
    } else {
      final table = readCsv(input.text);
      if (!_isBitwardenCsv(table)) {
        throw const ImportFormatException(ImportErrorCodes.unrecognised);
      }
      batch = _parseCsv(table);
    }
    if (input.decoded.lossy) {
      batch.issues.insert(0, const ImportIssue(ImportIssueCodes.notUtf8));
    }
    return batch;
  }
}

/// Converts the decoded map of an unencrypted Bitwarden JSON export (`folders`, `collections` and `items`) to a batch.
///
/// Items in the trash (`deletedDate` set) are skipped and counted. Secret values are protected
ImportBatch parseBitwardenJsonData(Map<String, dynamic> data) {
  final batch = ImportBatch(ImportFormatId.bitwarden);

  // Folder and collection ids to group paths. Both kinds of id are unique, so one map serves both.
  final paths = <String, List<String>>{};
  for (final folder in _maps(data['folders'])) {
    final id = _str(folder['id']);
    if (id != null) paths[id] = _splitPath(_str(folder['name']));
  }
  for (final collection in _maps(data['collections'])) {
    final id = _str(collection['id']);
    if (id != null) paths[id] = _splitPath(_str(collection['name']));
  }

  var iosDropped = 0;
  var index = 0;
  final rawItems = data['items'] is List ? data['items'] as List<dynamic> : const <dynamic>[];
  for (final raw in rawItems) {
    index++;
    if (raw is! Map<String, dynamic>) continue;
    final sourceId = 'item $index';
    if (raw['deletedDate'] != null) {
      batch.skip(ImportIssueCodes.skippedTrashed);
      continue;
    }

    final kind = switch (raw['type']) {
      1 => ImportItemKind.login,
      2 => ImportItemKind.note,
      3 => ImportItemKind.card,
      4 => ImportItemKind.identity,
      5 => ImportItemKind.sshKey,
      _ => ImportItemKind.other,
    };
    final item = ImportedItem(
      title: _str(raw['name']) ?? '',
      notes: _nonEmpty(_str(raw['notes'])),
      favourite: raw['favorite'] == true,
      groupPath: _groupFor(raw, paths),
      created: _date(raw['creationDate']),
      modified: _date(raw['revisionDate']),
      kind: kind,
      sourceId: sourceId,
    );

    for (final field in _maps(raw['fields'])) {
      final type = field['type'];
      if (type == 3) continue; // Linked to another field: the value lives on the item, so there is nothing to keep.
      final name = _str(field['name'])?.trim();
      var value = _str(field['value']) ?? '';
      if (type == 2) value = value.trim() == 'true' ? 'true' : 'false';
      if (value.trim().isEmpty) continue;
      item.fields.add(ImportedField((name == null || name.isEmpty) ? 'Field' : name, value, protected: type == 1));
    }

    for (final history in _maps(raw['passwordHistory'])) {
      final password = _str(history['password']);
      if (password == null || password.isEmpty) continue;
      item.passwordHistory.add(ImportedPasswordHistory(password, time: _date(history['lastUsedDate'])));
    }

    final login = _map(raw['login']);
    if (login != null) {
      item.username = _nonEmpty(_str(login['username']));
      item.password = _nonEmptyRaw(_str(login['password']));

      final mapped = mapUrls([for (final uri in _maps(login['uris'])) _str(uri['uri'])]);
      iosDropped += mapped.iosAppsDropped;
      item.urls = [if (mapped.primary != null) mapped.primary!, ...mapped.extra];
      item.androidPackages = mapped.androidPackages;

      final totp = _str(login['totp'])?.trim();
      if (totp != null && totp.isNotEmpty) {
        if (totp.toLowerCase().startsWith('steam://')) {
          item.fields.add(ImportedField('TOTP (Steam)', totp, protected: true));
          batch.issues.add(ImportIssue(ImportIssueCodes.steamOtp, detail: sourceId));
        } else {
          item.otp = totp;
        }
      }

      // Every credential is kept. The builder stores them in KeePassXC's attributes.
      final credentials = login['fido2Credentials'];
      if (credentials is List) {
        for (final raw in credentials) {
          final credential = _map(raw);
          final passkey = credential == null ? null : _passkeyOf(credential);
          if (passkey == null) {
            batch.issues.add(ImportIssue(ImportIssueCodes.skippedPasskey, detail: sourceId));
          } else {
            item.passkeys.add(passkey);
          }
        }
      }
    }

    switch (kind) {
      case ImportItemKind.card:
        _addCard(item, _map(raw['card']));
      case ImportItemKind.identity:
        _addIdentity(item, _map(raw['identity']));
      case ImportItemKind.sshKey:
        _addSshKey(item, _map(raw['sshKey']));
      default:
        break;
    }

    batch.items.add(item);
  }

  if (iosDropped > 0) {
    batch.issues.add(ImportIssue(ImportIssueCodes.iosAppDropped, detail: '$iosDropped'));
  }
  return batch;
}

ImportBatch _parseCsv(CsvTable table) {
  final batch = ImportBatch(ImportFormatId.bitwarden, issues: [...table.issues]);
  var iosDropped = 0;

  for (final row in table.rows) {
    if (row.isEmpty) continue;
    final sourceId = 'row ${row.number}';

    // A personal export has `folder`; an organisation export has `collections`, of which the first is used.
    final folder = table.text(row, 'folder');
    final collections = table.text(row, 'collections');
    final groupSource = folder ?? _firstPart(collections);

    final type = (table.text(row, 'type') ?? '').toLowerCase();
    final item = ImportedItem(
      title: table.text(row, 'name') ?? '',
      notes: _nonEmpty(table.value(row, 'notes')),
      favourite: table.text(row, 'favorite') == '1',
      groupPath: _splitPath(groupSource),
      kind: type == 'login' ? ImportItemKind.login : ImportItemKind.note,
      sourceId: sourceId,
    );

    if (item.kind == ImportItemKind.login) {
      item.username = table.text(row, 'login_username');
      item.password = _nonEmptyRaw(table.value(row, 'login_password'));
    }

    final mapped = mapUrls(normaliseLineEndings(table.value(row, 'login_uri') ?? '').split(RegExp(r'[,\n]')));
    iosDropped += mapped.iosAppsDropped;
    item.urls = [if (mapped.primary != null) mapped.primary!, ...mapped.extra];
    item.androidPackages = mapped.androidPackages;

    final totp = table.text(row, 'login_totp');
    if (totp != null) {
      if (totp.toLowerCase().startsWith('steam://')) {
        item.fields.add(ImportedField('TOTP (Steam)', totp, protected: true));
        batch.issues.add(ImportIssue(ImportIssueCodes.steamOtp, detail: sourceId));
      } else {
        item.otp = totp;
      }
    }

    // `name: value` lines. `name:` with nothing after it is an empty value and is dropped; a line with no separator at
    // all is kept whole as the value of a field called 'Field' so that no text is lost.
    for (final line in normaliseLineEndings(table.value(row, 'fields') ?? '').split('\n')) {
      if (line.trim().isEmpty) continue;
      final separator = line.indexOf(': ');
      if (separator < 0) {
        if (line.trimRight().endsWith(':')) continue;
        item.fields.add(ImportedField('Field', line.trim()));
        continue;
      }
      final name = line.substring(0, separator).trim();
      final value = line.substring(separator + 2).trim();
      if (value.isEmpty) continue;
      item.fields.add(ImportedField(name.isEmpty ? 'Field' : name, value));
    }

    batch.items.add(item);
  }

  if (iosDropped > 0) {
    batch.issues.add(ImportIssue(ImportIssueCodes.iosAppDropped, detail: '$iosDropped'));
  }
  return batch;
}

/// Card fields: cardholder, brand, number (protected), expiry as MM/YYYY and security code (protected).
void _addCard(ImportedItem item, Map<String, dynamic>? card) {
  if (card == null) return;
  final month = _str(card['expMonth'])?.trim() ?? '';
  final year = _str(card['expYear'])?.trim() ?? '';
  final paddedMonth = month.length == 1 ? '0$month' : month;
  final expiry = [paddedMonth, year].where((part) => part.isNotEmpty).join('/');

  _addField(item, 'Cardholder', _str(card['cardholderName']));
  _addField(item, 'Brand', _str(card['brand']));
  _addField(item, 'Card number', _str(card['number']), protected: true);
  _addField(item, 'Expiry', expiry);
  _addField(item, 'Security code', _str(card['code']), protected: true);
}

/// Identity fields. Address lines are joined with newlines; city, state, postal code and country share one line.
void _addIdentity(ImportedItem item, Map<String, dynamic>? identity) {
  if (identity == null) return;
  String? field(String key) => _str(identity[key]);

  _addField(item, 'Title', field('title'));
  _addField(item, 'First name', field('firstName'));
  _addField(item, 'Middle name', field('middleName'));
  _addField(item, 'Last name', field('lastName'));
  _addField(item, 'Username', field('username'));
  _addField(item, 'Company', field('company'));
  _addField(item, 'Email', field('email'));
  _addField(item, 'Phone', field('phone'));
  _addField(item, 'SSN', field('ssn'), protected: true);
  _addField(item, 'Passport number', field('passportNumber'), protected: true);
  _addField(item, 'License number', field('licenseNumber'), protected: true);

  final streets = _present([field('address1'), field('address2'), field('address3')]);
  final locality = _present([field('city'), field('state'), field('postalCode'), field('country')]);
  final address = [...streets, if (locality.isNotEmpty) locality.join(', ')];
  if (address.isNotEmpty) item.fields.add(ImportedField('Address', address.join('\n')));
}

void _addSshKey(ImportedItem item, Map<String, dynamic>? key) {
  if (key == null) return;
  _addField(item, 'Public key', _str(key['publicKey']));
  _addField(item, 'Private key', _str(key['privateKey']), protected: true);
  _addField(item, 'Fingerprint', _str(key['keyFingerprint']));
}

/// Adds a custom field unless the value is missing or blank.
void _addField(ImportedItem item, String name, String? value, {bool protected = false}) {
  if (value == null || value.trim().isEmpty) return;
  item.fields.add(ImportedField(name, value, protected: protected));
}

/// The group of an item: its folder, else the first of its collections that is known, else the top of the import.
List<String> _groupFor(Map<String, dynamic> raw, Map<String, List<String>> paths) {
  final folderId = _str(raw['folderId']);
  if (folderId != null && paths.containsKey(folderId)) return List.of(paths[folderId]!);
  for (final id in _strings(raw['collectionIds'])) {
    final path = paths[id];
    if (path != null) return List.of(path);
  }
  return [];
}

/// `Home/Network` becomes `['Home', 'Network']`. Parts are trimmed and empty parts dropped.
List<String> _splitPath(String? name) {
  if (name == null) return [];
  return [
    for (final part in name.split('/'))
      if (part.trim().isNotEmpty) part.trim(),
  ];
}

/// The first non-empty comma-separated part, or null.
String? _firstPart(String? commaSeparated) {
  if (commaSeparated == null) return null;
  for (final part in commaSeparated.split(',')) {
    if (part.trim().isNotEmpty) return part.trim();
  }
  return null;
}

bool _isBitwardenJson(Map<String, dynamic> json) => json['encrypted'] == true || json['items'] is List;

bool _isPasswordProtected(Map<String, dynamic> json) =>
    json['encrypted'] == true && json['passwordProtected'] == true && json['salt'] is String;

/// Personal CSV has `folder`, organisation CSV has `collections` (both with `type`). Login columns are a strong sign too.
bool _isBitwardenCsv(CsvTable table) {
  if (!table.hasColumn('name')) return false;
  if (table.hasColumn('login_uri') || table.hasColumn('login_username')) return true;
  return (table.hasColumn('folder') || table.hasColumn('collections')) && table.hasColumn('type');
}

/// The decoded object when [trimmed] starts with `{` and is valid JSON, otherwise null.
Map<String, dynamic>? _jsonObject(String trimmed) {
  if (!trimmed.startsWith('{')) return null;
  try {
    final decoded = jsonDecode(trimmed);
    return decoded is Map<String, dynamic> ? decoded : null;
  } on FormatException {
    return null;
  }
}

Map<String, dynamic>? _map(Object? value) => value is Map<String, dynamic> ? value : null;

Iterable<Map<String, dynamic>> _maps(Object? value) =>
    value is List ? value.whereType<Map<String, dynamic>>() : const [];

Iterable<String> _strings(Object? value) => value is List ? value.whereType<String>() : const [];

/// Strings as they are, numbers as text, anything else null.
String? _str(Object? value) {
  if (value is String) return value;
  if (value is num) return value.toString();
  return null;
}

DateTime? _date(Object? value) {
  final text = _str(value);
  return text == null ? null : DateTime.tryParse(text)?.toUtc();
}

/// Trimmed, non-empty values in order.
List<String> _present(Iterable<String?> values) {
  final out = <String>[];
  for (final value in values) {
    final trimmed = value?.trim();
    if (trimmed != null && trimmed.isNotEmpty) out.add(trimmed);
  }
  return out;
}

/// The value when it is not blank, otherwise null. The value itself is kept as it is.
String? _nonEmptyRaw(String? value) => (value == null || value.trim().isEmpty) ? null : value;

/// The trimmed value when it is not blank, otherwise null.
String? _nonEmpty(String? value) {
  final trimmed = value?.trim();
  return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
}

/// A Bitwarden passkey as an [ImportedPasskey], or null when the key, the credential id or the relying party is missing.
ImportedPasskey? _passkeyOf(Map<String, dynamic> credential) {
  final credentialId = _nonEmpty(_str(credential['credentialId']));
  final privateKeyPem = pkcs8PemFromBase64(_str(credential['keyValue']));
  final relyingParty = _nonEmpty(_str(credential['rpId']));
  if (credentialId == null || privateKeyPem == null || relyingParty == null) return null;
  return ImportedPasskey(
    credentialId: credentialIdToBase64Url(credentialId),
    privateKeyPem: privateKeyPem,
    relyingParty: relyingParty,
    username: _nonEmpty(_str(credential['userName'])),
    userHandle: _nonEmptyRaw(_str(credential['userHandle'])),
  );
}
