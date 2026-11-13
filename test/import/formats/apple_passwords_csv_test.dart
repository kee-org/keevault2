import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_exceptions.dart';
import 'package:keevault/import/import_format.dart';
import 'package:keevault/import/formats/apple_passwords_csv.dart';
import 'package:keevault/import/input/import_input.dart';

final _format = ApplePasswordsCsvFormat();

ImportInput _fixture(String folder, String name) {
  final bytes = File('test/fixtures/import/$folder/$name').readAsBytesSync();
  return ImportInput(name, bytes);
}

ImportInput _text(String name, String text) => ImportInput(name, Uint8List.fromList(text.codeUnits));

void main() {
  group('detect', () {
    test('apple_passwords.csv is yes', () {
      expect(_format.detect(_fixture('apple', 'apple_passwords.csv')), ImportDetection.yes);
    });

    test('legacy Safari export with Url is yes', () {
      expect(_format.detect(_fixture('apple', 'safari_legacy_url_header.csv')), ImportDetection.yes);
    });

    test('chrome export is maybe (no Title, no OTPAuth)', () {
      expect(_format.detect(_fixture('chrome', 'chrome_passwords.csv')), ImportDetection.maybe);
    });

    test('generic_csv basic.csv is not yes', () {
      expect(_format.detect(_fixture('generic_csv', 'basic.csv')), isNot(ImportDetection.yes));
    });

    test('core columns without OTPAuth are maybe', () {
      expect(
        _format.detect(_text('no_otp.csv', 'Title,URL,Username,Password\nx,https://a.example.com,u,p\n')),
        ImportDetection.maybe,
      );
    });

    test('empty input is no', () {
      expect(_format.detect(ImportInput('empty.csv', Uint8List(0))), ImportDetection.no);
    });
  });

  group('parse apple_passwords.csv', () {
    late ImportBatch batch;

    setUp(() async {
      batch = await _format.parse(_fixture('apple', 'apple_passwords.csv'));
    });

    test('batch level', () {
      expect(batch.format, ImportFormatId.apple);
      expect(batch.issues, isEmpty);
      expect(batch.skippedCount, 0);
      expect(batch.items, hasLength(4));
    });

    test('login with a SHA-1 6 digit TOTP kept raw, empty notes are null', () {
      final item = batch.items[0];
      expect(item.title, 'bank.example.com (alice@example.com)');
      expect(item.urls, ['https://bank.example.com/']);
      expect(item.username, 'alice@example.com');
      expect(item.password, 'Correct-Horse-1');
      expect(item.notes, isNull);
      expect(
        item.otp,
        'otpauth://totp/bank.example.com:alice%40example.com?secret=JBSWY3DPEHPK3PXP&issuer=bank.example.com'
        '&algorithm=SHA1&digits=6&period=30',
      );
      expect(item.kind, ImportItemKind.login);
      expect(item.sourceId, 'row 2');
    });

    test('multi-line quoted notes', () {
      final item = batch.items[1];
      expect(item.title, 'mail.example.org');
      expect(item.notes, 'Notes added in\nthe Passwords app');
      expect(item.otp, isNull);
      expect(item.sourceId, 'row 3');
    });

    test('entry without a URL has no urls', () {
      final item = batch.items[2];
      expect(item.title, 'Wi-Fi style entry without URL');
      expect(item.urls, isEmpty);
      expect(item.androidPackages, isEmpty);
      expect(item.username, 'guest');
      expect(item.password, 'guest-pw');
      expect(item.otp, isNull);
      expect(item.sourceId, 'row 5');
    });

    test('SHA-256 8 digit TOTP is kept raw', () {
      final item = batch.items[3];
      expect(item.title, 'Example App');
      expect(item.urls, ['https://app.example.com/']);
      expect(
        item.otp,
        'otpauth://totp/Example%20App:alice?secret=KRSXG5CTMVRXEZLUKN2XAZLSKNSWG4TFOQ&issuer=Example%20App'
        '&digits=8&period=30&algorithm=SHA256',
      );
      expect(item.sourceId, 'row 6');
    });
  });

  test('safari_legacy_url_header.csv: Url header is read as the URL column', () async {
    final batch = await _format.parse(_fixture('apple', 'safari_legacy_url_header.csv'));
    expect(batch.issues, isEmpty);
    expect(batch.items, hasLength(1));
    final item = batch.items.single;
    expect(item.title, 'legacy.example.com');
    expect(item.urls, ['https://legacy.example.com/']);
    expect(item.username, 'legacyuser');
    expect(item.password, 'legacy-pw');
    expect(item.notes, 'Older Safari exports used "Url"');
    expect(item.otp, isNull);
  });

  group('edge cases', () {
    test('empty rows are skipped silently', () async {
      final batch = await _format.parse(_text('blank.csv', 'Title,URL,Username,Password,Notes,OTPAuth\n,,,,,\n'));
      expect(batch.items, isEmpty);
      expect(batch.skippedCount, 0);
    });

    test('missing URL column is named in the exception', () async {
      expect(
        () => _format.parse(_text('missing.csv', 'Title,Username,Password,OTPAuth\nx,u,p,\n')),
        throwsA(
          isA<ImportFormatException>()
              .having((e) => e.code, 'code', ImportErrorCodes.missingColumns)
              .having((e) => e.detail, 'detail', 'URL'),
        ),
      );
    });
  });
}
