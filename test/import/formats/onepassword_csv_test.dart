import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_exceptions.dart';
import 'package:keevault/import/import_format.dart';
import 'package:keevault/import/formats/onepassword.dart';
import 'package:keevault/import/input/import_input.dart';

final _format = OnePasswordFormat();

ImportInput _file(String path) {
  final bytes = File('test/fixtures/import/$path').readAsBytesSync();
  return ImportInput(path.split('/').last, bytes);
}

ImportInput _text(String name, String text) => ImportInput(name, Uint8List.fromList(utf8.encode(text)));

ImportInput _zipWith(Map<String, List<int>> files) {
  final archive = Archive();
  files.forEach((name, bytes) => archive.addFile(ArchiveFile(name, bytes.length, bytes)));
  return ImportInput('export.1pux', Uint8List.fromList(ZipEncoder().encode(archive)));
}

List<(String, int?)> _issues(ImportBatch batch) => [for (final i in batch.issues) (i.code, i.row)];

void main() {
  group('detect', () {
    test('1Password 8 CSV fixture is yes', () {
      expect(_format.detect(_file('onepassword/1password8_export.csv')), ImportDetection.yes);
    });

    test('other CSV exports are not yes', () {
      for (final path in [
        'apple/apple_passwords.csv',
        'generic_csv/basic.csv',
        'chrome/chrome_passwords.csv',
        'lastpass/lastpass_export.csv',
        'bitwarden/bitwarden_export.csv',
      ]) {
        expect(_format.detect(_file(path)), isNot(ImportDetection.yes), reason: path);
      }
    });

    test('a zip without export.data is maybe, and with export.data is yes', () {
      expect(_format.detect(_zipWith({'other.txt': utf8.encode('x')})), ImportDetection.maybe);
      expect(_format.detect(_zipWith({'export.data': utf8.encode('{}')})), ImportDetection.yes);
    });

    test('empty and unrelated text are no', () {
      expect(_format.detect(ImportInput('empty.csv', Uint8List(0))), ImportDetection.no);
      expect(_format.detect(_text('notes.txt', 'just some words\nand more')), ImportDetection.no);
    });
  });

  group('parse 1Password 8 CSV fixture', () {
    test('every row, with favourite, archived, tags, OTP and notes', () async {
      final batch = await _format.parse(_file('onepassword/1password8_export.csv'));
      expect(batch.format, ImportFormatId.onepassword);
      expect(batch.issues, isEmpty);
      expect(batch.skippedCount, 0);
      expect(batch.items, hasLength(3));

      final bank = batch.items[0];
      expect(bank.title, 'Example Bank');
      expect(bank.urls, ['https://bank.example.com/login']);
      expect(bank.username, 'alice@example.com');
      expect(bank.password, 'Correct-Horse-1');
      expect(
        bank.otp,
        'otpauth://totp/Example%20Bank:alice%40example.com?secret=JBSWY3DPEHPK3PXP&issuer=Example%20Bank',
      );
      expect(bank.favourite, isTrue);
      expect(bank.archived, isFalse);
      expect(bank.tags, ['Finance', 'important']);
      expect(bank.notes, 'Branch: High Street');
      expect(bank.kind, ImportItemKind.login);
      expect(bank.fields, isEmpty);
      expect(bank.sourceId, 'row 2');

      final mail = batch.items[1];
      expect(mail.title, 'Example Mail');
      expect(mail.urls, ['https://mail.example.org/']);
      expect(mail.username, 'alice');
      expect(mail.password, 'Mail-Pa55word!');
      expect(mail.otp, isNull);
      expect(mail.favourite, isFalse);
      expect(mail.archived, isFalse);
      expect(mail.tags, isEmpty);
      expect(mail.notes, isNull);
      expect(mail.sourceId, 'row 3');

      final forum = batch.items[2];
      expect(forum.title, 'Old Forum');
      expect(forum.urls, ['https://forum.example.com/']);
      expect(forum.username, 'alice');
      expect(forum.password, 'old-forum-pw');
      expect(forum.favourite, isFalse);
      expect(forum.archived, isTrue);
      expect(forum.tags, ['archived-tag']);
      expect(forum.notes, 'Multi\nline note');
      expect(forum.sourceId, 'row 4');
    });
  });

  group('parse 1Password 7 style CSV', () {
    const csv =
        'title,url,username,password,notesPlain,type,section:Foo,uuid,Recovery Hint\n'
        'GitHub,https://github.com,octocat,gh-pw,note one,Login,secret-section,uuid-1,hint one\n'
        'Bare,,,bare-pw,,,,,\n'
        ',,,,,,,,\n';

    test('section columns are ignored, unknown columns become fields, empty rows are silent', () async {
      final batch = await _format.parse(_text('1password7.csv', csv));
      expect(batch.issues, isEmpty);
      expect(batch.skippedCount, 0);
      expect(batch.items, hasLength(2));

      final github = batch.items[0];
      expect(github.title, 'GitHub');
      expect(github.urls, ['https://github.com']);
      expect(github.username, 'octocat');
      expect(github.password, 'gh-pw');
      expect(github.notes, 'note one');
      expect(github.fields.map((f) => (f.name, f.value, f.protected)).toList(), [
        ('Type', 'Login', false),
        ('Recovery Hint', 'hint one', false),
      ]);
      expect(github.sourceId, 'row 2');

      final bare = batch.items[1];
      expect(bare.title, 'Bare');
      expect(bare.urls, isEmpty);
      expect(bare.username, isNull);
      expect(bare.password, 'bare-pw');
      expect(bare.notes, isNull);
      expect(bare.fields, isEmpty);
      expect(bare.sourceId, 'row 3');
    });

    test('a missing Title or Password column is rejected and named', () async {
      await expectLater(
        _format.parse(_text('x.csv', 'title,username\nA,b\n')),
        throwsA(
          isA<ImportFormatException>()
              .having((e) => e.code, 'code', ImportErrorCodes.missingColumns)
              .having((e) => e.detail, 'detail', 'Password'),
        ),
      );
      await expectLater(
        _format.parse(_text('x.csv', 'url,username\nA,b\n')),
        throwsA(isA<ImportFormatException>().having((e) => e.detail, 'detail', 'Title, Password')),
      );
    });
  });

  group('parse details', () {
    test('favourite and archived are case-insensitive, tags are trimmed and deduplicated', () async {
      const csv =
          'Title,Url,Username,Password,OTPAuth,Favorite,Archived,Tags,Notes\n'
          'A,,,pw,,TRUE,True," work , home,work,,",\n';
      final batch = await _format.parse(_text('a.csv', csv));
      final item = batch.items.single;
      expect(item.favourite, isTrue);
      expect(item.archived, isTrue);
      expect(item.tags, ['work', 'home']);
      expect(item.notes, isNull);
    });

    test('a URL column with an android app reference moves the package out of the URLs', () async {
      const csv =
          'Title,Url,Username,Password,OTPAuth,Favorite,Archived,Tags,Notes\n'
          'App,android://abc@com.example.app/,u,pw,,false,false,,\n';
      final batch = await _format.parse(_text('a.csv', csv));
      expect(batch.items.single.urls, isEmpty);
      expect(batch.items.single.androidPackages, ['com.example.app']);
    });

    test('a row with too few fields is padded and reported', () async {
      const csv =
          'Title,Url,Username,Password,OTPAuth,Favorite,Archived,Tags,Notes\n'
          'Short,https://short.example.com\n';
      final batch = await _format.parse(_text('a.csv', csv));
      expect(batch.items.single.title, 'Short');
      expect(batch.items.single.urls, ['https://short.example.com']);
      expect(batch.items.single.password, isNull);
      expect(_issues(batch), [(ImportIssueCodes.rowTooShort, 2)]);
    });

    test('a Latin-1 file is decoded with a notUtf8 warning', () async {
      // 0xE9 is 'é' in Windows-1252 and not valid UTF-8 on its own.
      final bytes = Uint8List.fromList([...utf8.encode('Title,Password\nCaf'), 0xE9, ...utf8.encode(',pw\n')]);
      final batch = await _format.parse(ImportInput('latin.csv', bytes));
      expect(batch.items.single.title, 'Café');
      expect(_issues(batch), [(ImportIssueCodes.notUtf8, null)]);
    });

    test('header only gives an empty batch', () async {
      final batch = await _format.parse(
        _text('h.csv', 'Title,Url,Username,Password,OTPAuth,Favorite,Archived,Tags,Notes\n'),
      );
      expect(batch.items, isEmpty);
      expect(batch.issues, isEmpty);
    });

    test('a 1PUX zip with no accounts gives an empty batch', () async {
      final batch = await _format.parse(_zipWith({'export.data': utf8.encode('{}')}));
      expect(batch.items, isEmpty);
      expect(batch.issues, isEmpty);
    });
  });
}
