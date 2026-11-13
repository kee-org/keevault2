import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_exceptions.dart';
import 'package:keevault/import/import_format.dart';
import 'package:keevault/import/input/csv_reader.dart';
import 'package:keevault/import/input/import_input.dart';
import 'package:keevault/import/mapping/notes_kv.dart';
import 'package:keevault/import/mapping/text_clean.dart';
import 'package:keevault/import/mapping/urls.dart';

const _url = 'url';
const _username = 'username';
const _password = 'password';
const _totp = 'totp';
const _extra = 'extra';
const _name = 'name';
const _grouping = 'grouping';
const _fav = 'fav';
const _profileName = 'profilename';

/// Columns that must be present for the file to be LastPass.
const _required = [_url, _username, _password, _extra, _name, _grouping];

/// LastPass marks secure notes with this URL.
const _secureNoteUrl = 'http://sn';

const _months = [
  'january',
  'february',
  'march',
  'april',
  'may',
  'june',
  'july',
  'august',
  'september',
  'october',
  'november',
  'december',
];

/// Keys whose values are secret, matched on whole words. Phone numbers are excluded by [_looksSecret].
final _secretKeyPattern = RegExp(
  r'\b(number|ssn|social security|pin|passphrase|private key|password|secret|security code|cvv|key|token)\b',
  caseSensitive: false,
);

/// A known secure-note key mapped onto an imported field.
class _Known {
  const _Known(this.name, {this.protected = false, this.monthYear = false});

  final String name;
  final bool protected;

  /// The value is `Month,Year` in LastPass and becomes `MM/YYYY`.
  final bool monthYear;
}

/// Card keys (lower case) in LastPass secure notes.
const _cardFields = <String, _Known>{
  'name on card': _Known('Cardholder'),
  'type': _Known('Brand'),
  'number': _Known('Card number', protected: true),
  'security code': _Known('Security code', protected: true),
  'start date': _Known('Start date', monthYear: true),
  'expiration date': _Known('Expiry', monthYear: true),
};

/// Bank account keys (lower case) in LastPass secure notes.
const _bankFields = <String, _Known>{
  'bank name': _Known('Bank name'),
  'account type': _Known('Account type'),
  'routing number': _Known('Routing number'),
  'account number': _Known('Account number', protected: true),
  'swift code': _Known('SWIFT code'),
  'iban number': _Known('IBAN number'),
  'pin': _Known('PIN', protected: true),
  'branch address': _Known('Branch address'),
  'branch phone': _Known('Branch phone'),
};

/// Secure note types (lower case) that are stored as logins, with hostname, username and password mapped.
const _loginTypes = {'server', 'database', 'email account', 'ssh key', 'instant messenger', 'software license'};

/// Secure note types (lower case) that are stored as identities. Every key becomes a field.
const _identityTypes = {
  'address',
  'passport',
  "driver's license",
  'social security',
  'health insurance',
  'insurance',
  'membership',
};

/// LastPass CSV export: `url,username,password,totp,extra,name,grouping,fav`.
class LastPassCsvFormat extends ImportFormat {
  LastPassCsvFormat();

  @override
  ImportFormatId get id => ImportFormatId.lastpass;

  @override
  List<String> get fileExtensions => const ['csv'];

  @override
  ImportDetection detect(ImportInput input) {
    try {
      final table = readCsv(input.text);
      if (_required.every((column) => table.hasColumn(column))) return ImportDetection.yes;
      if (table.hasColumn(_grouping) && table.hasColumn(_extra)) return ImportDetection.maybe;
      return ImportDetection.no;
    } on ImportFormatException {
      return ImportDetection.no;
    }
  }

  @override
  Future<ImportBatch> parse(ImportInput input, {String? password}) async {
    input.checkLimits();
    final issues = <ImportIssue>[];
    if (input.decoded.lossy) {
      issues.add(const ImportIssue(ImportIssueCodes.notUtf8));
    }

    final table = readCsv(input.text);
    if (table.headers.isEmpty) {
      // Nothing at all in the file: there is nothing to import, and no columns to be missing.
      return ImportBatch(ImportFormatId.lastpass, issues: [...issues, ...table.issues]);
    }

    final missing = [
      for (final column in _required)
        if (!table.hasColumn(column)) column,
    ];
    if (missing.isNotEmpty) {
      throw ImportFormatException(ImportErrorCodes.missingColumns, detail: missing.join(', '));
    }

    final batch = ImportBatch(ImportFormatId.lastpass, issues: issues);

    // Form-fill profile rows are out of scope. Count them before the rest of the rows are read.
    final profileRows = table.hasColumn(_profileName)
        ? [
            for (final row in table.rows)
              if (table.text(row, _profileName) != null) row,
          ]
        : const <CsvRow>[];
    if (profileRows.isNotEmpty) {
      batch.issues.add(ImportIssue(ImportIssueCodes.formFillProfiles, detail: '${profileRows.length}'));
      batch.skip(ImportIssueCodes.skippedUnsupported, count: profileRows.length);
    }

    final mapper = _RowMapper(table);
    for (final row in table.rows) {
      if (row.isEmpty) continue;
      if (profileRows.isNotEmpty && table.text(row, _profileName) != null) continue;
      batch.items.add(mapper.item(row));
    }

    if (mapper.decodedAny) {
      batch.issues.add(const ImportIssue(ImportIssueCodes.htmlEntitiesDecoded));
    }
    batch.issues.addAll(table.issues);
    return batch;
  }
}

/// Maps the rows of one table. Remembers whether any HTML entities were decoded, for the batch-level issue.
class _RowMapper {
  _RowMapper(this._table);

  final CsvTable _table;

  bool decodedAny = false;

  /// The trimmed value, with HTML entities decoded. Null when empty. Only for name, grouping and extra.
  String? _decoded(CsvRow row, String column) {
    final raw = _table.text(row, column);
    if (raw == null) return null;
    if (!hasHtmlEntities(raw)) return raw;
    decodedAny = true;
    return decodeHtmlEntities(raw);
  }

  ImportedItem item(CsvRow row) {
    final url = _table.text(row, _url);
    final rawPassword = _table.value(row, _password) ?? '';
    final extra = _decoded(row, _extra);
    final item = ImportedItem(
      title: _decoded(row, _name) ?? '',
      username: _table.text(row, _username),
      password: rawPassword.trim().isEmpty ? null : rawPassword,
      otp: _table.text(row, _totp),
      groupPath: _groupPath(_decoded(row, _grouping)),
      favourite: _table.text(row, _fav) == '1',
      sourceId: 'row ${row.number}',
    );

    if (url != null && url.toLowerCase() == _secureNoteUrl) {
      _secureNote(item, extra);
    } else {
      final mapped = mapUrls([url]);
      if (mapped.primary != null) {
        item.urls = [mapped.primary!, ...mapped.extra];
      }
      item.androidPackages = mapped.androidPackages;
      item.notes = extra;
    }
    return item;
  }

  /// `\` separates nested groups. `(none)` and empty mean the top level.
  List<String> _groupPath(String? grouping) {
    if (grouping == null || grouping == '(none)') return [];
    return [
      for (final part in grouping.split(r'\'))
        if (part.trim().isNotEmpty) part.trim(),
    ];
  }

  void _secureNote(ImportedItem item, String? extra) {
    final kv = parseNoteKv(extra ?? '');
    item.notes = kv.notes.isEmpty ? null : kv.notes;
    item.kind = ImportItemKind.note;

    final type = kv.noteType;
    if (type == null) return;

    switch (type.trim().toLowerCase()) {
      case 'credit card':
        item.kind = ImportItemKind.card;
        _addKnown(item, kv.pairs, _cardFields);
      case 'bank account':
        item.kind = ImportItemKind.bankAccount;
        _addKnown(item, kv.pairs, _bankFields);
      case 'wi-fi password':
        item.kind = ImportItemKind.wifi;
        _addLogin(item, kv.pairs);
      case final loginType when _loginTypes.contains(loginType):
        item.kind = ImportItemKind.login;
        _addLogin(item, kv.pairs);
      case final identityType when _identityTypes.contains(identityType):
        item.kind = ImportItemKind.identity;
        _addAll(item, kv.pairs);
      default:
        // Unknown types keep every line, so nothing is lost.
        _addAll(item, kv.pairs);
    }
  }

  /// Card and bank keys go to their known names. Other keys keep their own name, so nothing is dropped.
  void _addKnown(ImportedItem item, List<MapEntry<String, String>> pairs, Map<String, _Known> known) {
    for (final pair in pairs) {
      final value = pair.value.trim();
      if (value.isEmpty) continue;
      final key = pair.key;
      final mapped = known[key.toLowerCase()];
      if (mapped == null) {
        item.fields.add(ImportedField(_fieldName(key), value, protected: _looksSecret(key)));
      } else {
        item.fields.add(
          ImportedField(mapped.name, mapped.monthYear ? _monthYear(value) : value, protected: mapped.protected),
        );
      }
    }
  }

  /// Login-like types: hostname becomes a URL when it looks like one, username and password become the standard
  /// fields, and everything else is a custom field.
  void _addLogin(ImportedItem item, List<MapEntry<String, String>> pairs) {
    for (final pair in pairs) {
      final value = pair.value.trim();
      if (value.isEmpty) continue;
      final key = pair.key;
      final lower = key.toLowerCase();
      if (lower == 'hostname' || lower == 'server') {
        final host = hostOf(value) == null ? null : mapUrls([value]).primary;
        if (host != null) {
          if (!item.urls.contains(host)) item.urls.add(host);
        } else {
          item.fields.add(ImportedField('Hostname', value));
        }
      } else if (lower == 'username' && item.username == null) {
        item.username = value;
      } else if (lower == 'password' && item.password == null) {
        item.password = value;
      } else {
        item.fields.add(ImportedField(_fieldName(key), value, protected: _looksSecret(key)));
      }
    }
  }

  /// Every non-empty line becomes a custom field under its own name.
  void _addAll(ImportedItem item, List<MapEntry<String, String>> pairs) {
    for (final pair in pairs) {
      final value = pair.value.trim();
      if (value.isEmpty) continue;
      item.fields.add(ImportedField(_fieldName(pair.key), value, protected: _looksSecret(pair.key)));
    }
  }
}

/// A key with no name gets a placeholder, so the value is kept.
String _fieldName(String key) => key.isEmpty ? 'Value' : key;

bool _looksSecret(String key) => !key.toLowerCase().contains('phone') && _secretKeyPattern.hasMatch(key);

/// `January,2023` becomes `01/2023`. Anything else is returned unchanged.
String _monthYear(String raw) {
  final parts = raw.split(',');
  if (parts.length != 2) return raw;
  final month = _months.indexOf(parts[0].trim().toLowerCase()) + 1;
  final year = parts[1].trim();
  if (month == 0 || !RegExp(r'^\d{4}$').hasMatch(year)) return raw;
  return '${month.toString().padLeft(2, '0')}/$year';
}
