import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_exceptions.dart';
import 'package:keevault/import/import_format.dart';
import 'package:keevault/import/input/csv_reader.dart';
import 'package:keevault/import/input/import_input.dart';
import 'package:keevault/import/mapping/urls.dart';

/// Apple Passwords exports (macOS Passwords app, iCloud for Windows): `Title,URL,Username,Password,Notes,OTPAuth`.
/// The older Safari export used `Url` for the URL column, which the case-insensitive lookup also accepts.
class ApplePasswordsCsvFormat extends ImportFormat {
  ApplePasswordsCsvFormat();

  static const _title = 'Title';
  static const _url = 'URL';
  static const _username = 'Username';
  static const _password = 'Password';
  static const _notes = 'Notes';
  static const _otp = 'OTPAuth';

  static const _required = [_title, _username, _password, _url];

  @override
  ImportFormatId get id => ImportFormatId.apple;

  @override
  List<String> get fileExtensions => const ['csv'];

  @override
  ImportDetection detect(ImportInput input) {
    final CsvTable table;
    try {
      table = readCsv(input.text);
    } on ImportFormatException {
      return ImportDetection.no;
    }
    var found = 0;
    for (final column in _required) {
      if (table.hasColumn(column)) found++;
    }
    // 1Password 8 has the same columns plus Favorite and Archived.
    final looksLikeOnePassword = table.hasColumn('Favorite') || table.hasColumn('Archived');
    if (found == _required.length && table.hasColumn(_otp) && !looksLikeOnePassword) return ImportDetection.yes;
    if (found >= 2 || table.hasColumn(_otp)) return ImportDetection.maybe;
    return ImportDetection.no;
  }

  @override
  Future<ImportBatch> parse(ImportInput input, {String? password}) async {
    input.checkLimits();
    final issues = <ImportIssue>[];
    if (input.decoded.lossy) {
      issues.add(const ImportIssue(ImportIssueCodes.notUtf8));
    }

    final table = readCsv(input.text);
    final missing = [
      for (final column in _required)
        if (!table.hasColumn(column)) column,
    ];
    if (missing.isNotEmpty) {
      throw ImportFormatException(ImportErrorCodes.missingColumns, detail: missing.join(', '));
    }

    final items = <ImportedItem>[];
    for (final row in table.rows) {
      if (row.isEmpty) continue;
      final mapped = mapUrls([table.text(row, _url)]);
      final primary = mapped.primary;
      final title = table.text(row, _title) ?? hostOf(primary ?? '') ?? '';
      final notes = table.value(row, _notes);
      final rawPassword = table.value(row, _password)!;

      items.add(
        ImportedItem(
          title: title,
          username: table.text(row, _username),
          password: rawPassword.trim().isEmpty ? null : rawPassword,
          notes: notes == null || notes.trim().isEmpty ? null : notes,
          urls: [?primary, ...mapped.extra],
          androidPackages: mapped.androidPackages,
          otp: table.text(row, _otp),
          kind: ImportItemKind.login,
          sourceId: 'row ${row.number}',
        ),
      );
    }

    return ImportBatch(ImportFormatId.apple, items: items, issues: [...issues, ...table.issues]);
  }
}
