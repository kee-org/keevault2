import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_exceptions.dart';
import 'package:keevault/import/import_format.dart';
import 'package:keevault/import/input/csv_reader.dart';
import 'package:keevault/import/input/import_input.dart';
import 'package:keevault/import/mapping/urls.dart';

/// Google Password Manager, Chrome, Edge and Brave exports: `name,url,username,password` and an optional `note`.
class ChromeCsvFormat extends ImportFormat {
  ChromeCsvFormat();

  static const _name = 'name';
  static const _url = 'url';
  static const _username = 'username';
  static const _password = 'password';
  static const _note = 'note';

  static const _required = [_name, _url, _username, _password];

  /// Columns that only other formats write. Their presence means the file is not a Chrome export.
  static const _foreignColumns = ['httpRealm', 'formActionOrigin', 'guid', 'OTPAuth', 'grouping'];

  @override
  ImportFormatId get id => ImportFormatId.chrome;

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
    var foreign = false;
    for (final column in _foreignColumns) {
      if (table.hasColumn(column)) foreign = true;
    }
    if (found == _required.length && !foreign) return ImportDetection.yes;
    if (found >= 2) return ImportDetection.maybe;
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
      final name = table.text(row, _name);
      final url = table.text(row, _url);
      final username = table.text(row, _username);
      final rawPassword = table.value(row, _password)!;
      final hasPassword = rawPassword.trim().isNotEmpty;
      if (name == null && url == null && username == null && !hasPassword) continue;

      final mapped = mapUrls([url]);
      final packages = mapped.androidPackages;
      final primary = mapped.primary;
      final title = name ?? hostOf(url ?? '') ?? (packages.isEmpty ? null : packages.first) ?? primary ?? '';

      final note = table.value(row, _note);
      items.add(
        ImportedItem(
          title: title,
          username: username,
          password: hasPassword ? rawPassword : null,
          notes: note == null || note.trim().isEmpty ? null : note,
          urls: [?primary, ...mapped.extra],
          androidPackages: packages,
          kind: ImportItemKind.login,
          sourceId: 'row ${row.number}',
        ),
      );
    }

    return ImportBatch(ImportFormatId.chrome, items: items, issues: [...issues, ...table.issues]);
  }
}
