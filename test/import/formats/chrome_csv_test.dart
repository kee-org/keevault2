import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_exceptions.dart';
import 'package:keevault/import/import_format.dart';
import 'package:keevault/import/formats/chrome_csv.dart';
import 'package:keevault/import/input/import_input.dart';

final _format = ChromeCsvFormat();

ImportInput _fixture(String name) {
  final bytes = File('test/fixtures/import/chrome/$name').readAsBytesSync();
  return ImportInput(name, bytes);
}

ImportInput _text(String name, String text) => ImportInput(name, Uint8List.fromList(text.codeUnits));

void main() {
  group('detect', () {
    test('both chrome fixtures are yes', () {
      expect(_format.detect(_fixture('chrome_passwords.csv')), ImportDetection.yes);
      expect(_format.detect(_fixture('chrome_passwords_no_note_column.csv')), ImportDetection.yes);
    });

    test('generic_csv basic.csv is not yes', () {
      final basic = ImportInput('basic.csv', File('test/fixtures/import/generic_csv/basic.csv').readAsBytesSync());
      expect(_format.detect(basic), isNot(ImportDetection.yes));
    });

    test('lastpass export is not yes (it has grouping)', () {
      final lastpass = ImportInput(
        'lastpass_export.csv',
        File('test/fixtures/import/lastpass/lastpass_export.csv').readAsBytesSync(),
      );
      expect(_format.detect(lastpass), isNot(ImportDetection.yes));
    });

    test('empty input is no', () {
      expect(_format.detect(ImportInput('empty.csv', Uint8List(0))), ImportDetection.no);
    });
  });

  group('parse chrome_passwords.csv', () {
    late ImportBatch batch;

    setUp(() async {
      batch = await _format.parse(_fixture('chrome_passwords.csv'));
    });

    test('batch level', () {
      expect(batch.format, ImportFormatId.chrome);
      expect(batch.issues, isEmpty);
      expect(batch.skippedCount, 0);
      expect(batch.items, hasLength(6));
    });

    test('bank row with a note column that is empty', () {
      final item = batch.items[0];
      expect(item.title, 'bank.example.com');
      expect(item.username, 'alice@example.com');
      expect(item.password, 'Correct-Horse-1');
      expect(item.urls, ['https://bank.example.com/login']);
      expect(item.androidPackages, isEmpty);
      expect(item.notes, isNull);
      expect(item.otp, isNull);
      expect(item.kind, ImportItemKind.login);
      expect(item.sourceId, 'row 2');
    });

    test('note is kept', () {
      final item = batch.items[1];
      expect(item.title, 'mail.example.org');
      expect(item.notes, 'Recovery email is the work one');
      expect(item.sourceId, 'row 3');
    });

    test('android row without a name takes the package as its title', () {
      final item = batch.items[2];
      expect(item.title, 'com.example.chat');
      expect(item.urls, isEmpty);
      expect(item.androidPackages, ['com.example.chat']);
      expect(item.username, 'alice_chat');
      expect(item.password, 'chat-app-pw');
      expect(item.sourceId, 'row 4');
    });

    test('android row with a name keeps the name', () {
      final item = batch.items[3];
      expect(item.title, 'Example Chat');
      expect(item.urls, isEmpty);
      expect(item.androidPackages, ['com.example.bank']);
    });

    test('empty username is null, password kept', () {
      final item = batch.items[4];
      expect(item.title, 'shop.example.net');
      expect(item.username, isNull);
      expect(item.password, 'password-without-username');
    });

    test('quoted username, escaped quote in password, multi-line note', () {
      final item = batch.items[5];
      expect(item.title, 'example.com');
      expect(item.username, 'user, with comma');
      expect(item.password, 'pw "quoted"');
      expect(item.notes, 'Multi\nline note');
      expect(item.sourceId, 'row 7');
    });
  });

  test('chrome_passwords_no_note_column.csv has no notes', () async {
    final batch = await _format.parse(_fixture('chrome_passwords_no_note_column.csv'));
    expect(batch.items, hasLength(1));
    final item = batch.items.single;
    expect(item.title, 'old.example.com');
    expect(item.urls, ['https://old.example.com/']);
    expect(item.username, 'olduser');
    expect(item.password, 'old-chrome-pw');
    expect(item.notes, isNull);
  });

  group('edge cases', () {
    test('a row with only a note is skipped silently', () async {
      final batch = await _format.parse(_text('note_only.csv', 'name,url,username,password,note\n,,,,just a note\n'));
      expect(batch.items, isEmpty);
      expect(batch.skippedCount, 0);
      expect(batch.issues, isEmpty);
    });

    test('empty rows are skipped silently', () async {
      final batch = await _format.parse(_text('blank.csv', 'name,url,username,password\n,,,\n\n'));
      expect(batch.items, isEmpty);
      expect(batch.skippedCount, 0);
    });

    test('header only gives an empty batch', () async {
      final batch = await _format.parse(_text('header.csv', 'name,url,username,password,note\n'));
      expect(batch.items, isEmpty);
      expect(batch.issues, isEmpty);
    });

    test('missing required columns are named', () async {
      expect(
        () => _format.parse(_text('missing.csv', 'name,url,password\nx,https://a.example.com,p\n')),
        throwsA(
          isA<ImportFormatException>()
              .having((e) => e.code, 'code', ImportErrorCodes.missingColumns)
              .having((e) => e.detail, 'detail', 'username'),
        ),
      );
    });

    test('a host-only URL becomes the title when name is empty', () async {
      final batch = await _format.parse(
        _text('host.csv', 'name,url,username,password\n,https://www.example.org/x,u,p\n'),
      );
      expect(batch.items.single.title, 'www.example.org');
    });
  });
}
