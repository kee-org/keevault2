import 'package:keevault/import/formats/onepassword_1pux.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_exceptions.dart';
import 'package:keevault/import/import_format.dart';
import 'package:keevault/import/input/csv_reader.dart';
import 'package:keevault/import/input/import_input.dart';
import 'package:keevault/import/mapping/urls.dart';

/// 1Password exports: the 1Password 8 CSV, the 1Password 7 CSV layout (Bitwarden's rules), and 1PUX (zip).
///
/// [parse] dispatches on [ImportInput.isZip]: zips go to the 1PUX parser (`onepassword_1pux.dart`), everything else
/// is read as CSV. [detect] recognises a zip by its `export.data` entry.
class OnePasswordFormat extends ImportFormat {
  OnePasswordFormat();

  static const _title = 'Title';
  static const _url = 'Url';
  static const _urls = 'Urls';
  static const _username = 'Username';
  static const _password = 'Password';
  static const _otpAuth = 'OTPAuth';
  static const _favorite = 'Favorite';
  static const _archived = 'Archived';
  static const _tags = 'Tags';
  static const _notes = 'Notes';
  static const _notesPlain = 'notesPlain';
  static const _type = 'type';
  static const _exportData = 'export.data';

  /// Lower case names that are mapped to a field of the item, or ignored. Anything else is a custom field.
  static const _recognised = {
    'title',
    'url',
    'urls',
    'username',
    'password',
    'otpauth',
    'notes',
    'notesplain',
    'favorite',
    'archived',
    'tags',
    'type',
    'uuid',
  };

  static const _sectionPrefix = 'section:';

  @override
  ImportFormatId get id => ImportFormatId.onepassword;

  @override
  List<String> get fileExtensions => const ['1pux', 'csv'];

  @override
  ImportDetection detect(ImportInput input) {
    if (input.isZip) {
      final archive = input.zip;
      if (archive != null) {
        for (final file in archive) {
          if (file.isFile && file.name == _exportData) return ImportDetection.yes;
        }
      }
      return ImportDetection.maybe;
    }

    final CsvTable table;
    try {
      table = readCsv(input.text);
    } on ImportFormatException {
      return ImportDetection.no;
    }
    bool has(String name) => table.hasColumn(name);

    // The Apple export has OTPAuth but neither Favorite nor Archived, so all six columns together mean 1Password 8.
    if (has(_title) && has(_username) && has(_password) && has(_otpAuth) && has(_favorite) && has(_archived)) {
      return ImportDetection.yes;
    }
    final hasUrl = table.hasColumn(_url, aliases: const [_urls]);
    if (has(_title) &&
        hasUrl &&
        has(_username) &&
        has(_password) &&
        (has(_otpAuth) || has(_favorite) || has(_archived) || has(_tags))) {
      return ImportDetection.maybe;
    }
    return ImportDetection.no;
  }

  @override
  Future<ImportBatch> parse(ImportInput input, {String? password}) async {
    if (input.isZip) return parse1pux(input);
    return _parseCsv(input);
  }

  Future<ImportBatch> _parseCsv(ImportInput input) async {
    input.checkLimits();
    final issues = <ImportIssue>[];
    if (input.decoded.lossy) {
      issues.add(const ImportIssue(ImportIssueCodes.notUtf8));
    }

    final table = readCsv(input.text);
    final missing = <String>[if (!table.hasColumn(_title)) _title, if (!table.hasColumn(_password)) _password];
    if (missing.isNotEmpty) {
      throw ImportFormatException(ImportErrorCodes.missingColumns, detail: missing.join(', '));
    }

    final items = <ImportedItem>[];
    for (final row in table.rows) {
      // Empty rows are skipped without a warning.
      if (row.isEmpty) continue;

      final mapped = mapUrls([table.value(row, _url), table.value(row, _urls)]);
      if (mapped.iosAppsDropped > 0) {
        issues.add(ImportIssue(ImportIssueCodes.iosAppDropped, row: row.number));
      }
      final urls = [if (mapped.primary != null) mapped.primary!, ...mapped.extra];

      final rawPassword = table.value(row, _password) ?? '';
      final notes = _firstNonBlank(table.value(row, _notes), table.value(row, _notesPlain));

      final fields = <ImportedField>[];
      for (var i = 0; i < table.headers.length; i++) {
        final name = table.headers[i];
        if (name.isEmpty) continue;
        final key = name.toLowerCase();
        if (key.startsWith(_sectionPrefix)) continue;
        final value = row.values[i];
        if (value.trim().isEmpty) continue;
        if (key == _type) {
          fields.add(ImportedField('Type', value));
          continue;
        }
        if (_recognised.contains(key)) continue;
        fields.add(ImportedField(name, value));
      }

      items.add(
        ImportedItem(
          title: table.text(row, _title) ?? '',
          username: table.text(row, _username),
          password: rawPassword.trim().isEmpty ? null : rawPassword,
          notes: notes,
          urls: urls,
          androidPackages: mapped.androidPackages,
          otp: table.text(row, _otpAuth),
          tags: _splitTags(table.text(row, _tags)),
          favourite: _isTrue(table.text(row, _favorite)),
          archived: _isTrue(table.text(row, _archived)),
          fields: fields,
          kind: ImportItemKind.login,
          sourceId: 'row ${row.number}',
        ),
      );
    }

    return ImportBatch(ImportFormatId.onepassword, items: items, issues: [...issues, ...table.issues]);
  }

  /// The first value that is not blank, kept as in the file (multi-line notes keep their line breaks).
  static String? _firstNonBlank(String? first, String? second) {
    if (first != null && first.trim().isNotEmpty) return first;
    if (second != null && second.trim().isNotEmpty) return second;
    return null;
  }

  static bool _isTrue(String? value) => value != null && value.toLowerCase() == 'true';

  /// Comma separated, trimmed, empty and repeated tags dropped.
  static List<String> _splitTags(String? value) {
    if (value == null) return [];
    final tags = <String>[];
    for (final part in value.split(',')) {
      final tag = part.trim();
      if (tag.isNotEmpty && !tags.contains(tag)) tags.add(tag);
    }
    return tags;
  }
}
