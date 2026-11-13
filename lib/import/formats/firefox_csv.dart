import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_exceptions.dart';
import 'package:keevault/import/import_format.dart';
import 'package:keevault/import/input/csv_reader.dart';
import 'package:keevault/import/input/import_input.dart';
import 'package:keevault/import/mapping/urls.dart';

/// Firefox desktop exports (`about:logins` > Export Logins): one row per login with the realm, the form origin and
/// epoch millisecond timestamps.
class FirefoxCsvFormat extends ImportFormat {
  FirefoxCsvFormat();

  static const _url = 'url';
  static const _username = 'username';
  static const _password = 'password';
  static const _httpRealm = 'httpRealm';
  static const _formActionOrigin = 'formActionOrigin';
  static const _guid = 'guid';
  static const _timeCreated = 'timeCreated';
  static const _timePasswordChanged = 'timePasswordChanged';

  static const _required = [_url, _username, _password];
  static const _signature = [_url, _username, _password, _httpRealm, _formActionOrigin, _guid];

  /// Firefox Accounts sync data that is stored in the same file. It is not a password.
  static const _firefoxAccountUrl = 'chrome://firefoxaccounts';

  static const _maxEpochMs = 8640000000000000;

  @override
  ImportFormatId get id => ImportFormatId.firefox;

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
    for (final column in _signature) {
      if (table.hasColumn(column)) found++;
    }
    if (found == _signature.length) return ImportDetection.yes;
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

    final batch = ImportBatch(ImportFormatId.firefox, issues: issues);
    for (final row in table.rows) {
      if (row.isEmpty) continue;
      final rawUrl = table.text(row, _url);
      final username = table.text(row, _username);
      final rawPassword = table.value(row, _password)!;
      final hasPassword = rawPassword.trim().isNotEmpty;
      final formOrigin = table.text(row, _formActionOrigin);

      if (rawUrl != null && rawUrl.toLowerCase() == _firefoxAccountUrl) {
        batch.skip(ImportIssueCodes.skippedFirefoxAccount);
        continue;
      }

      final mapped = mapUrls([rawUrl]);
      final primary = mapped.primary;
      final urls = [?primary];
      final formHost = formOrigin == null || !_isWebUrl(formOrigin) ? null : hostOf(formOrigin);
      if (formHost != null && formHost != hostOf(rawUrl ?? '')) {
        urls.add(formOrigin!);
      }

      batch.items.add(
        ImportedItem(
          title: hostOf(rawUrl ?? '') ?? rawUrl ?? formHost ?? '',
          username: username,
          password: hasPassword ? rawPassword : null,
          urls: urls,
          androidPackages: mapped.androidPackages,
          httpRealm: table.text(row, _httpRealm),
          created: _epochMs(table.text(row, _timeCreated)),
          modified: _epochMs(table.text(row, _timePasswordChanged)),
          kind: ImportItemKind.login,
          sourceId: 'row ${row.number}',
        ),
      );
    }

    return batch..issues.addAll(table.issues);
  }

  /// A web URL (http, https, ftp, sftp or ssh), or a scheme-less host. Other schemes such as `chrome://` are not.
  static bool _isWebUrl(String value) {
    if (_webScheme.hasMatch(value)) return true;
    return !value.contains('://') && hostOf(value) != null;
  }

  static final _webScheme = RegExp(r'^(https?|ftp|sftp|ssh)://', caseSensitive: false);

  /// Epoch milliseconds as UTC, or null when the value is missing or not a number in range.
  static DateTime? _epochMs(String? value) {
    if (value == null) return null;
    final ms = int.tryParse(value);
    if (ms == null || ms.abs() > _maxEpochMs) return null;
    return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
  }
}
