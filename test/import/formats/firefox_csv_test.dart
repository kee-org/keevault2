import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_format.dart';
import 'package:keevault/import/formats/firefox_csv.dart';
import 'package:keevault/import/input/import_input.dart';

final _format = FirefoxCsvFormat();

ImportInput _fixture(String folder, String name) {
  final bytes = File('test/fixtures/import/$folder/$name').readAsBytesSync();
  return ImportInput(name, bytes);
}

ImportInput _text(String name, String text) => ImportInput(name, Uint8List.fromList(text.codeUnits));

void main() {
  group('detect', () {
    test('firefox_logins.csv is yes', () {
      expect(_format.detect(_fixture('firefox', 'firefox_logins.csv')), ImportDetection.yes);
    });

    test('chrome export is not yes (no httpRealm, formActionOrigin or guid)', () {
      expect(_format.detect(_fixture('chrome', 'chrome_passwords.csv')), isNot(ImportDetection.yes));
    });

    test('lastpass export is not yes', () {
      expect(_format.detect(_fixture('lastpass', 'lastpass_export.csv')), isNot(ImportDetection.yes));
    });

    test('empty input is no', () {
      expect(_format.detect(ImportInput('empty.csv', Uint8List(0))), ImportDetection.no);
    });
  });

  group('parse firefox_logins.csv', () {
    late ImportBatch batch;

    setUp(() async {
      batch = await _format.parse(_fixture('firefox', 'firefox_logins.csv'));
    });

    test('batch level: the Firefox Accounts row is skipped and counted', () {
      expect(batch.format, ImportFormatId.firefox);
      expect(batch.issues, isEmpty);
      expect(batch.skippedCount, 1);
      expect(batch.skippedReasons, {ImportIssueCodes.skippedFirefoxAccount: 1});
      expect(batch.items, hasLength(4));
    });

    test('bank row: formActionOrigin on the same host is not added, timestamps are UTC', () {
      final item = batch.items[0];
      expect(item.title, 'bank.example.com');
      expect(item.username, 'alice@example.com');
      expect(item.password, 'Correct-Horse-1');
      expect(item.urls, ['https://bank.example.com']);
      expect(item.fields, isEmpty);
      expect(item.created, DateTime.utc(2021, 1, 1));
      expect(item.modified, DateTime.utc(2022, 4, 15, 5, 20));
      expect(item.kind, ImportItemKind.login);
      expect(item.sourceId, 'row 2');
    });

    test('intranet row: httpRealm is kept as the item realm, not as a field', () {
      final item = batch.items[1];
      expect(item.title, 'intranet.example.com');
      expect(item.username, 'bob');
      expect(item.httpRealm, 'Example Intranet');
      expect(item.fields, isEmpty);
      expect(item.created, DateTime.utc(2021, 2, 1));
      expect(item.modified, DateTime.utc(2021, 2, 1));
      expect(item.sourceId, 'row 3');
    });

    test('shop row: empty username is null, formActionOrigin on another host is an extra URL', () {
      final item = batch.items[2];
      expect(item.title, 'shop.example.net');
      expect(item.username, isNull);
      expect(item.password, 'pw-no-user');
      expect(item.urls, ['https://shop.example.net', 'https://checkout.example.net']);
      expect(item.created, DateTime.utc(2021, 5, 3));
      expect(item.sourceId, 'row 5');
    });

    test('quote row: a comma and an escaped quote in the password', () {
      final item = batch.items[3];
      expect(item.title, 'quote.example.com');
      expect(item.username, 'carol');
      expect(item.password, 'pa,ss"word');
      expect(item.urls, ['https://quote.example.com']);
      expect(item.created, DateTime.utc(2021, 8, 26, 17, 46, 40));
      expect(item.sourceId, 'row 6');
    });
  });

  group('edge cases', () {
    test('formActionOrigin with chrome:// is ignored', () async {
      final batch = await _format.parse(
        _text(
          'fao.csv',
          'url,username,password,httpRealm,formActionOrigin,guid,timeCreated,timeLastUsed,timePasswordChanged\n'
              'https://a.example.com,u,p,,chrome://FirefoxAccounts,{g},,,\n',
        ),
      );
      expect(batch.items.single.urls, ['https://a.example.com']);
    });

    test('unparsable and empty timestamps are null', () async {
      final batch = await _format.parse(
        _text(
          'times.csv',
          'url,username,password,httpRealm,formActionOrigin,guid,timeCreated,timeLastUsed,timePasswordChanged\n'
              'https://a.example.com,u,p,,,{g},yesterday,,\n',
        ),
      );
      expect(batch.items.single.created, isNull);
      expect(batch.items.single.modified, isNull);
    });

    test('empty rows are skipped silently', () async {
      final batch = await _format.parse(
        _text('blank.csv', 'url,username,password,httpRealm,formActionOrigin,guid\n,,,,,\n'),
      );
      expect(batch.items, isEmpty);
      expect(batch.skippedCount, 0);
    });

    test('header only gives an empty batch', () async {
      final batch = await _format.parse(_text('header.csv', 'url,username,password,httpRealm,formActionOrigin,guid\n'));
      expect(batch.items, isEmpty);
    });
  });
}
