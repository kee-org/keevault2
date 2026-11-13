import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/import/import_exceptions.dart';
import 'package:keevault/import/input/import_input.dart';

Uint8List _zipWith(Map<String, List<int>> files) {
  final archive = Archive();
  files.forEach((name, content) => archive.addFile(ArchiveFile(name, content.length, content)));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

void main() {
  group('ImportInput.extension', () {
    test('lower cased, without the dot', () {
      expect(ImportInput('Passwords.CSV', Uint8List(0)).extension, 'csv');
      expect(ImportInput('export.1pux', Uint8List(0)).extension, '1pux');
    });

    test('uses the last dot and ignores directories', () {
      expect(ImportInput('my.export.json', Uint8List(0)).extension, 'json');
      expect(ImportInput('/some.dir/file', Uint8List(0)).extension, '');
      expect(ImportInput(r'C:\some.dir\file', Uint8List(0)).extension, '');
    });

    test('is empty when there is no extension', () {
      expect(ImportInput('passwords', Uint8List(0)).extension, '');
      expect(ImportInput('passwords.', Uint8List(0)).extension, '');
      expect(ImportInput('.hidden', Uint8List(0)).extension, 'hidden');
    });
  });

  group('ImportInput.isZip', () {
    test('true for a zip built in memory', () {
      final input = ImportInput('export.zip', _zipWith({'a.csv': utf8.encode('x,y\n1,2\n')}));
      expect(input.isZip, isTrue);
      expect(input.zip, isNotNull);
      expect(input.zip!.findFile('a.csv'), isNotNull);
    });

    test('false for CSV text', () {
      final input = ImportInput('a.csv', Uint8List.fromList(utf8.encode('Title,UserName\n')));
      expect(input.isZip, isFalse);
      expect(input.zip, isNull);
    });

    test('false for a truncated or empty file', () {
      expect(ImportInput('a.zip', Uint8List.fromList([0x50, 0x4B])).isZip, isFalse);
      expect(ImportInput('a.zip', Uint8List(0)).zip, isNull);
    });

    test('a corrupt zip reports isZip but has no readable files', () {
      final input = ImportInput('a.zip', Uint8List.fromList([0x50, 0x4B, 0x03, 0x04, 0x00, 0x01, 0x02]));
      expect(input.isZip, isTrue);
      expect(input.zip?.files ?? [], isEmpty);
      expect(() => input.checkLimits(), returnsNormally);
    });
  });

  group('ImportInput.looksBinary', () {
    test('true for NUL bytes in the first bytes', () {
      expect(ImportInput('a.bin', Uint8List.fromList([0x41, 0x00, 0x42])).looksBinary, isTrue);
    });

    test('false for UTF-16 with a BOM', () {
      expect(ImportInput('a.txt', Uint8List.fromList([0xFF, 0xFE, 0x41, 0x00])).looksBinary, isFalse);
    });
  });

  group('ImportInput.checkLimits', () {
    test('passes for a small file', () {
      final input = ImportInput('a.csv', Uint8List.fromList(utf8.encode('a,b\n')));
      expect(() => input.checkLimits(), returnsNormally);
    });

    test('throws tooLarge when the file is over the input limit', () {
      final input = ImportInput('a.csv', Uint8List.fromList(utf8.encode('a,b\n')));
      expect(
        () => input.checkLimits(maxBytes: 3),
        throwsA(isA<ImportFormatException>().having((e) => e.code, 'code', ImportErrorCodes.tooLarge)),
      );
    });

    test('the default input limit is 100 MiB', () {
      expect(maxImportInputBytes, 100 * 1024 * 1024);
      expect(maxZipExpandedBytes, 200 * 1024 * 1024);
    });

    test('throws tooLarge when the expanded zip is over its limit', () {
      final input = ImportInput('a.zip', _zipWith({'a.csv': List.filled(100, 0x61), 'b.csv': List.filled(100, 0x62)}));
      expect(
        () => input.checkLimits(maxExpandedBytes: 150),
        throwsA(isA<ImportFormatException>().having((e) => e.code, 'code', ImportErrorCodes.tooLarge)),
      );
      expect(() => input.checkLimits(maxExpandedBytes: 200), returnsNormally);
    });

    test('an existing fixture zip is accepted', () {
      final bytes = _zipWith({
        for (final f in Directory('test/fixtures/import/dashlane/zip_contents').listSync().whereType<File>())
          f.uri.pathSegments.last: f.readAsBytesSync(),
      });
      expect(() => ImportInput('export.zip', bytes).checkLimits(), returnsNormally);
    });
  });
}
