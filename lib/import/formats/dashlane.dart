import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_exceptions.dart';
import 'package:keevault/import/import_format.dart';
import 'package:keevault/import/input/csv_reader.dart';
import 'package:keevault/import/input/import_input.dart';
import 'package:keevault/import/mapping/urls.dart';

const _groupSecureNotes = 'Secure notes';
const _groupPayments = 'Payments';
const _groupIds = 'IDs';
const _groupPersonalInfo = 'Personal info';

/// The CSV files of Dashlane's export zip. Each file is identified by its header, not its name.
enum _DashlaneCsv { credentials, secureNotes, payments, ids, personalInfo }

final _isoDatePattern = RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$');

/// Dashlane: the export zip of CSV files, any one CSV file from it, and the legacy JSON export that Kee Vault 1 read.
/// The encrypted `.dash` archive is recognised and refused.
class DashlaneFormat extends ImportFormat {
  DashlaneFormat();

  @override
  ImportFormatId get id => ImportFormatId.dashlane;

  @override
  List<String> get fileExtensions => const ['zip', 'csv', 'json'];

  @override
  ImportDetection detect(ImportInput input) {
    if (input.extension == 'dash') return ImportDetection.maybe;
    if (input.isZip) return _detectZip(input);
    if (input.looksBinary) return ImportDetection.no;
    final text = input.text.trimLeft();
    return text.startsWith('{') ? _detectJson(text) : _detectCsv(input);
  }

  @override
  Future<ImportBatch> parse(ImportInput input, {String? password}) async {
    input.checkLimits();
    if (input.extension == 'dash') throw const ImportFormatException(ImportErrorCodes.dashlaneEncrypted);
    if (input.isZip) return _parseZip(input);
    if (input.looksBinary) throw const ImportFormatException(ImportErrorCodes.dashlaneEncrypted);
    final text = input.text.trimLeft();
    return text.startsWith('{') ? _parseJson(input, text) : _parseCsv(input);
  }
}

// Detection

ImportDetection _detectZip(ImportInput input) {
  final archive = input.zip;
  if (archive == null) return ImportDetection.no;
  for (final csv in _zipCsvFiles(archive)) {
    final CsvTable table;
    try {
      table = readCsv(csv.text);
    } on ImportFormatException {
      continue;
    }
    if (_identify(table) != null) return ImportDetection.yes;
  }
  return ImportDetection.no;
}

ImportDetection _detectCsv(ImportInput input) {
  final CsvTable table;
  try {
    table = readCsv(input.text);
  } on ImportFormatException {
    return ImportDetection.no;
  }
  final kind = _identify(table);
  if (kind == null) return ImportDetection.no;
  // username + password + title/url alone is also the shape of other CSV exports (Apple, generic), so it is only a
  // maybe. Dashlane's credentials file always has at least one of these extra columns.
  if (kind == _DashlaneCsv.credentials && !_hasDashlaneCredentialColumns(table)) return ImportDetection.maybe;
  return ImportDetection.yes;
}

ImportDetection _detectJson(String text) {
  final Object? root;
  try {
    root = jsonDecode(text);
  } on FormatException {
    return ImportDetection.no;
  }
  if (root is Map<String, Object?> && (root.containsKey('AUTHENTIFIANT') || root.containsKey('SECURENOTE'))) {
    return ImportDetection.yes;
  }
  return ImportDetection.no;
}

bool _hasDashlaneCredentialColumns(CsvTable table) =>
    table.hasColumn('username2') ||
    table.hasColumn('username3') ||
    table.hasColumn('otpSecret') ||
    table.hasColumn('otpUrl') ||
    table.hasColumn('category');

/// Identifies one of Dashlane's CSV files by its columns (case-insensitive). Null when it is none of them.
_DashlaneCsv? _identify(CsvTable table) {
  bool has(String column) => table.hasColumn(column);

  if (has('username') && has('password') && (has('title') || has('url'))) return _DashlaneCsv.credentials;
  if (has('title') && has('note') && !has('password')) return _DashlaneCsv.secureNotes;
  if (has('type') &&
      (has('account_name') || has('cc_number') || has('card_number') || has('account_number') || has('iban'))) {
    return _DashlaneCsv.payments;
  }
  if (has('type') && has('number')) return _DashlaneCsv.ids;
  if (has('type') && has('title')) return _DashlaneCsv.personalInfo;
  return null;
}

// Parsing

ImportBatch _parseCsv(ImportInput input) {
  final table = readCsv(input.text);
  final issues = [if (input.decoded.lossy) const ImportIssue(ImportIssueCodes.notUtf8)];
  if (table.headers.isEmpty) return ImportBatch(ImportFormatId.dashlane, issues: issues);

  final kind = _identify(table);
  if (kind == null) throw const ImportFormatException(ImportErrorCodes.unrecognised);

  final batch = ImportBatch(ImportFormatId.dashlane, issues: issues);
  _addTable(batch, kind, table, _baseName(input.name));
  return batch;
}

ImportBatch _parseZip(ImportInput input) {
  final archive = input.zip;
  if (archive == null) throw const ImportFormatException(ImportErrorCodes.notZip);

  final batch = ImportBatch(ImportFormatId.dashlane);
  var lossy = false;
  var recognised = 0;
  for (final csv in _zipCsvFiles(archive)) {
    if (csv.decoded.lossy) lossy = true;
    final table = readCsv(csv.text);
    final kind = _identify(table);
    if (kind == null) {
      _skipUnknownFile(batch, table, csv.name);
      continue;
    }
    recognised++;
    _addTable(batch, kind, table, csv.name);
  }
  if (recognised == 0) throw const ImportFormatException(ImportErrorCodes.unrecognised);
  if (lossy) batch.issues.insert(0, const ImportIssue(ImportIssueCodes.notUtf8));
  return batch;
}

/// The `.csv` files of a zip, skipping folders, hidden files and macOS metadata. Each is returned as its own input.
Iterable<ImportInput> _zipCsvFiles(Archive archive) sync* {
  for (final file in archive) {
    if (!file.isFile) continue;
    if (file.name.startsWith('__MACOSX/')) continue;
    final base = _baseName(file.name);
    if (base.startsWith('.') || !base.toLowerCase().endsWith('.csv')) continue;
    yield ImportInput(base, file.content);
  }
}

void _skipUnknownFile(ImportBatch batch, CsvTable table, String name) {
  final rows = table.rows.where((row) => !row.isEmpty).length;
  if (rows == 0) return;
  batch.skip(ImportIssueCodes.skippedUnsupported, count: rows);
  batch.issues.add(ImportIssue(ImportIssueCodes.skippedUnsupported, detail: name));
}

void _addTable(ImportBatch batch, _DashlaneCsv kind, CsvTable table, String source) {
  switch (kind) {
    case _DashlaneCsv.credentials:
      _credentials(batch, table, source);
    case _DashlaneCsv.secureNotes:
      _secureNotes(batch, table, source);
    case _DashlaneCsv.payments:
      _payments(batch, table, source);
    case _DashlaneCsv.ids:
      _ids(batch, table, source);
    case _DashlaneCsv.personalInfo:
      _personalInfo(batch, table, source);
  }
  for (final issue in table.issues) {
    batch.issues.add(ImportIssue(issue.code, row: issue.row, detail: source));
  }
}

void _credentials(ImportBatch batch, CsvTable table, String source) {
  for (final row in table.rows) {
    if (row.isEmpty) continue;
    final username = table.text(row, 'username');
    final mapped = mapUrls([table.text(row, 'url')]);
    final category = table.text(row, 'category');
    final item = ImportedItem(
      title: table.text(row, 'title') ?? '',
      username: username,
      password: _rawIfNotBlank(table.value(row, 'password')),
      notes: _rawIfNotBlank(table.value(row, 'note')),
      urls: [?mapped.primary, ...mapped.extra],
      androidPackages: mapped.androidPackages,
      otp: table.text(row, 'otpUrl') ?? table.text(row, 'otpSecret'),
      groupPath: [?category],
      sourceId: _rowId(source, row),
    );
    for (final (column, name) in [('username2', 'Username 2'), ('username3', 'Username 3')]) {
      final value = table.text(row, column);
      if (value != null && value != username) item.fields.add(ImportedField(name, value));
    }
    batch.items.add(item);
  }
}

void _secureNotes(ImportBatch batch, CsvTable table, String source) {
  for (final row in table.rows) {
    if (row.isEmpty) continue;
    batch.items.add(
      ImportedItem(
        title: table.text(row, 'title') ?? '',
        notes: _rawIfNotBlank(table.value(row, 'note')),
        groupPath: const [_groupSecureNotes],
        kind: ImportItemKind.note,
        sourceId: _rowId(source, row),
      ),
    );
  }
}

void _payments(ImportBatch batch, CsvTable table, String source) {
  for (final row in table.rows) {
    if (row.isEmpty) continue;
    final type = table.text(row, 'type')?.toLowerCase();
    final sourceId = _rowId(source, row);
    if (type == 'credit_card') {
      batch.items.add(_creditCard(table, row, sourceId));
    } else if (type == 'bank') {
      batch.items.add(_bankAccount(table, row, sourceId));
    } else {
      // Other payment types keep every column, so nothing is lost.
      final title = table.text(row, 'account_name');
      batch.items.add(
        ImportedItem(
          title: title ?? type ?? 'Payment',
          groupPath: const [_groupPayments],
          kind: ImportItemKind.other,
          sourceId: sourceId,
          fields: _others(table, row, {'type', 'account_name'}),
        ),
      );
    }
  }
}

ImportedItem _creditCard(CsvTable table, CsvRow row, String sourceId) {
  final expiry = _expiry(table, row);
  final item = ImportedItem(
    title: table.text(row, 'account_name') ?? 'Credit card',
    groupPath: const [_groupPayments],
    kind: ImportItemKind.card,
    sourceId: sourceId,
    fields: _present([
      _named(table, row, 'account_holder', 'Cardholder'),
      _named(table, row, 'cc_number', 'Card number', protected: true),
      expiry,
      _named(table, row, 'code', 'Security code', protected: true),
    ]),
  );
  item.fields.addAll(
    _others(table, row, {
      'type',
      'account_name',
      'account_holder',
      'cc_number',
      'code',
      if (expiry != null) ...['expiration_month', 'expiration_year'],
    }),
  );
  return item;
}

ImportedItem _bankAccount(CsvTable table, CsvRow row, String sourceId) {
  final item = ImportedItem(
    title: table.text(row, 'account_name') ?? 'Bank account',
    groupPath: const [_groupPayments],
    kind: ImportItemKind.bankAccount,
    sourceId: sourceId,
    fields: _present([
      _named(table, row, 'account_holder', 'Account holder'),
      _named(table, row, 'account_number', 'Account number', protected: true),
      _named(table, row, 'routing_number', 'Routing number'),
      _named(table, row, 'issuing_bank', 'Bank'),
      _named(table, row, 'country', 'Country'),
    ]),
  );
  item.fields.addAll(
    _others(table, row, {
      'type',
      'account_name',
      'account_holder',
      'account_number',
      'routing_number',
      'issuing_bank',
      'country',
    }),
  );
  return item;
}

void _ids(ImportBatch batch, CsvTable table, String source) {
  for (final row in table.rows) {
    if (row.isEmpty) continue;
    final type = table.text(row, 'type');
    final name = table.text(row, 'name');
    final number = table.text(row, 'number');
    final item = ImportedItem(
      title: type == null ? (name ?? '') : (name == null ? type : '$name $type'),
      groupPath: const [_groupIds],
      kind: ImportItemKind.identity,
      sourceId: _rowId(source, row),
      fields: [
        if (number != null) ImportedField(type == null ? 'Number' : _numberLabel(type), number, protected: true),
      ],
    );
    item.fields.addAll(_others(table, row, {'type', 'name', 'number'}));
    batch.items.add(item);
  }
}

/// One identity per `type`, with the values of every row of that type as fields in file order.
void _personalInfo(ImportBatch batch, CsvTable table, String source) {
  final byType = <String, ImportedItem>{};
  for (final row in table.rows) {
    if (row.isEmpty) continue;
    final type = table.text(row, 'type');
    if (type == null) {
      batch.skip(ImportIssueCodes.skippedUnsupported);
      continue;
    }
    final item = byType.putIfAbsent(
      type.toLowerCase(),
      () => ImportedItem(
        title: _label(type),
        groupPath: const [_groupPersonalInfo],
        kind: ImportItemKind.identity,
        sourceId: _rowId(source, row),
      ),
    );
    item.fields.addAll(_others(table, row, {'type'}));
  }
  batch.items.addAll(byType.values.where((item) => item.fields.isNotEmpty));
}

ImportBatch _parseJson(ImportInput input, String text) {
  final Object? root;
  try {
    root = jsonDecode(text);
  } on FormatException {
    throw const ImportFormatException(ImportErrorCodes.unrecognised);
  }
  if (root is! Map<String, Object?>) throw const ImportFormatException(ImportErrorCodes.unrecognised);

  final batch = ImportBatch(
    ImportFormatId.dashlane,
    issues: [if (input.decoded.lossy) const ImportIssue(ImportIssueCodes.notUtf8)],
  );
  var lists = 0;
  for (final entry in root.entries) {
    final value = entry.value;
    if (value is! List) continue;
    lists++;
    switch (entry.key) {
      case 'AUTHENTIFIANT':
        _jsonLogins(batch, value);
      case 'SECURENOTE':
        _jsonSecureNotes(batch, value);
      default:
        _jsonOther(batch, entry.key, value);
    }
  }
  if (lists == 0) throw const ImportFormatException(ImportErrorCodes.unrecognised);
  return batch;
}

/// As Kee Vault 1 read them: `login` is the username, `domain` or `url` the site.
void _jsonLogins(ImportBatch batch, List<Object?> list) {
  for (var i = 0; i < list.length; i++) {
    final source = 'AUTHENTIFIANT entry ${i + 1}';
    final obj = list[i];
    if (obj is! Map<String, Object?>) {
      batch.skip(ImportIssueCodes.skippedUnsupported);
      continue;
    }
    final login = _jsonText(obj['login']);
    final secondary = _jsonText(obj['secondaryLogin']);
    final email = _jsonText(obj['email']);
    final category = _jsonText(obj['category']);
    final mapped = mapUrls([_jsonText(obj['domain']), _jsonText(obj['url'])]);
    final item = ImportedItem(
      title: _jsonText(obj['title']) ?? '',
      username: login,
      password: _jsonRaw(obj['password']),
      notes: _jsonRaw(obj['note']),
      urls: [?mapped.primary, ...mapped.extra],
      androidPackages: mapped.androidPackages,
      otp: _jsonText(obj['otpSecret']),
      groupPath: [?category],
      sourceId: source,
      fields: [
        if (secondary != null && secondary != login) ImportedField('Secondary login', secondary),
        if (email != null && email != login) ImportedField('Email', email),
      ],
    );
    if (_isEmptyItem(item)) continue;
    batch.items.add(item);
  }
}

void _jsonSecureNotes(ImportBatch batch, List<Object?> list) {
  for (var i = 0; i < list.length; i++) {
    final obj = list[i];
    if (obj is! Map<String, Object?>) {
      batch.skip(ImportIssueCodes.skippedUnsupported);
      continue;
    }
    final item = ImportedItem(
      title: _jsonText(obj['title']) ?? '',
      notes: _jsonRaw(obj['content']) ?? _jsonRaw(obj['note']),
      groupPath: const [_groupSecureNotes],
      kind: ImportItemKind.note,
      sourceId: 'SECURENOTE entry ${i + 1}',
    );
    if (_isEmptyItem(item)) continue;
    batch.items.add(item);
  }
}

/// Any other top-level array: one note per object, its scalar values as custom fields, grouped under the key.
void _jsonOther(ImportBatch batch, String key, List<Object?> list) {
  for (var i = 0; i < list.length; i++) {
    final obj = list[i];
    if (obj is! Map<String, Object?>) {
      batch.skip(ImportIssueCodes.skippedUnsupported);
      continue;
    }
    final fields = <ImportedField>[];
    for (final entry in obj.entries) {
      final value = _jsonText(entry.value);
      if (value != null) fields.add(ImportedField(entry.key, value));
    }
    if (fields.isEmpty) continue;
    batch.items.add(
      ImportedItem(
        title: _jsonText(obj['title']) ?? _jsonText(obj['name']) ?? key,
        groupPath: [key],
        kind: ImportItemKind.note,
        fields: fields,
        sourceId: '$key entry ${i + 1}',
      ),
    );
  }
}

// Field helpers

/// The value of a scalar JSON value, trimmed. Null for null, empty, and nested objects or arrays.
String? _jsonText(Object? value) {
  final text = switch (value) {
    String s => s,
    num n => '$n',
    bool b => '$b',
    _ => null,
  };
  if (text == null) return null;
  final trimmed = text.trim();
  return trimmed.isEmpty ? null : trimmed;
}

/// Like [_jsonText] but keeps the text as written (passwords, notes).
String? _jsonRaw(Object? value) {
  if (value is String) return value.trim().isEmpty ? null : value;
  return _jsonText(value);
}

bool _isEmptyItem(ImportedItem item) =>
    item.title.isEmpty &&
    item.username == null &&
    item.password == null &&
    item.notes == null &&
    item.urls.isEmpty &&
    item.otp == null &&
    item.fields.isEmpty;

/// The value as in the file (not trimmed), or null when it is blank.
String? _rawIfNotBlank(String? raw) => raw == null || raw.trim().isEmpty ? null : raw;

/// A field from one column, or null when the column is absent or empty.
ImportedField? _named(CsvTable table, CsvRow row, String column, String name, {bool protected = false}) {
  final value = table.text(row, column);
  return value == null ? null : ImportedField(name, value, protected: protected);
}

List<ImportedField> _present(Iterable<ImportedField?> fields) => [for (final field in fields) ?field];

/// `MM/YYYY` from `expiration_month` and `expiration_year`, or null unless both are present.
ImportedField? _expiry(CsvTable table, CsvRow row) {
  final month = table.text(row, 'expiration_month');
  final year = table.text(row, 'expiration_year');
  if (month == null || year == null) return null;
  final monthNumber = int.tryParse(month);
  final paddedMonth = monthNumber == null ? month : monthNumber.toString().padLeft(2, '0');
  return ImportedField('Expiry', '$paddedMonth/$year');
}

/// Every other non-empty column of the row as a field, in file order. Columns in [handled] (lower case) are skipped.
List<ImportedField> _others(CsvTable table, CsvRow row, Set<String> handled) {
  final out = <ImportedField>[];
  for (var i = 0; i < table.headers.length; i++) {
    final header = table.headers[i];
    if (handled.contains(header.toLowerCase())) continue;
    var value = row.values[i].trim();
    if (value.isEmpty) continue;
    if (header.toLowerCase().contains('date')) value = _isoDate(value);
    out.add(ImportedField(header.isEmpty ? 'Column ${i + 1}' : _label(header), value));
  }
  return out;
}

/// `2020-1-5` becomes `2020-01-05`. Anything else is returned unchanged.
String _isoDate(String value) {
  final match = _isoDatePattern.firstMatch(value);
  if (match == null) return value;
  return '${match.group(1)}-${match.group(2)!.padLeft(2, '0')}-${match.group(3)!.padLeft(2, '0')}';
}

/// `passport` becomes `Passport number`; `social_security` becomes `Social security number`.
String _numberLabel(String type) {
  final label = _label(type);
  return label.toLowerCase().endsWith('number') ? label : '$label number';
}

/// `date_of_birth` becomes `Date of birth`.
String _label(String raw) {
  final spaced = raw.replaceAll('_', ' ').trim();
  if (spaced.isEmpty) return raw;
  return spaced[0].toUpperCase() + spaced.substring(1);
}

String _rowId(String source, CsvRow row) => '$source row ${row.number}';

/// The last path segment, for both `/` and `\` separators.
String _baseName(String path) {
  final slash = path.lastIndexOf('/');
  final backslash = path.lastIndexOf('\\');
  return path.substring((slash > backslash ? slash : backslash) + 1);
}
