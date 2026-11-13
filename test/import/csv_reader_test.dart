import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_exceptions.dart';
import 'package:keevault/import/input/csv_reader.dart';
import 'package:keevault/import/input/text_decoding.dart';

const _generic = 'test/fixtures/import/generic_csv';

String _fixture(String name) => decodeImportText(File('$_generic/$name').readAsBytesSync()).text;

/// Test-local writer: quotes a field when it holds the delimiter, a quote or a line break.
String writeCsv(List<List<String>> rows, {String delimiter = ','}) {
  String field(String v) {
    final needsQuotes = v.contains(delimiter) || v.contains('"') || v.contains('\n') || v.contains('\r');
    return needsQuotes ? '"${v.replaceAll('"', '""')}"' : v;
  }

  return rows.map((row) => row.map(field).join(delimiter)).join('\n');
}

void main() {
  group('delimiter sniffing', () {
    test('comma is the default and the first candidate', () {
      final table = readCsv('Title,UserName,Password\nA,b,c\n');
      expect(table.delimiter, ',');
      expect(table.headers, ['Title', 'UserName', 'Password']);
    });

    test('semicolon fixture is sniffed', () {
      final table = readCsv(_fixture('semicolon_delimited.csv'));
      expect(table.delimiter, ';');
      expect(table.headers, ['Title', 'UserName', 'Password', 'URL', 'Notes']);
      expect(table.rows, hasLength(2));
      expect(table.rows[1].values, ['Quoted; Title', 'hank', 'pw;with;semicolons', 'https://semi2.example.com/', '']);
    });

    test('UTF-16 tab-separated fixture is sniffed as tab', () {
      final bytes = File('$_generic/utf16le_tab_separated.txt').readAsBytesSync();
      final table = readCsv(decodeImportText(bytes).text);
      expect(table.delimiter, '\t');
      expect(table.headers, ['Title', 'UserName', 'Password', 'URL', 'Notes']);
      expect(table.rows, isNotEmpty);
      expect(table.rows.first.values[0], 'Tab Site');
      expect(table.rows.first.values[1], 'larry');
    });

    test('delimiters inside quotes in the header are ignored', () {
      final table = readCsv('"Name;with;semicolons"\tTitle\n"a;b"\tc\n');
      expect(table.delimiter, '\t');
      expect(table.headers, ['Name;with;semicolons', 'Title']);
    });

    test('a candidate in quotes does not count, the next one outside quotes wins', () {
      final table = readCsv('"a,b";c\n1;2\n');
      expect(table.delimiter, ';');
      expect(table.headers, ['a,b', 'c']);
    });

    test('an explicit delimiter overrides sniffing', () {
      final table = readCsv('a,b;c\n1,2;3\n', delimiter: ';');
      expect(table.delimiter, ';');
      expect(table.headers, ['a,b', 'c']);
      expect(table.rows.single.values, ['1,2', '3']);
    });

    test('no candidate in the header gives comma', () {
      final table = readCsv('Title\nonly\n');
      expect(table.delimiter, ',');
      expect(table.headers, ['Title']);
    });
  });

  group('quotes and escapes', () {
    test('quoted fields keep delimiters and quotes are unescaped', () {
      final table = readCsv('a,b,c\n"x, y","say ""hi""",z\n');
      expect(table.rows.single.values, ['x, y', 'say "hi"', 'z']);
    });

    test('empty quoted field and quoted empty string', () {
      final table = readCsv('a,b\n"",x\n');
      expect(table.rows.single.values, ['', 'x']);
    });

    test('a quote in the middle of an unquoted field is literal', () {
      final table = readCsv('a,b\nab"c,d\n');
      expect(table.rows.single.values, ['ab"c', 'd']);
    });

    test('text after a closing quote is kept', () {
      final table = readCsv('a,b\n"x"y,z\n');
      expect(table.rows.single.values, ['xy', 'z']);
    });
  });

  group('multi-line fields and row numbers', () {
    test('a multi-line quoted field keeps its line breaks and advances the row numbers', () {
      final table = readCsv('Title,Notes\n"Line1\nLine2",x\nnext,y\n');
      expect(table.rows, hasLength(2));
      expect(table.rows[0].number, 2);
      expect(table.rows[0].values, ['Line1\nLine2', 'x']);
      expect(table.rows[1].number, 4);
      expect(table.rows[1].values, ['next', 'y']);
    });

    test('CRLF inside a quoted field is kept as written', () {
      final table = readCsv('Title,Notes\r\n"a\r\nb",x\r\nc,d\r\n');
      expect(table.rows[0].values[0], 'a\r\nb');
      expect(table.rows[0].number, 2);
      expect(table.rows[1].number, 4);
    });

    test('bom_crlf_multiline_unicode fixture: rows after multi-line fields have the editor line numbers', () {
      final table = readCsv(_fixture('bom_crlf_multiline_unicode.csv'));
      expect(table.headers, ['Title', 'UserName', 'Password', 'URL', 'Notes']);
      // The quoted field spans lines 2 to 4, line 5 is blank and dropped, so the next rows start at 6 and 7.
      expect(table.rows.map((r) => r.number).toList(), [2, 6, 7]);
      final multi = table.rows.first;
      expect(table.text(multi, 'UserName'), isNotNull);
      expect(table.value(multi, 'Notes'), 'Line one\r\nLine two with "quotes"\r\nLine three');
      expect(table.text(table.rows[1], 'Title'), isNotNull);
      expect(table.rows[2].values[4], 'Trailing spaces kept   ');
      expect(table.issues, isEmpty);
    });
  });

  group('line endings and blank lines', () {
    test('LF, CRLF and CR line ends give the same rows', () {
      const rows = 'a,b\n1,2\n3,4';
      final lf = readCsv(rows);
      final crlf = readCsv(rows.replaceAll('\n', '\r\n'));
      final cr = readCsv(rows.replaceAll('\n', '\r'));
      for (final table in [lf, crlf, cr]) {
        expect(table.headers, ['a', 'b']);
        expect(table.rows.map((r) => r.values).toList(), [
          ['1', '2'],
          ['3', '4'],
        ]);
        expect(table.rows.map((r) => r.number).toList(), [2, 3]);
      }
    });

    test('blank lines between rows are dropped and do not count as rows', () {
      final table = readCsv('a,b\n1,2\n\n3,4\r\n\r\n5,6\n\n');
      expect(table.rows.map((r) => r.values).toList(), [
        ['1', '2'],
        ['3', '4'],
        ['5', '6'],
      ]);
      expect(table.rows.map((r) => r.number).toList(), [2, 4, 6]);
      expect(table.issues, isEmpty);
    });

    test('no final line break', () {
      final table = readCsv('a,b\n1,2');
      expect(table.rows.single.values, ['1', '2']);
      expect(table.rows.single.number, 2);
    });

    test('a trailing empty line adds no row', () {
      final table = readCsv('a,b\n1,2\n');
      expect(table.rows, hasLength(1));
    });

    test('a row of separators only is kept as an empty row and reports no issue', () {
      final table = readCsv('a,b,c\n,,\n1,2,3\n');
      expect(table.rows, hasLength(2));
      expect(table.rows[0].isEmpty, isTrue);
      expect(table.rows[0].values, ['', '', '']);
      expect(table.rows[1].isEmpty, isFalse);
      expect(table.issues, isEmpty);
    });

    test('a trailing separator gives an empty last value', () {
      final table = readCsv('a,b\n1,\n');
      expect(table.rows.single.values, ['1', '']);
    });
  });

  group('unterminated quote', () {
    test('names the row where the quoted field started', () {
      expect(
        () => readCsv('Title,Notes\nok,fine\n"never closed,here\nmore\n'),
        throwsA(
          isA<ImportFormatException>()
              .having((e) => e.code, 'code', ImportErrorCodes.unterminatedQuote)
              .having((e) => e.detail, 'detail', '3'),
        ),
      );
    });

    test('a quote opened on the first line', () {
      expect(() => readCsv('"abc'), throwsA(isA<ImportFormatException>().having((e) => e.detail, 'detail', '1')));
    });

    test('an escaped quote at the end does not close the field', () {
      expect(() => readCsv('a,b\n"x""'), throwsA(isA<ImportFormatException>().having((e) => e.detail, 'detail', '2')));
    });
  });

  group('ragged rows', () {
    test('ragged_rows fixture: padded, truncated and reported with row numbers', () {
      final table = readCsv(_fixture('ragged_rows.csv'));
      expect(table.headers, ['Title', 'UserName', 'Password', 'URL', 'Notes']);
      expect(table.rows.map((r) => r.number).toList(), [2, 3, 4]);
      expect(table.rows[0].values, ['Complete row', 'ivan', 'ivan-pw', 'https://ok.example.com/', 'fine']);
      expect(table.rows[1].values, ['Too few fields', 'judy', 'judy-pw', '', '']);
      expect(table.rows[2].values, ['Too many fields', 'ken', 'ken-pw', 'https://extra.example.com/', 'note']);
      expect(table.issues.map((i) => (i.code, i.row)).toList(), [
        (ImportIssueCodes.rowTooShort, 3),
        (ImportIssueCodes.rowTooLong, 4),
      ]);
      for (final row in table.rows) {
        expect(row.values, hasLength(table.headers.length));
      }
    });

    test('extra separators only are a silent empty row', () {
      final table = readCsv('a,b\n,,\n');
      expect(table.rows.single.isEmpty, isTrue);
      expect(table.issues, isEmpty);
    });

    test('an extra non-empty value beyond the headers is truncated and reported', () {
      final table = readCsv('a,b\n1,2,3\n');
      expect(table.rows.single.values, ['1', '2']);
      expect(table.issues.single.code, ImportIssueCodes.rowTooLong);
      expect(table.issues.single.row, 2);
    });

    test('completely empty short rows give no issue', () {
      final table = readCsv('a,b,c\n\n,\n');
      expect(table.rows, hasLength(1));
      expect(table.rows.single.isEmpty, isTrue);
      expect(table.issues, isEmpty);
    });
  });

  group('headers and lookup', () {
    test('header_case_and_spacing fixture: trimmed headers, case-insensitive lookup with aliases', () {
      final table = readCsv(_fixture('header_case_and_spacing.csv'));
      expect(table.headers, ['title', 'USERNAME', 'password', 'url', 'NOTES']);
      final row = table.rows.single;
      expect(table.text(row, 'Title'), 'Mixed Case Site');
      expect(table.text(row, 'UserName'), 'frank');
      expect(table.text(row, 'Password'), 'frank-pw');
      expect(table.text(row, 'URL'), 'https://mixed.example.com/');
      expect(table.hasColumn('notes'), isTrue);
      expect(table.hasColumn('User Name', aliases: ['UserName']), isTrue);
      expect(table.hasColumn('Missing'), isFalse);
    });

    test('custom_columns fixture: alias "User Name" finds the column', () {
      final table = readCsv(_fixture('custom_columns.csv'));
      final row = table.rows.single;
      expect(table.indexOf('UserName', aliases: ['User Name']), 1);
      expect(table.value(row, 'UserName', aliases: ['User Name']), 'erin');
      expect(table.value(row, 'PIN'), '4821');
      expect(table.indexOf('UserName'), isNull);
    });

    test('first match wins between name and aliases', () {
      final table = readCsv('Alias,Name\n1,2\n');
      expect(table.indexOf('Name', aliases: ['Alias']), 1);
      expect(table.indexOf('Other', aliases: ['Alias']), 0);
    });

    test('lookup ignores a leading BOM character in the name', () {
      final table = readCsv('Title,Password\nx,y\n');
      expect(table.indexOf('﻿Title'), 0);
      expect(table.indexOf(' password '), 1);
    });

    test('value is not trimmed, text is trimmed and null for empty', () {
      final table = readCsv('a,b,c\n  x  ,   ,y\n');
      final row = table.rows.single;
      expect(table.value(row, 'a'), '  x  ');
      expect(table.text(row, 'a'), 'x');
      expect(table.text(row, 'b'), isNull);
      expect(table.value(row, 'b'), '   ');
      expect(table.value(row, 'nope'), isNull);
      expect(table.text(row, 'nope'), isNull);
    });

    test('duplicate header names get " (2)", " (3)" and keep their original case', () {
      final table = readCsv('Notes,notes,NOTES,Title\n1,2,3,4\n');
      expect(table.headers, ['Notes', 'notes (2)', 'NOTES (3)', 'Title']);
      final row = table.rows.single;
      expect(table.value(row, 'Notes'), '1');
      expect(table.value(row, 'notes (2)'), '2');
      expect(table.value(row, 'NOTES (3)'), '3');
    });

    test('a duplicate does not collide with an existing suffixed name', () {
      final table = readCsv('A,A (2),A\n1,2,3\n');
      expect(table.headers.toSet(), hasLength(3));
      expect(table.headers.first, 'A');
      expect(table.headers[1], 'A (2)');
    });

    test('a BOM before the header is removed', () {
      final table = readCsv('﻿Title,UserName\nx,y\n');
      expect(table.headers, ['Title', 'UserName']);
      expect(table.text(table.rows.single, 'title'), 'x');
    });

    test('a BOM from the decoded fixture is removed', () {
      final table = readCsv(_fixture('bom_crlf_multiline_unicode.csv'));
      expect(table.headers.first, 'Title');
    });

    test('header only gives no rows', () {
      final table = readCsv(_fixture('header_only.csv'));
      expect(table.headers, hasLength(5));
      expect(table.rows, isEmpty);
      expect(table.issues, isEmpty);
    });
  });

  group('empty input', () {
    test('empty and whitespace-only input give no headers and no rows', () {
      for (final text in ['', '   \n\t\r\n ']) {
        final table = readCsv(text);
        expect(table.headers, isEmpty);
        expect(table.rows, isEmpty);
        expect(table.issues, isEmpty);
      }
    });
  });

  test('a leading BOM is stripped', () {
    final table = readCsv('﻿a;b\n1;2\n');
    expect(table.delimiter, ';');
    expect(table.headers, ['a', 'b']);
  });

  test('a generated 10,000 row file parses quickly', () {
    final buffer = StringBuffer()..write('c0,c1,c2,c3,c4,c5,c6,c7\n');
    for (var r = 0; r < 10000; r++) {
      for (var c = 0; c < 8; c++) {
        if (c > 0) buffer.write(',');
        if (c == 3) {
          buffer.write('"value $r, with ""quotes"" and\nnewline"');
        } else {
          buffer.write('value $r-$c');
        }
      }
      buffer.write('\n');
    }
    final text = buffer.toString();
    final stopwatch = Stopwatch()..start();
    final table = readCsv(text);
    stopwatch.stop();
    expect(table.rows, hasLength(10000));
    expect(table.rows.last.values[0], 'value 9999-0');
    expect(table.issues, isEmpty);
    expect(stopwatch.elapsed, lessThan(const Duration(seconds: 3)));
  });

  test('property: random tables survive writeCsv then readCsv', () {
    const alphabet = ['a', 'Z', ' ', ',', '"', '\n', '\r\n', ';', '\t', 'é', '日', '😀', '\r', "'"];
    final random = Random(20260519);
    String randomField() {
      final length = random.nextInt(6);
      final sb = StringBuffer();
      for (var i = 0; i < length; i++) {
        sb.write(alphabet[random.nextInt(alphabet.length)]);
      }
      return sb.toString();
    }

    for (var t = 0; t < 200; t++) {
      final columns = 1 + random.nextInt(4);
      final headers = List<String>.generate(columns, (i) => 'col$i');
      final rowCount = random.nextInt(6);
      final rows = <List<String>>[headers];
      for (var r = 0; r < rowCount; r++) {
        final values = List<String>.generate(columns, (_) => randomField());
        // A row with every field empty is a blank line and is dropped by design, so keep one value non-empty.
        if (values.every((v) => v.isEmpty)) {
          values[random.nextInt(columns)] = 'x';
        }
        rows.add(values);
      }
      final text = writeCsv(rows);
      final table = readCsv(text, delimiter: ',');
      expect(table.headers, headers, reason: 'table $t');
      expect(table.rows.map((row) => row.values).toList(), rows.sublist(1), reason: 'table $t');
      expect(table.issues, isEmpty, reason: 'table $t');
    }
  });
}
