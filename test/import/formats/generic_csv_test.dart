import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_exceptions.dart';
import 'package:keevault/import/import_format.dart';
import 'package:keevault/import/formats/generic_csv.dart';
import 'package:keevault/import/input/import_input.dart';

final _format = GenericCsvFormat();

ImportInput _fixture(String name) {
  final bytes = File('test/fixtures/import/generic_csv/$name').readAsBytesSync();
  return ImportInput(name, bytes);
}

Future<ImportBatch> _parseFixture(String name) => _format.parse(_fixture(name));

List<(String, int?)> _issues(ImportBatch batch) => [for (final i in batch.issues) (i.code, i.row)];

void main() {
  group('detect', () {
    test('files with another app\'s marker columns are maybe, not yes', () {
      for (final path in ['apple/apple_passwords.csv', 'onepassword/1password8_export.csv']) {
        final input = ImportInput(path, File('test/fixtures/import/$path').readAsBytesSync());
        expect(_format.detect(input), ImportDetection.maybe, reason: path);
      }
    });

    test('basic.csv is yes', () {
      expect(_format.detect(_fixture('basic.csv')), ImportDetection.yes);
    });

    test('chrome and firefox exports are maybe, not yes (they have url, username and password only)', () {
      // Both files have URL, username and password columns, so the "at least two" rule gives maybe.
      final chrome = ImportInput(
        'chrome_passwords.csv',
        File('test/fixtures/import/chrome/chrome_passwords.csv').readAsBytesSync(),
      );
      final firefox = ImportInput(
        'firefox_logins.csv',
        File('test/fixtures/import/firefox/firefox_logins.csv').readAsBytesSync(),
      );
      expect(_format.detect(chrome), ImportDetection.maybe);
      expect(_format.detect(firefox), ImportDetection.maybe);
    });

    test('missing_required_column.csv has three of four required columns, so maybe', () {
      expect(_format.detect(_fixture('missing_required_column.csv')), ImportDetection.maybe);
    });

    test('empty and unrelated text are no', () {
      expect(_format.detect(ImportInput('empty.csv', Uint8List(0))), ImportDetection.no);
      expect(
        _format.detect(ImportInput('notes.txt', Uint8List.fromList('just some words\nand more'.codeUnits))),
        ImportDetection.no,
      );
    });
  });

  group('parse', () {
    test('basic.csv: columns, group, tags, and Group is not a custom field', () async {
      final batch = await _parseFixture('basic.csv');
      expect(batch.format, ImportFormatId.csv);
      expect(batch.issues, isEmpty);
      expect(batch.skippedCount, 0);
      expect(batch.items, hasLength(4));

      final bank = batch.items[0];
      expect(bank.title, 'Example Bank');
      expect(bank.username, 'alice@example.com');
      expect(bank.password, 'Correct-Horse-1');
      expect(bank.urls, ['https://bank.example.com/login']);
      expect(bank.notes, 'Branch: High Street');
      expect(bank.groupPath, ['Finance']);
      expect(bank.tags, ['banking', 'important']);
      expect(bank.fields, isEmpty);
      expect(bank.kind, ImportItemKind.login);
      expect(bank.sourceId, 'row 2');

      final mail = batch.items[1];
      expect(mail.title, 'Example Mail');
      expect(mail.username, 'alice');
      expect(mail.password, 'Mail-Pa55word!');
      expect(mail.urls, ['https://mail.example.org/']);
      expect(mail.notes, isNull);
      expect(mail.groupPath, ['Email']);
      expect(mail.tags, isEmpty);
      expect(mail.fields, isEmpty);
      expect(mail.sourceId, 'row 3');

      final router = batch.items[2];
      expect(router.title, 'Router admin');
      expect(router.username, 'admin');
      expect(router.password, 'router-secret');
      expect(router.urls, ['http://192.168.1.1/']);
      expect(router.notes, 'Bought 2024');
      expect(router.groupPath, ['Home/Network']);
      expect(router.tags, ['home']);
      expect(router.fields, isEmpty);
      expect(router.sourceId, 'row 4');

      final shop = batch.items[3];
      expect(shop.title, 'No group entry');
      expect(shop.username, 'bob');
      expect(shop.password, 'bobs-password');
      expect(shop.urls, ['https://shop.example.net/']);
      expect(shop.notes, isNull);
      expect(shop.groupPath, isEmpty);
      expect(shop.tags, isEmpty);
      expect(shop.fields, isEmpty);
      expect(shop.sourceId, 'row 5');
    });

    test('kv1_column_order.csv: any column order, quoted comma and escaped quote', () async {
      final batch = await _parseFixture('kv1_column_order.csv');
      expect(batch.issues, isEmpty);
      expect(batch.items, hasLength(2));

      final carol = batch.items[0];
      expect(carol.title, 'Example Forum');
      expect(carol.username, 'carol');
      expect(carol.password, 's3cret!');
      expect(carol.urls, ['https://forum.example.com/']);
      expect(carol.notes, 'Signed up in 2019');
      expect(carol.fields, isEmpty);
      expect(carol.sourceId, 'row 2');

      final dave = batch.items[1];
      expect(dave.title, 'Example Wiki');
      expect(dave.username, 'dave');
      expect(dave.password, 'pa,ss"word');
      expect(dave.urls, ['https://wiki.example.com/']);
      expect(dave.notes, isNull);
      expect(dave.sourceId, 'row 3');
    });

    test('custom_columns.csv: User Name alias, custom fields in order, uuid ignored', () async {
      final batch = await _parseFixture('custom_columns.csv');
      expect(batch.issues, isEmpty);
      expect(batch.items, hasLength(1));

      final item = batch.items.single;
      expect(item.title, 'Example Insurance');
      expect(item.username, 'erin');
      expect(item.password, 'Ins-Pass-77');
      expect(item.urls, ['https://insure.example.com/']);
      expect(item.notes, 'Policy 12345');
      expect(item.fields.map((f) => (f.name, f.value, f.protected)).toList(), [
        ('Security Question', 'First pet: Rex', false),
        // Protection is decided by the KDBX builder, not here.
        ('PIN', '4821', false),
      ]);
    });

    test('header_case_and_spacing.csv: headers trimmed and matched case-insensitively', () async {
      final batch = await _parseFixture('header_case_and_spacing.csv');
      expect(batch.issues, isEmpty);
      expect(batch.items, hasLength(1));

      final item = batch.items.single;
      expect(item.title, 'Mixed Case Site');
      expect(item.username, 'frank');
      expect(item.password, 'frank-pw');
      expect(item.urls, ['https://mixed.example.com/']);
      expect(item.notes, 'Header names have odd case and spaces');
      expect(item.fields, isEmpty);
    });

    test('semicolon_delimited.csv: delimiter sniffed as semicolon, quoted separators kept', () async {
      final batch = await _parseFixture('semicolon_delimited.csv');
      expect(batch.issues, isEmpty);
      expect(batch.items, hasLength(2));

      final gina = batch.items[0];
      expect(gina.title, 'Semicolon Site');
      expect(gina.username, 'gina');
      expect(gina.password, 'gina-pw');
      expect(gina.urls, ['https://semi.example.com/']);
      expect(gina.notes, 'Saved by a spreadsheet using a European locale');

      final hank = batch.items[1];
      expect(hank.title, 'Quoted; Title');
      expect(hank.username, 'hank');
      expect(hank.password, 'pw;with;semicolons');
      expect(hank.urls, ['https://semi2.example.com/']);
      expect(hank.notes, isNull);
    });

    test('bom_crlf_multiline_unicode.csv: BOM, CRLF, multi-line notes, blank line, CJK and emoji', () async {
      final batch = await _parseFixture('bom_crlf_multiline_unicode.csv');
      expect(batch.issues, isEmpty);
      // The blank line between the first and second records is not a record.
      expect(batch.items, hasLength(3));

      final first = batch.items[0];
      expect(first.title, 'Multi-line, notes');
      expect(first.username, 'léa');
      expect(first.password, 'pässwörd ✓');
      expect(first.urls, ['https://unicode.example.com/']);
      expect(first.notes, 'Line one\r\nLine two with "quotes"\r\nLine three');
      expect(first.sourceId, 'row 2');

      final jp = batch.items[1];
      expect(jp.title, '日本語サイト');
      expect(jp.username, 'ユーザー');
      expect(jp.password, 'パスワード123');
      expect(jp.urls, ['https://jp.example.com/']);
      expect(jp.notes, isNull);
      expect(jp.sourceId, 'row 6');

      final emoji = batch.items[2];
      expect(emoji.title, 'Emoji 🔐');
      expect(emoji.username, 'zoë');
      expect(emoji.password, '🔑-key-🔑');
      expect(emoji.urls, ['https://emoji.example.com/']);
      // Notes keep their trailing spaces.
      expect(emoji.notes, 'Trailing spaces kept   ');
      expect(emoji.sourceId, 'row 7');
    });

    test('windows1252_encoded.csv: not UTF-8, falls back to Windows-1252 with a notUtf8 issue', () async {
      final batch = await _parseFixture('windows1252_encoded.csv');
      expect(_issues(batch), [(ImportIssueCodes.notUtf8, null)]);
      expect(batch.items, hasLength(1));

      final item = batch.items.single;
      expect(item.title, 'Café Example');
      expect(item.username, 'naïve');
      expect(item.password, 'pa££word');
      expect(item.urls, ['https://cafe.example.com/']);
      expect(item.notes, 'Saved by an old spreadsheet as Windows-1252');
    });

    test('utf16le_tab_separated.txt: UTF-16LE BOM and tab delimiter', () async {
      final batch = await _parseFixture('utf16le_tab_separated.txt');
      expect(batch.issues, isEmpty);
      expect(batch.items, hasLength(1));

      final item = batch.items.single;
      expect(item.title, 'Tab Site');
      expect(item.username, 'larry');
      expect(item.password, 'larry-pw');
      expect(item.urls, ['https://tab.example.com/']);
      expect(item.notes, 'UTF-16 tab separated');
    });

    test('ragged_rows.csv: short rows padded, long rows truncated, both reported with row numbers', () async {
      final batch = await _parseFixture('ragged_rows.csv');
      expect(_issues(batch), [(ImportIssueCodes.rowTooShort, 3), (ImportIssueCodes.rowTooLong, 4)]);
      expect(batch.items, hasLength(3));

      final complete = batch.items[0];
      expect(complete.title, 'Complete row');
      expect(complete.password, 'ivan-pw');
      expect(complete.notes, 'fine');

      final short = batch.items[1];
      expect(short.title, 'Too few fields');
      expect(short.username, 'judy');
      expect(short.password, 'judy-pw');
      expect(short.urls, isEmpty);
      expect(short.notes, isNull);
      expect(short.sourceId, 'row 3');

      final long = batch.items[2];
      expect(long.title, 'Too many fields');
      expect(long.username, 'ken');
      expect(long.password, 'ken-pw');
      expect(long.urls, ['https://extra.example.com/']);
      expect(long.notes, 'note');
      expect(long.fields, isEmpty);
      expect(long.sourceId, 'row 4');
    });

    test('missing_required_column.csv: rejected with missingColumns naming UserName', () async {
      await expectLater(
        _parseFixture('missing_required_column.csv'),
        throwsA(
          isA<ImportFormatException>()
              .having((e) => e.code, 'code', ImportErrorCodes.missingColumns)
              .having((e) => e.detail, 'detail', contains('UserName')),
        ),
      );
    });

    test('header_only.csv: empty batch, no exception', () async {
      final batch = await _parseFixture('header_only.csv');
      expect(batch.format, ImportFormatId.csv);
      expect(batch.items, isEmpty);
      expect(batch.issues, isEmpty);
      expect(batch.skippedCount, 0);
    });

    test('empty input throws missingColumns listing all four required columns', () async {
      await expectLater(
        _format.parse(ImportInput('empty.csv', Uint8List(0))),
        throwsA(
          isA<ImportFormatException>()
              .having((e) => e.code, 'code', ImportErrorCodes.missingColumns)
              .having((e) => e.detail, 'detail', 'Title, UserName, Password, URL'),
        ),
      );
    });
  });
}
