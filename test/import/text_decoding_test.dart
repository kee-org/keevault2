import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/import/input/text_decoding.dart';
import 'package:keevault/import/mapping/text_clean.dart';

Uint8List _bytes(List<int> b) => Uint8List.fromList(b);

/// Swaps each byte pair, turning UTF-16LE bytes into UTF-16BE.
Uint8List _swapPairs(Uint8List le) {
  final out = Uint8List.fromList(le);
  for (var i = 0; i + 1 < out.length; i += 2) {
    final a = out[i];
    out[i] = out[i + 1];
    out[i + 1] = a;
  }
  return out;
}

void main() {
  group('decodeImportText', () {
    test('UTF-8 without BOM decodes strictly', () {
      final result = decodeImportText(_bytes(utf8.encode('Title,Café 日本 😀')));
      expect(result.text, 'Title,Café 日本 😀');
      expect(result.lossy, isFalse);
      expect(result.encoding, 'utf-8');
    });

    test('UTF-8 with BOM strips the BOM', () {
      final result = decodeImportText(_bytes([0xEF, 0xBB, 0xBF, ...utf8.encode('Title,Notes')]));
      expect(result.text, 'Title,Notes');
      expect(result.lossy, isFalse);
      expect(result.encoding, 'utf-8');
    });

    test('UTF-8 fixture with BOM, CRLF and multi-line notes', () {
      final bytes = File('test/fixtures/import/generic_csv/bom_crlf_multiline_unicode.csv').readAsBytesSync();
      final result = decodeImportText(bytes);
      expect(result.text.startsWith('\uFEFF'), isFalse);
      expect(result.text.startsWith('Title,'), isTrue);
      expect(result.lossy, isFalse);
    });

    test('UTF-16LE with BOM decodes tab separated text', () {
      final bytes = File('test/fixtures/import/generic_csv/utf16le_tab_separated.txt').readAsBytesSync();
      expect(bytes[0], 0xFF);
      expect(bytes[1], 0xFE);
      final result = decodeImportText(bytes);
      expect(result.encoding, 'utf-16le');
      expect(result.lossy, isFalse);
      expect(result.text.startsWith('\uFEFF'), isFalse);
      final firstLine = result.text.split(RegExp(r'\r?\n')).first;
      expect(firstLine, 'Title\tUserName\tPassword\tURL\tNotes');
    });

    test('UTF-16BE with BOM decodes the same text as LE', () {
      final le = File('test/fixtures/import/generic_csv/utf16le_tab_separated.txt').readAsBytesSync();
      final leText = decodeImportText(le).text;
      final be = Uint8List.fromList([0xFE, 0xFF, ..._swapPairs(Uint8List.sublistView(le, 2))]);
      final result = decodeImportText(be);
      expect(result.encoding, 'utf-16be');
      expect(result.lossy, isFalse);
      expect(result.text, leText);
    });

    test('UTF-16 with an odd trailing byte ignores that byte', () {
      final result = decodeImportText(_bytes([0xFF, 0xFE, 0x41, 0x00, 0x42]));
      expect(result.text, 'A');
    });

    test('invalid UTF-8 falls back to Windows-1252 and is lossy', () {
      final bytes = File('test/fixtures/import/generic_csv/windows1252_encoded.csv').readAsBytesSync();
      final result = decodeImportText(bytes);
      expect(result.lossy, isTrue);
      expect(result.encoding, 'windows-1252');
      expect(result.text, contains('Café'));
      expect(result.text, contains('naïve'));
      expect(result.text, contains('pa££word'));
      expect(result.text.split('\n').first, 'Title,UserName,Password,URL,Notes\r');
    });

    test('Windows-1252 maps 0x80-0x9F to the typographic characters', () {
      final result = decodeImportText(_bytes([0x80, 0x93, 0x94, 0x96, 0x99, 0x9F]));
      expect(result.lossy, isTrue);
      expect(result.text, '€“”–™Ÿ');
    });

    test('undefined Windows-1252 bytes map to U+FFFD', () {
      final result = decodeImportText(_bytes([0x41, 0x81, 0x8D, 0x8F, 0x90, 0x9D, 0x42]));
      expect(result.lossy, isTrue);
      expect(result.text, 'A\uFFFD\uFFFD\uFFFD\uFFFD\uFFFDB');
    });

    test('empty input is empty UTF-8', () {
      final result = decodeImportText(Uint8List(0));
      expect(result.text, '');
      expect(result.lossy, isFalse);
    });
  });

  group('stripForbiddenXmlChars', () {
    test('removes control characters but keeps tab, LF and CR', () {
      expect(stripForbiddenXmlChars('a\u0000b\u0001c\u0008d\te\nf\rg\u001Fh'), 'abcd\te\nf\rgh');
    });

    test('removes U+FFFE and U+FFFF', () {
      expect(stripForbiddenXmlChars('a\uFFFEb\uFFFFc'), 'abc');
    });

    test('keeps emoji and other supplementary characters', () {
      expect(stripForbiddenXmlChars('pass 😀 word'), 'pass 😀 word');
    });

    test('removes lone surrogates', () {
      expect(stripForbiddenXmlChars('a\uD800b'), 'ab');
      expect(stripForbiddenXmlChars('a\uDC00b'), 'ab');
      expect(stripForbiddenXmlChars('\uDBFF'), '');
    });

    test('keeps valid surrogate pairs next to removed characters', () {
      expect(stripForbiddenXmlChars('\u0007😀\uD800😀\u0000'), '😀😀');
    });

    test('returns the same string when nothing is forbidden', () {
      const s = 'Plain text, CJK 日本語, accents é';
      expect(identical(stripForbiddenXmlChars(s), s), isTrue);
    });
  });

  group('normaliseLineEndings', () {
    test('turns CRLF and lone CR into LF', () {
      expect(normaliseLineEndings('a\r\nb\rc\nd'), 'a\nb\nc\nd');
    });
  });
}
