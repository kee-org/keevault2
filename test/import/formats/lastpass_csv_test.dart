import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_exceptions.dart';
import 'package:keevault/import/import_format.dart';
import 'package:keevault/import/formats/lastpass_csv.dart';
import 'package:keevault/import/input/import_input.dart';

final _format = LastPassCsvFormat();

ImportInput _fixture(String path) {
  final name = path.split('/').last;
  return ImportInput(name, File('test/fixtures/import/$path').readAsBytesSync());
}

ImportInput _text(String csv) => ImportInput('lastpass.csv', Uint8List.fromList(csv.codeUnits));

/// Quotes every field, so that values with commas and line breaks need no thought in the tests.
String _csv(List<List<String>> rows) =>
    rows.map((row) => row.map((v) => '"${v.replaceAll('"', '""')}"').join(',')).join('\n');

const _header = ['url', 'username', 'password', 'totp', 'extra', 'name', 'grouping', 'fav'];

List<(String, int?)> _issues(ImportBatch batch) => [for (final i in batch.issues) (i.code, i.row)];

void main() {
  group('detect', () {
    test('the fixture is yes', () {
      expect(_format.detect(_fixture('lastpass/lastpass_export.csv')), ImportDetection.yes);
    });

    test('Chrome, generic CSV and Firefox exports are not yes', () {
      for (final path in ['chrome/chrome_passwords.csv', 'generic_csv/basic.csv', 'firefox/firefox_logins.csv']) {
        expect(_format.detect(_fixture(path)), isNot(ImportDetection.yes), reason: path);
      }
    });

    test('grouping and extra without the other required columns is maybe', () {
      expect(_format.detect(_text('extra,name,grouping\na,b,c\n')), ImportDetection.maybe);
    });

    test('empty and unrelated text are no', () {
      expect(_format.detect(ImportInput('empty.csv', Uint8List(0))), ImportDetection.no);
      expect(_format.detect(_text('just some words\nand more')), ImportDetection.no);
    });

    test('an unterminated quote is no, not an exception', () {
      expect(_format.detect(_text('url,"username\nhttps://x.example.com')), ImportDetection.no);
    });
  });

  group('parse lastpass_export.csv', () {
    late ImportBatch batch;

    setUpAll(() async {
      batch = await _format.parse(_fixture('lastpass/lastpass_export.csv'));
    });

    test('file-level result', () {
      expect(batch.format, ImportFormatId.lastpass);
      expect(batch.items, hasLength(8));
      expect(batch.skippedCount, 0);
      expect(batch.skippedReasons, isEmpty);
      expect(_issues(batch), [(ImportIssueCodes.htmlEntitiesDecoded, null)]);
    });

    test('titles, with entities decoded in names', () {
      expect(batch.items.map((i) => i.title).toList(), [
        'Example Bank',
        'Example Mail',
        'Router',
        'Shop & Save',
        'Plain secure note',
        'Example Visa',
        'Example Server',
        'App with empty URL',
      ]);
    });

    test('source ids name the row where each record starts', () {
      expect(batch.items.map((i) => i.sourceId).toList(), [
        'row 2',
        'row 3',
        'row 4',
        'row 5',
        'row 6',
        'row 8',
        'row 18',
        'row 24',
      ]);
    });

    test('a login with TOTP, a note and a favourite', () {
      final item = batch.items[0];
      expect(item.kind, ImportItemKind.login);
      expect(item.urls, ['https://bank.example.com/login']);
      expect(item.username, 'alice@example.com');
      expect(item.password, 'Correct-Horse-1');
      expect(item.otp, 'JBSWY3DPEHPK3PXP');
      expect(item.notes, 'Branch: High Street');
      expect(item.groupPath, ['Finance']);
      expect(item.favourite, isTrue);
      expect(item.fields, isEmpty);
    });

    test('a login without notes, TOTP or favourite', () {
      final item = batch.items[1];
      expect(item.urls, ['https://mail.example.org/']);
      expect(item.username, 'alice');
      expect(item.password, 'Mail-Pa55word!');
      expect(item.otp, isNull);
      expect(item.notes, isNull);
      expect(item.groupPath, ['Email']);
      expect(item.favourite, isFalse);
    });

    test('backslash groups are split into a path', () {
      final item = batch.items[2];
      expect(item.urls, ['http://192.168.1.1/']);
      expect(item.groupPath, ['Home', 'Network']);
    });

    test('(none) gives the top level, and the password is not decoded', () {
      final item = batch.items[3];
      expect(item.title, 'Shop & Save');
      expect(item.password, 'Shop &amp; Save');
      expect(item.username, 'bob');
      expect(item.groupPath, isEmpty);
      expect(item.notes, 'Ampersand above is HTML-encoded as some LastPass exports do');
    });

    test('a plain secure note keeps its text as notes, with no URL', () {
      final item = batch.items[4];
      expect(item.kind, ImportItemKind.note);
      expect(item.urls, isEmpty);
      expect(item.username, isNull);
      expect(item.password, isNull);
      expect(item.notes, 'Wifi password is in the cupboard\nSecond line of the note');
      expect(item.groupPath, ['Notes']);
      expect(item.fields, isEmpty);
    });

    test('a Credit Card note becomes a card with mapped fields and dates', () {
      final item = batch.items[5];
      expect(item.kind, ImportItemKind.card);
      expect(item.favourite, isTrue);
      expect(item.groupPath, ['Wallet']);
      expect(item.notes, 'Card notes line one\nCard notes line two');
      expect(item.urls, isEmpty);
      expect(
        [for (final f in item.fields) (f.name, f.value, f.protected)],
        [
          ('Cardholder', 'Alice Example', false),
          ('Brand', 'Visa', false),
          ('Card number', '4111111111111111', true),
          ('Security code', '123', true),
          ('Start date', '01/2023', false),
          ('Expiry', '12/2027', false),
        ],
      );
    });

    test('a Server note is a login with the hostname as URL and username and password mapped', () {
      final item = batch.items[6];
      expect(item.kind, ImportItemKind.login);
      expect(item.urls, ['server.example.com']);
      expect(item.username, 'root');
      expect(item.password, 'server-root-pw');
      expect(item.notes, isNull, reason: 'the Notes: tail is empty');
      expect(item.fields, isEmpty);
      expect(item.groupPath, ['Servers']);
    });

    test('a row with an empty URL has no URLs and keeps its credentials', () {
      final item = batch.items[7];
      expect(item.urls, isEmpty);
      expect(item.username, 'app-user');
      expect(item.password, 'app-pw');
      expect(item.groupPath, isEmpty);
      expect(item.notes, isNull);
    });
  });

  group('parse rules', () {
    test('a header only file gives an empty batch', () async {
      final batch = await _format.parse(_text('${_header.join(',')}\n'));
      expect(batch.items, isEmpty);
      expect(batch.issues, isEmpty);
    });

    test('an empty file gives an empty batch', () async {
      final batch = await _format.parse(_text(''));
      expect(batch.items, isEmpty);
    });

    test('fully empty rows are skipped without an issue or a skip count', () async {
      final batch = await _format.parse(_text('${_header.join(',')}\n,,,,,,,\n,,,,,,,\n'));
      expect(batch.items, isEmpty);
      expect(batch.issues, isEmpty);
      expect(batch.skippedCount, 0);
    });

    test('a missing required column is rejected and named', () {
      expect(
        () => _format.parse(_text('url,username,password,extra,name\nhttps://x.example.com,a,b,,n\n')),
        throwsA(
          isA<ImportFormatException>()
              .having((e) => e.code, 'code', ImportErrorCodes.missingColumns)
              .having((e) => e.detail, 'detail', 'grouping'),
        ),
      );
    });

    test('totp and fav are optional', () async {
      final batch = await _format.parse(
        _text('url,username,password,extra,name,grouping\nhttps://x.example.com,a,b,,n,\n'),
      );
      expect(batch.items.single.otp, isNull);
      expect(batch.items.single.favourite, isFalse);
    });

    test('a non-URL in the url column is kept as the sole value', () async {
      final batch = await _format.parse(
        _text(
          _csv([
            _header,
            ['n/a', 'a', 'b', '', '', 'Name', '', '0'],
          ]),
        ),
      );
      expect(batch.items.single.urls, ['n/a']);
    });

    test('form-fill profile rows are counted as skipped and not imported', () async {
      final csv = _csv([
        [..._header, 'profilename'],
        ['https://x.example.com', 'a', 'b', '', '', 'Login', '', '0', ''],
        ['', '', '', '', '', 'Profile one', '', '0', 'Home'],
        ['', '', '', '', '', 'Profile two', '', '0', 'Work'],
      ]);
      final batch = await _format.parse(_text(csv));
      expect(batch.items.map((i) => i.title).toList(), ['Login']);
      expect(batch.skippedCount, 2);
      expect(batch.skippedReasons, {ImportIssueCodes.skippedUnsupported: 2});
      expect(_issues(batch), [(ImportIssueCodes.formFillProfiles, null)]);
      expect(batch.issues.single.detail, '2');
    });

    test('HTML entities are decoded in name, grouping and extra, once reported', () async {
      final batch = await _format.parse(
        _text(
          _csv([
            _header,
            ['https://x.example.com', 'a', 'p&amp;q', '', 'Tom &lt;3 &#39;you&#39;', 'A &amp; B', 'X&amp;Y\\Z', '0'],
          ]),
        ),
      );
      final item = batch.items.single;
      expect(item.title, 'A & B');
      expect(item.groupPath, ['X&Y', 'Z']);
      expect(item.notes, "Tom <3 'you'");
      expect(item.password, 'p&amp;q');
      expect(_issues(batch), [(ImportIssueCodes.htmlEntitiesDecoded, null)]);
    });

    test('no entity issue when nothing was encoded', () async {
      final batch = await _format.parse(
        _text(
          _csv([
            _header,
            ['https://x.example.com', 'a', 'b', '', '', 'Plain', '', '0'],
          ]),
        ),
      );
      expect(batch.issues, isEmpty);
    });

    test('typed notes: bank account, Wi-Fi, identity and unknown types', () async {
      final batch = await _format.parse(
        _text(
          _csv([
            _header,
            [
              'http://sn',
              '',
              '',
              '',
              'NoteType:Bank Account\nLanguage:en-US\nBank Name:Example Bank\nAccount Number:12345678\n'
                  'PIN:4321\nBranch Phone:+44 20 0000\nNotes:Call first',
              'Bank',
              'Money',
              '0',
            ],
            [
              'http://sn',
              '',
              '',
              '',
              'NoteType:Wi-Fi Password\nSSID:HomeNet\nPassword:wifi-secret\nHostname:',
              'Wifi',
              '',
              '0',
            ],
            [
              'http://sn',
              '',
              '',
              '',
              'NoteType:Passport\nName:Alice\nPassport Number:X1234567\nIssue Date:May,2020',
              'Passport',
              '',
              '0',
            ],
            [
              'http://sn',
              '',
              '',
              '',
              'NoteType:Frequent Flyer\nMember:A-99\nPhone Number:0123\nLanguage:en\nNotes:',
              'Airline',
              '',
              '0',
            ],
            ['http://sn', '', '', '', 'NoteType:Server\nHostname:not a host\nUsername:ops', 'Odd host', '', '0'],
          ]),
        ),
      );
      final bank = batch.items[0];
      expect(bank.kind, ImportItemKind.bankAccount);
      expect(bank.notes, 'Call first');
      expect(
        [for (final f in bank.fields) (f.name, f.value, f.protected)],
        [
          ('Bank name', 'Example Bank', false),
          ('Account number', '12345678', true),
          ('PIN', '4321', true),
          ('Branch phone', '+44 20 0000', false),
        ],
      );

      final wifi = batch.items[1];
      expect(wifi.kind, ImportItemKind.wifi);
      expect(wifi.password, 'wifi-secret');
      expect(wifi.urls, isEmpty);
      expect([for (final f in wifi.fields) (f.name, f.value, f.protected)], [('SSID', 'HomeNet', false)]);

      final passport = batch.items[2];
      expect(passport.kind, ImportItemKind.identity);
      expect(
        [for (final f in passport.fields) (f.name, f.value, f.protected)],
        [('Name', 'Alice', false), ('Passport Number', 'X1234567', true), ('Issue Date', 'May,2020', false)],
        reason: 'dates other than card dates are kept as written',
      );

      final unknown = batch.items[3];
      expect(unknown.kind, ImportItemKind.note);
      expect(unknown.notes, isNull);
      expect(
        [for (final f in unknown.fields) (f.name, f.value, f.protected)],
        [('Member', 'A-99', false), ('Phone Number', '0123', false)],
        reason: 'phone numbers are not protected',
      );

      final oddHost = batch.items[4];
      expect(oddHost.kind, ImportItemKind.login);
      expect(oddHost.urls, isEmpty, reason: 'a value that is not a host becomes a field');
      expect(oddHost.username, 'ops');
      expect([for (final f in oddHost.fields) (f.name, f.value, f.protected)], [('Hostname', 'not a host', false)]);
    });

    test('a Credit Card with a start date and expiry that cannot be parsed keeps the raw text', () async {
      final batch = await _format.parse(
        _text(
          _csv([
            _header,
            [
              'http://sn',
              '',
              '',
              '',
              'NoteType:Credit Card\nStart Date:Smarch,2023\nExpiration Date:12/27\nType:',
              'Card',
              '',
              '0',
            ],
          ]),
        ),
      );
      expect(
        [for (final f in batch.items.single.fields) (f.name, f.value)],
        [('Start date', 'Smarch,2023'), ('Expiry', '12/27')],
      );
    });
  });
}
