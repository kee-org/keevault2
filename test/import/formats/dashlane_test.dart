import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_exceptions.dart';
import 'package:keevault/import/import_format.dart';
import 'package:keevault/import/formats/dashlane.dart';
import 'package:keevault/import/input/import_input.dart';

final _format = DashlaneFormat();

const _zipDir = 'test/fixtures/import/dashlane/zip_contents';

ImportInput _fixture(String path) =>
    ImportInput(path.split('/').last, File('test/fixtures/import/$path').readAsBytesSync());

/// The five CSV files of the fixture zip, as they are in the folder.
Map<String, List<int>> _zipContents() => {
  for (final file in Directory(_zipDir).listSync().whereType<File>())
    file.uri.pathSegments.last: file.readAsBytesSync(),
};

Uint8List _zip(Map<String, List<int>> files) {
  final archive = Archive();
  files.forEach((name, bytes) => archive.addFile(ArchiveFile(name, bytes.length, bytes)));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

ImportInput _zipInput(Map<String, List<int>> files) => ImportInput('dashlane-export.zip', _zip(files));

ImportInput _text(String name, String text) => ImportInput(name, Uint8List.fromList(utf8.encode(text)));

/// Name, value and protection of each field, in order.
List<(String, String, bool)> _fields(ImportedItem item) => [
  for (final f in item.fields) (f.name, f.value, f.protected),
];

void main() {
  group('zip of the five CSV files', () {
    late ImportBatch batch;

    setUpAll(() async {
      batch = await _format.parse(_zipInput(_zipContents()));
    });

    test('is parsed as Dashlane with every item and no skipped rows', () {
      expect(batch.format, ImportFormatId.dashlane);
      expect(batch.items, hasLength(12));
      expect(batch.skippedCount, 0);
      expect(batch.issues, isEmpty);
    });

    test('credentials: fields, URLs, OTP, groups and extra usernames', () {
      final items = batch.items.where((i) => i.kind == ImportItemKind.login).toList();
      expect(items, hasLength(4));

      final bank = items[0];
      expect(bank.title, 'Example Bank');
      expect(bank.username, 'alice@example.com');
      expect(bank.password, 'Correct-Horse-1');
      expect(bank.notes, 'Branch: High Street');
      expect(bank.urls, ['https://bank.example.com']);
      expect(bank.otp, 'JBSWY3DPEHPK3PXP');
      expect(bank.groupPath, ['Finance']);
      expect(_fields(bank), [('Username 2', 'alice', false)]);
      expect(bank.sourceId, 'credentials.csv row 2');

      final mail = items[1];
      expect(mail.title, 'Example Mail');
      expect(mail.username, 'alice');
      expect(mail.password, 'Mail-Pa55word!');
      expect(mail.notes, isNull);
      expect(mail.urls, ['https://mail.example.org']);
      expect(mail.otp, isNull);
      expect(mail.groupPath, isEmpty);
      expect(mail.fields, isEmpty);

      final router = items[2];
      expect(router.title, 'Router');
      expect(router.username, 'admin');
      expect(router.notes, 'Multi\nline note');
      expect(router.urls, ['http://192.168.1.1']);
      expect(router.groupPath, ['Home']);
      expect(router.sourceId, 'credentials.csv row 4');

      final lonely = items[3];
      expect(lonely.title, 'Password only');
      expect(lonely.username, isNull);
      expect(lonely.password, 'lonely-pw');
      expect(lonely.urls, ['https://lonely.example.com']);
    });

    test('secure notes go in the Secure notes group', () {
      final notes = batch.items.where((i) => i.kind == ImportItemKind.note).toList();
      expect(notes, hasLength(2));
      expect(notes[0].title, 'Wifi details');
      expect(notes[0].notes, 'SSID: ExampleNet\nKey: wifi-secret');
      expect(notes[0].groupPath, ['Secure notes']);
      expect(notes[1].title, 'Recovery codes');
      expect(notes[1].notes, '1111-2222 3333-4444');
      expect(notes[1].sourceId, 'securenotes.csv row 4');
    });

    test('credit card: cardholder, protected number and code, MM/YYYY expiry', () {
      final card = batch.items.firstWhere((i) => i.kind == ImportItemKind.card);
      expect(card.title, 'Example Visa');
      expect(card.groupPath, ['Payments']);
      expect(card.username, isNull);
      expect(card.password, isNull);
      expect(_fields(card), [
        ('Cardholder', 'Alice Example', false),
        ('Card number', '4111111111111111', true),
        ('Expiry', '12/2027', false),
        ('Security code', '123', true),
        ('Country', 'GB', false),
      ]);
    });

    test('bank account: holder, protected account number, routing number, bank and country', () {
      final bank = batch.items.firstWhere((i) => i.kind == ImportItemKind.bankAccount);
      expect(bank.title, 'Example Current Account');
      expect(bank.groupPath, ['Payments']);
      expect(_fields(bank), [
        ('Account holder', 'Alice Example', false),
        ('Account number', '12345678', true),
        ('Routing number', '40-00-00', false),
        ('Bank', 'Example Bank plc', false),
        ('Country', 'GB', false),
      ]);
    });

    test('ids: titled by name and type, protected number, zero-padded dates', () {
      final ids = batch.items.where((i) => i.kind == ImportItemKind.identity && i.groupPath.first == 'IDs').toList();
      expect(ids, hasLength(2));

      expect(ids[0].title, 'Alice Example passport');
      expect(ids[0].groupPath, ['IDs']);
      expect(_fields(ids[0]), [
        ('Passport number', '123456789', true),
        ('Issue date', '2020-01-05', false),
        ('Expiration date', '2030-01-04', false),
        ('Place of issue', 'GB', false),
      ]);
      expect(ids[0].sourceId, 'ids.csv row 2');

      expect(ids[1].title, 'Alice Example license');
      expect(_fields(ids[1]), [
        ('License number', 'EXAMP123456AB9CD', true),
        ('Issue date', '2019-06-01', false),
        ('Expiration date', '2029-06-01', false),
        ('Place of issue', 'GB', false),
      ]);
    });

    test('personal info: one identity per type, values as fields in file order', () {
      final info = batch.items.where((i) => i.groupPath.contains('Personal info')).toList();
      expect(info.map((i) => i.title), ['Name', 'Email']);

      expect(_fields(info[0]), [
        ('Title', 'Ms', false),
        ('First name', 'Alice', false),
        ('Last name', 'Example', false),
        ('Date of birth', '1990-01-01', false),
        ('Place of birth', 'London', false),
      ]);
      expect(info[0].kind, ImportItemKind.identity);

      expect(_fields(info[1]), [
        ('Email', 'alice@example.com', false),
        ('Email type', 'PERSO', false),
        ('Item name', 'Personal email', false),
      ]);
    });
  });

  test('a zip with only the credentials file is parsed', () async {
    final batch = await _format.parse(_zipInput({'credentials.csv': _zipContents()['credentials.csv']!}));
    expect(batch.items.map((i) => i.title), ['Example Bank', 'Example Mail', 'Router', 'Password only']);
  });

  test('files are identified by header, not by name', () async {
    final renamed = {'export-1.csv': _zipContents()['ids.csv']!, 'whatever.csv': _zipContents()['payments.csv']!};
    final batch = await _format.parse(_zipInput(renamed));
    expect(batch.items.map((i) => i.title), [
      'Alice Example passport',
      'Alice Example license',
      'Example Visa',
      'Example Current Account',
    ]);
  });

  test('an unknown CSV in the zip is ignored and its rows are counted as skipped', () async {
    final files = {
      'credentials.csv': _zipContents()['credentials.csv']!,
      'stats/unknown.csv': utf8.encode('a,b\n1,2\n3,4\n'),
      // Metadata that a Mac adds to zips: ignored without being read.
      '__MACOSX/stats/._unknown.csv': utf8.encode('garbage'),
      '.hidden.csv': utf8.encode('username,password,title\nx,y,z\n'),
    };
    final batch = await _format.parse(_zipInput(files));
    expect(batch.items, hasLength(4));
    expect(batch.skippedCount, 2);
    expect(batch.skippedReasons, {ImportIssueCodes.skippedUnsupported: 2});
  });

  test('a zip with no recognised CSV is unrecognised', () async {
    final input = _zipInput({'other.csv': utf8.encode('a,b\n1,2\n'), 'readme.txt': utf8.encode('hello')});
    await expectLater(
      _format.parse(input),
      throwsA(isA<ImportFormatException>().having((e) => e.code, 'code', ImportErrorCodes.unrecognised)),
    );
  });

  group('single CSV files', () {
    test('each file of the zip is recognised on its own', () async {
      final expected = {
        'credentials.csv': 4,
        'securenotes.csv': 2,
        'payments.csv': 2,
        'ids.csv': 2,
        'personalInfo.csv': 2,
      };
      for (final entry in expected.entries) {
        final batch = await _format.parse(_text(entry.key, utf8.decode(_zipContents()[entry.key]!)));
        expect(batch.items, hasLength(entry.value), reason: entry.key);
      }
    });

    test('the credentials file with otpUrl gives the URI as the OTP', () async {
      final batch = await _format.parse(_fixture('dashlane/credentials_otpurl_variant.csv'));
      expect(batch.items, hasLength(1));
      final item = batch.items.single;
      expect(item.title, 'Example OTP Site');
      expect(item.username, 'alice');
      expect(item.password, 'otp-site-pw');
      expect(item.urls, ['https://otp.example.com']);
      expect(item.otp, 'otpauth://totp/Example:alice?secret=JBSWY3DPEHPK3PXP&issuer=Example');
      expect(item.sourceId, 'credentials_otpurl_variant.csv row 2');
    });

    test('a CSV with no recognised header is unrecognised', () async {
      await expectLater(
        _format.parse(_text('other.csv', 'a,b\n1,2\n')),
        throwsA(isA<ImportFormatException>().having((e) => e.code, 'code', ImportErrorCodes.unrecognised)),
      );
    });

    test('an empty file gives an empty batch', () async {
      final batch = await _format.parse(_text('empty.csv', ''));
      expect(batch.items, isEmpty);
      expect(batch.issues, isEmpty);
    });
  });

  group('legacy JSON export', () {
    late ImportBatch batch;

    setUpAll(() async {
      batch = await _format.parse(_fixture('dashlane/legacy_export.json'));
    });

    test('AUTHENTIFIANT entries become logins', () {
      expect(batch.items, hasLength(3));

      final bank = batch.items[0];
      expect(bank.title, 'Example Bank');
      expect(bank.username, 'alice@example.com');
      expect(bank.password, 'Correct-Horse-1');
      expect(bank.notes, 'Branch: High Street');
      expect(bank.urls, ['bank.example.com']);
      expect(bank.fields, isEmpty, reason: 'email equals the login');

      final mail = batch.items[1];
      expect(mail.title, 'Example Mail');
      expect(mail.username, isNull);
      expect(mail.password, 'Mail-Pa55word!');
      expect(mail.notes, 'Line one\r\nLine two', reason: 'notes are kept as written');
      expect(mail.urls, ['mail.example.org']);
      expect(_fields(mail), [('Email', 'alice@example.com', false)]);
      expect(mail.kind, ImportItemKind.login);
    });

    test('SECURENOTE entries become notes in the Secure notes group', () {
      final note = batch.items[2];
      expect(note.title, 'Wifi details');
      expect(note.notes, 'Wifi key: wifi-secret');
      expect(note.kind, ImportItemKind.note);
      expect(note.groupPath, ['Secure notes']);
      expect(note.sourceId, 'SECURENOTE entry 1');
    });

    test('other arrays become one note per object, grouped under the key, and nulls never throw', () async {
      final input = _text(
        'export.json',
        jsonEncode({
          'PAYMENTS': [
            {
              'name': 'Visa',
              'number': 4111,
              'cvv': null,
              'nested': {'a': 1},
              'active': true,
            },
            'not an object',
          ],
          'AUTHENTIFIANT': [
            {'title': null, 'login': null, 'password': null, 'domain': null, 'note': null},
          ],
        }),
      );
      final parsed = await _format.parse(input);
      expect(parsed.items, hasLength(1));
      final visa = parsed.items.single;
      expect(visa.title, 'Visa');
      expect(visa.kind, ImportItemKind.note);
      expect(visa.groupPath, ['PAYMENTS']);
      expect(_fields(visa), [('name', 'Visa', false), ('number', '4111', false), ('active', 'true', false)]);
      expect(parsed.skippedCount, 1);
    });

    test('a JSON object without any array is unrecognised', () async {
      await expectLater(
        _format.parse(_text('x.json', '{"a": 1}')),
        throwsA(isA<ImportFormatException>().having((e) => e.code, 'code', ImportErrorCodes.unrecognised)),
      );
    });
  });

  group('encrypted .dash archive', () {
    test('is refused by extension', () async {
      final input = ImportInput('export.dash', Uint8List.fromList([1, 2, 3, 4, 5]));
      await expectLater(
        _format.parse(input),
        throwsA(isA<ImportFormatException>().having((e) => e.code, 'code', ImportErrorCodes.dashlaneEncrypted)),
      );
    });

    test('is refused when a binary file has no zip or text content', () async {
      final bytes = Uint8List.fromList([0x44, 0x41, 0x53, 0x48, 0, 0, 0, 0x7f, 0x00, 0x10]);
      await expectLater(
        _format.parse(ImportInput('export.bin', bytes)),
        throwsA(isA<ImportFormatException>().having((e) => e.code, 'code', ImportErrorCodes.dashlaneEncrypted)),
      );
    });
  });

  group('detect', () {
    test('the zip is yes', () {
      expect(_format.detect(_zipInput(_zipContents())), ImportDetection.yes);
    });

    test('a zip with no Dashlane CSV is no', () {
      expect(_format.detect(_zipInput({'other.csv': utf8.encode('a,b\n1,2\n')})), ImportDetection.no);
    });

    test('every CSV of the zip, the otpUrl variant and the legacy JSON are yes', () {
      for (final name in _zipContents().keys) {
        expect(_format.detect(_text(name, utf8.decode(_zipContents()[name]!))), ImportDetection.yes, reason: name);
      }
      expect(_format.detect(_fixture('dashlane/credentials_otpurl_variant.csv')), ImportDetection.yes);
      expect(_format.detect(_fixture('dashlane/legacy_export.json')), ImportDetection.yes);
    });

    test('a .dash file is maybe', () {
      expect(_format.detect(ImportInput('export.dash', Uint8List.fromList([1, 2, 3]))), ImportDetection.maybe);
    });

    test('a credentials file with only username, password and title is maybe, not yes', () {
      expect(_format.detect(_text('x.csv', 'Title,UserName,Password\na,b,c\n')), ImportDetection.maybe);
    });

    test('CSV exports of other managers and the generic CSV are not yes', () {
      final others = <String>[
        for (final dir in ['chrome', 'firefox', 'apple', 'lastpass', 'generic_csv', 'bitwarden', 'cxf'])
          for (final file in Directory('test/fixtures/import/$dir').listSync().whereType<File>())
            'test/fixtures/import/$dir/${file.uri.pathSegments.last}',
        for (final file in Directory('test/fixtures/import/onepassword').listSync().whereType<File>())
          if (file.path.endsWith('.csv')) file.path,
      ];
      expect(others.length, greaterThan(20));
      for (final path in others) {
        final relative = path.substring('test/fixtures/import/'.length);
        expect(_format.detect(_fixture(relative)), isNot(ImportDetection.yes), reason: relative);
      }
    });
  });
}
