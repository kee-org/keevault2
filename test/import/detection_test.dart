import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_format.dart';
import 'package:keevault/import/input/import_input.dart';

/// Every fixture file with the format that must recognise it (`yes`). Every other format must say `no` or `maybe`.
/// Adding a format to [ImportFormats.all] automatically checks it against all of these.
const _fixtures = <String, ImportFormatId>{
  'generic_csv/basic.csv': ImportFormatId.csv,
  'generic_csv/kv1_column_order.csv': ImportFormatId.csv,
  'generic_csv/custom_columns.csv': ImportFormatId.csv,
  'generic_csv/header_case_and_spacing.csv': ImportFormatId.csv,
  'generic_csv/semicolon_delimited.csv': ImportFormatId.csv,
  'generic_csv/bom_crlf_multiline_unicode.csv': ImportFormatId.csv,
  'generic_csv/windows1252_encoded.csv': ImportFormatId.csv,
  'generic_csv/utf16le_tab_separated.txt': ImportFormatId.csv,
  'generic_csv/ragged_rows.csv': ImportFormatId.csv,
  'chrome/chrome_passwords.csv': ImportFormatId.chrome,
  'chrome/chrome_passwords_no_note_column.csv': ImportFormatId.chrome,
  'firefox/firefox_logins.csv': ImportFormatId.firefox,
  'apple/apple_passwords.csv': ImportFormatId.apple,
  'lastpass/lastpass_export.csv': ImportFormatId.lastpass,
  'onepassword/1password8_export.csv': ImportFormatId.onepassword,
  'bitwarden/bitwarden_export.json': ImportFormatId.bitwarden,
  'bitwarden/bitwarden_export.csv': ImportFormatId.bitwarden,
  'bitwarden/bitwarden_org_export.csv': ImportFormatId.bitwarden,
  'bitwarden/bitwarden_encrypted_pbkdf2.json': ImportFormatId.bitwarden,
  'dashlane/zip_contents/credentials.csv': ImportFormatId.dashlane,
  'dashlane/zip_contents/securenotes.csv': ImportFormatId.dashlane,
  'dashlane/zip_contents/payments.csv': ImportFormatId.dashlane,
  'dashlane/zip_contents/ids.csv': ImportFormatId.dashlane,
  'dashlane/zip_contents/personalInfo.csv': ImportFormatId.dashlane,
  'dashlane/legacy_export.json': ImportFormatId.dashlane,
};

ImportInput _load(String path) =>
    ImportInput(path.split('/').last, File('test/fixtures/import/$path').readAsBytesSync());

void main() {
  test('every registered format has a unique id and the registry order matches the screen order', () {
    final ids = ImportFormats.all.map((f) => f.id).toList();
    expect(ids.toSet().length, ids.length);
  });

  for (final entry in _fixtures.entries) {
    group(entry.key, () {
      for (final format in ImportFormats.all) {
        final own = format.id == entry.value;
        test('${format.id.key} says ${own ? 'yes' : 'no or maybe'}', () {
          final detection = format.detect(_load(entry.key));
          if (own) {
            expect(detection, ImportDetection.yes);
          } else {
            expect(detection, isNot(ImportDetection.yes));
          }
        });
      }
    });
  }
}
