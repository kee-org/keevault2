import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_exceptions.dart';
import 'package:keevault/import/import_format.dart';
import 'package:keevault/import/input/csv_reader.dart';
import 'package:keevault/import/input/import_input.dart';

/// Kee Vault 1's "Other" CSV: the columns it documented, plus any others as custom fields.
class GenericCsvFormat extends ImportFormat {
  GenericCsvFormat();

  static const _title = 'Title';
  static const _userName = 'UserName';
  static const _userNameAlias = 'User Name';
  static const _password = 'Password';
  static const _url = 'URL';
  static const _notes = 'Notes';
  static const _group = 'Group';
  static const _tags = 'Tags';

  /// Lower case names that are not custom fields.
  static const _recognised = {'title', 'username', 'user name', 'password', 'url', 'notes', 'group', 'tags', 'uuid'};

  static const _otherAppColumns = [
    'OTPAuth',
    'httpRealm',
    'formActionOrigin',
    'guid',
    'grouping',
    'login_uri',
    'Favorite',
    'Archived',
    'username2',
    'otpSecret',
    'otpUrl',
  ];

  static final _tagSeparators = RegExp('[,;]');

  @override
  ImportFormatId get id => ImportFormatId.csv;

  @override
  List<String> get fileExtensions => const ['csv', 'txt'];

  @override
  ImportDetection detect(ImportInput input) {
    final CsvTable table;
    try {
      table = readCsv(input.text);
    } on ImportFormatException {
      return ImportDetection.no;
    }
    var found = 0;
    if (table.hasColumn(_title)) found++;
    if (table.hasColumn(_userName, aliases: const [_userNameAlias])) found++;
    if (table.hasColumn(_password)) found++;
    if (table.hasColumn(_url)) found++;
    if (found == 4) {
      // Columns that only other apps' exports have: still importable here, but the file is probably meant for them.
      final belongsToOtherApp = _otherAppColumns.any(table.hasColumn);
      return belongsToOtherApp ? ImportDetection.maybe : ImportDetection.yes;
    }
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
    final missing = <String>[
      if (!table.hasColumn(_title)) _title,
      if (!table.hasColumn(_userName, aliases: const [_userNameAlias])) _userName,
      if (!table.hasColumn(_password)) _password,
      if (!table.hasColumn(_url)) _url,
    ];
    if (missing.isNotEmpty) {
      throw ImportFormatException(ImportErrorCodes.missingColumns, detail: missing.join(', '));
    }

    final items = <ImportedItem>[];
    for (final row in table.rows) {
      final title = table.text(row, _title);
      final username = table.text(row, _userName, aliases: const [_userNameAlias]);
      final rawPassword = table.value(row, _password)!;
      final url = table.text(row, _url);
      final notes = table.text(row, _notes) == null ? null : table.value(row, _notes);
      final group = table.text(row, _group);
      final tags = table.text(row, _tags);
      if (title == null &&
          username == null &&
          rawPassword.trim().isEmpty &&
          url == null &&
          notes == null &&
          group == null &&
          tags == null) {
        continue;
      }

      final fields = <ImportedField>[];
      for (var i = 0; i < table.headers.length; i++) {
        final name = table.headers[i];
        if (name.isEmpty || _recognised.contains(name.toLowerCase())) continue;
        final value = row.values[i];
        if (value.trim().isEmpty) continue;
        fields.add(ImportedField(name, value));
      }

      final tagList = <String>[];
      if (tags != null) {
        final seen = <String>{};
        for (final part in tags.split(_tagSeparators)) {
          final tag = part.trim();
          if (tag.isNotEmpty && seen.add(tag)) tagList.add(tag);
        }
      }

      items.add(
        ImportedItem(
          title: title ?? '',
          username: username,
          password: rawPassword.trim().isEmpty ? null : rawPassword,
          notes: notes,
          urls: url == null ? null : [url],
          groupPath: group == null ? null : [group],
          tags: tagList,
          fields: fields,
          kind: ImportItemKind.login,
          sourceId: 'row ${row.number}',
        ),
      );
    }

    return ImportBatch(ImportFormatId.csv, items: items, issues: [...issues, ...table.issues]);
  }
}
