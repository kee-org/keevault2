import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_exceptions.dart';
import 'package:keevault/import/input/import_input.dart';
import 'package:keevault/import/input/text_decoding.dart';
import 'package:keevault/import/mapping/urls.dart';

/// The 1PUX branch of the 1Password importer: a zip with `export.data` (JSON), optional `export.attributes` and
/// `files/<documentId>__<fileName>` attachments.
///
/// The JSON is read as plain maps and lists, so unknown keys are ignored and missing ones are treated as empty.
Future<ImportBatch> parse1pux(ImportInput input) async {
  input.checkLimits();
  final archive = input.zip;
  if (archive == null) throw const ImportFormatException(ImportErrorCodes.notZip);

  final dataFile = archive.findFile(_exportDataName);
  if (dataFile == null) {
    throw const ImportFormatException(ImportErrorCodes.unrecognised, detail: _exportDataName);
  }
  final Object? root;
  try {
    root = jsonDecode(decodeImportText(dataFile.content).text);
  } on FormatException {
    throw const ImportFormatException(ImportErrorCodes.unrecognised, detail: '$_exportDataName is not JSON');
  }
  if (root is! Map) {
    throw const ImportFormatException(ImportErrorCodes.unrecognised, detail: '$_exportDataName is not an object');
  }

  final parser = _OnePuxParser(archive, ImportBatch(ImportFormatId.onepassword));
  parser.parseAccounts(_list(root['accounts']));
  return parser.batch;
}

const _exportDataName = 'export.data';

/// Largest single field value kept. Larger values are skipped with an issue. Attachments are not limited this way.
const _maxFieldBytes = 1024 * 1024;

/// Largest number of items in one file.
const _maxItems = 50000;

const _enDash = '–';

/// Category uuid to item kind. Categories not listed here become [ImportItemKind.other].
const _kinds = <String, ImportItemKind>{
  '001': ImportItemKind.login,
  '005': ImportItemKind.login,
  '102': ImportItemKind.login,
  '109': ImportItemKind.login,
  '110': ImportItemKind.login,
  '112': ImportItemKind.login,
  '002': ImportItemKind.card,
  '101': ImportItemKind.bankAccount,
  '003': ImportItemKind.note,
  '100': ImportItemKind.note,
  '111': ImportItemKind.note,
  '113': ImportItemKind.note,
  '004': ImportItemKind.identity,
  '103': ImportItemKind.identity,
  '104': ImportItemKind.identity,
  '105': ImportItemKind.identity,
  '106': ImportItemKind.identity,
  '107': ImportItemKind.identity,
  '108': ImportItemKind.identity,
  '006': ImportItemKind.document,
  '114': ImportItemKind.sshKey,
};

/// Card field ids (1Password) to the consistent custom field names used by every importer.
const _cardFields = <String, ({String name, bool protected})>{
  'cardholder': (name: 'Cardholder', protected: false),
  'ccnum': (name: 'Card number', protected: true),
  'expiry': (name: 'Expiry', protected: false),
  'cvv': (name: 'Security code', protected: true),
  'type': (name: 'Brand', protected: false),
};

const _addressParts = ['street', 'city', 'zip', 'state', 'country'];

class _OnePuxParser {
  final Archive _archive;
  final ImportBatch batch;
  int _itemCount = 0;

  _OnePuxParser(this._archive, this.batch);

  void parseAccounts(List<Object?> accounts) {
    final multiple = accounts.length > 1;
    for (final account in accounts) {
      final attrs = _map(_map(account)['attrs']);
      final accountName = multiple ? _accountName(attrs) : null;
      for (final vault in _list(_map(account)['vaults'])) {
        final vaultMap = _map(vault);
        final vaultName = _text(_map(vaultMap['attrs'])['name']) ?? 'Vault';
        final base = [?accountName, vaultName];
        for (final item in _list(vaultMap['items'])) {
          _itemCount++;
          if (_itemCount > _maxItems) throw const ImportFormatException(ImportErrorCodes.tooLarge);
          _parseItem(_map(item), base);
        }
      }
    }
  }

  static String _accountName(Map<String, Object?> attrs) =>
      _text(attrs['accountName']) ?? _text(attrs['name']) ?? _text(attrs['email']) ?? 'Account';

  void _parseItem(Map<String, Object?> item, List<String> base) {
    if (item['trashed'] == true) {
      batch.skip(ImportIssueCodes.skippedTrashed);
      return;
    }

    final details = _map(item['details']);
    final overview = _map(item['overview']);
    final archived = item['state'] == 'archived';
    final kind = _kinds[_str(item['categoryUuid']) ?? ''] ?? ImportItemKind.other;

    final result = ImportedItem(
      title: _text(overview['title']) ?? '',
      groupPath: [...base, if (archived) 'Archive'],
      tags: _tags(overview['tags']),
      favourite: _num(item['favIndex']) == 1,
      archived: archived,
      created: _epochTime(item['createdAt']),
      modified: _epochTime(item['updatedAt']),
      kind: kind,
      sourceId: _str(item['uuid']),
    );

    final mapped = mapUrls([_str(overview['url']), for (final url in _list(overview['urls'])) _str(_map(url)['url'])]);
    if (mapped.iosAppsDropped > 0) {
      batch.issues.add(ImportIssue(ImportIssueCodes.iosAppDropped));
    }
    result.urls = [if (mapped.primary != null) mapped.primary!, ...mapped.extra];
    result.androidPackages = mapped.androidPackages;

    _parseLoginFields(_list(details['loginFields']), result);
    result.password ??= _str(details['password']);
    result.notes = _str(details['notesPlain']);

    for (final section in _list(details['sections'])) {
      final sectionMap = _map(section);
      final sectionTitle = _text(sectionMap['title']) ?? '';
      for (final field in _list(sectionMap['fields'])) {
        _parseSectionField(_map(field), sectionTitle, result);
      }
    }

    for (final entry in _list(details['passwordHistory'])) {
      final map = _map(entry);
      final password = _str(map['value']);
      if (password == null) continue;
      result.passwordHistory.add(ImportedPasswordHistory(password, time: _epochTime(map['time'])));
    }

    final documentAttributes = _map(details['documentAttributes']);
    _attach(result, _str(documentAttributes['documentId']), _text(documentAttributes['fileName']));

    batch.items.add(result);
  }

  void _parseLoginFields(List<Object?> loginFields, ImportedItem result) {
    for (final entry in loginFields) {
      final field = _map(entry);
      final value = _str(field['value']);
      if (value == null) continue;
      final designation = _str(field['designation']);
      if (designation == 'username' && result.username == null) {
        result.username = value;
        continue;
      }
      if (designation == 'password' && result.password == null) {
        result.password = value;
        continue;
      }
      final fieldType = _str(field['fieldType']);
      // A checkbox is only worth keeping when it is ticked.
      if (fieldType == 'C' && !_isTicked(value)) continue;
      final name = _text(field['name']) ?? _text(field['id']) ?? 'Field';
      _addField(result, name, value, protected: fieldType == 'P');
    }
  }

  void _parseSectionField(Map<String, Object?> field, String sectionTitle, ImportedItem result) {
    final value = _map(field['value']);
    if (value.isEmpty) return;
    final type = value.keys.first;
    final inner = value[type];
    final guarded = field['guarded'] == true;

    final title = _text(field['title']) ?? _text(field['id']) ?? 'Field';
    var name = sectionTitle.isEmpty ? title : '$sectionTitle $_enDash $title';
    var protected = guarded || type == 'concealed' || type == 'sshKey';

    if (result.kind == ImportItemKind.card) {
      final known = _cardFields[_str(field['id']) ?? ''];
      if (known != null) {
        name = known.name;
        protected = protected || known.protected;
      }
    }

    switch (type) {
      case 'totp':
        final raw = _str(inner);
        if (raw == null) return;
        if (result.otp == null) {
          result.otp = raw;
        } else {
          // A second TOTP secret cannot be the item's OTP, so it is kept as a protected field.
          _addField(result, name, raw, protected: true);
        }
      case 'file':
        final file = _map(inner);
        _attach(result, _str(file['documentId']), _text(file['fileName']));
      case 'date':
        final time = _epochTime(inner);
        if (time == null) return;
        _addField(result, name, _isoDate(time), protected: protected);
      case 'monthYear':
        final text = _monthYear(inner);
        if (text == null) return;
        _addField(result, name, text, protected: protected);
      case 'email':
        final email = _str(_map(inner)['email_address']);
        if (email == null) return;
        _addField(result, name, email, protected: protected);
      case 'address':
        final address = _addressLine(_map(inner));
        if (address == null) return;
        _addField(result, name, address, protected: protected);
      case 'sshKey':
        final key = _str(_map(_map(inner)['metadata'])['privateKey']);
        if (key == null) return;
        _addField(result, name, key, protected: true);
      default:
        // concealed, string, url, phone, menu, gender, creditCardNumber, creditCardType, and any other scalar.
        final text = _scalar(inner);
        if (text == null) return;
        _addField(result, name, text, protected: protected);
    }
  }

  void _addField(ImportedItem result, String name, String value, {required bool protected}) {
    if (_tooLarge(value)) {
      batch.issues.add(ImportIssue(ImportIssueCodes.skippedUnsupported, detail: 'field too large'));
      return;
    }
    result.fields.add(ImportedField(name, value, protected: protected));
  }

  void _attach(ImportedItem result, String? documentId, String? fileName) {
    if (documentId == null || fileName == null) return;
    final entry = _archive.findFile('files/${documentId}__$fileName');
    if (entry == null) {
      batch.issues.add(const ImportIssue(ImportIssueCodes.skippedUnsupported, detail: 'attachment missing'));
      return;
    }
    final Uint8List bytes = entry.content;
    result.attachments.add(ImportedAttachment(fileName, bytes));
  }
}

/// Epoch seconds, or milliseconds when the value has 13 or more digits. Null when missing or not a number.
DateTime? _epochTime(Object? value) {
  final number = _num(value);
  if (number == null) return null;
  final millis = number.abs() >= 1000000000000 ? number : number * 1000;
  return DateTime.fromMillisecondsSinceEpoch(millis.round(), isUtc: true);
}

String _isoDate(DateTime time) {
  final y = time.year.toString().padLeft(4, '0');
  final m = time.month.toString().padLeft(2, '0');
  final d = time.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

/// `YYYYMM` (as a number or a string) to `MM/YYYY`. Anything else is kept as the raw text.
String? _monthYear(Object? value) {
  final text = _scalar(value);
  if (text == null) return null;
  final number = int.tryParse(text);
  if (number == null || number < 100000 || number > 999912) return text;
  final year = number ~/ 100;
  final month = number % 100;
  if (month < 1 || month > 12) return text;
  return '${month.toString().padLeft(2, '0')}/$year';
}

String? _addressLine(Map<String, Object?> address) {
  final parts = [for (final key in _addressParts) ?_text(address[key])];
  return parts.isEmpty ? null : parts.join(', ');
}

/// A checkbox value that counts as ticked.
bool _isTicked(String value) {
  final text = value.trim().toLowerCase();
  return text.isNotEmpty && text != 'false' && text != 'no' && text != 'off' && text != '0';
}

bool _tooLarge(String value) {
  // Each character takes at most 3 bytes in the code units used here, so short values are never too large.
  if (value.length * 3 <= _maxFieldBytes) return false;
  return utf8.encode(value).length > _maxFieldBytes;
}

List<String> _tags(Object? value) {
  final tags = <String>[];
  for (final entry in _list(value)) {
    final tag = _text(entry);
    if (tag != null && !tags.contains(tag)) tags.add(tag);
  }
  return tags;
}

Map<String, Object?> _map(Object? value) => value is Map ? value.cast<String, Object?>() : const {};

List<Object?> _list(Object? value) => value is List ? value.cast<Object?>() : const [];

/// The value as text, unchanged (passwords keep their spaces), or null when it is blank or not a scalar.
String? _str(Object? value) {
  if (value is String) return value.trim().isEmpty ? null : value;
  if (value is num || value is bool) return value.toString();
  return null;
}

/// The value as trimmed text, or null when blank.
String? _text(Object? value) {
  final text = _str(value)?.trim();
  return (text == null || text.isEmpty) ? null : text;
}

/// A scalar as text. Maps with a single entry are not unwrapped here: callers pick the key they need.
String? _scalar(Object? value) => _str(value);

num? _num(Object? value) => value is num ? value : null;
