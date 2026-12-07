import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kprpc/passkeys/cbor_writer.dart';

import 'cbor_test_reader.dart';
import 'passkey_test_support.dart';

// Port of KeePassRPCTest/CborTests.cs. Test names match the C# names.
//
// Not ported: the RFC 8949 cases at 2^64 - 1 (`1bffffffffffffffff`) and at -2^63 (`3b8000000000000000`), and their
// C# counterparts `UnsignedMatchesRfcVectors` and `NegativeHandlesLongMinValue`, since a Dart `int` cannot hold them on
// the VM or exactly on the web. The 2^63 - 1 boundary is tested instead, where the web build can run it.
// The writer is only used for lengths and small integers, so nothing in the product needs those values.
void main() {
  // The web compiles integers to JavaScript numbers, which are exact only up to 2^53.
  const bigIntSkip = kIsWeb ? 'int64 values are not exact in JavaScript numbers' : false;

  String written(void Function(CborWriter) write) {
    final writer = CborWriter();
    write(writer);
    return toHex(writer.toBytes());
  }

  group('CborTests', () {
    const unsignedVectors = <(int, String)>[
      (0, '00'),
      (1, '01'),
      (10, '0a'),
      (23, '17'),
      (24, '1818'),
      (25, '1819'),
      (100, '1864'),
      (1000, '1903e8'),
      (1000000, '1a000f4240'),
      (1000000000000, '1b000000e8d4a51000'),
    ];
    for (final (value, expected) in unsignedVectors) {
      test('UnsignedMatchesRfcVectors: $value -> $expected', () {
        expect(written((w) => w.writeUnsigned(value)), expected);
      });
    }

    test('UnsignedMatchesRfcVectors: 2^63 - 1 -> 1b7fffffffffffffff', skip: bigIntSkip, () {
      // Built at run time: a literal this size does not compile for JavaScript, and this test is skipped there.
      expect(written((w) => w.writeUnsigned(int.parse('7fffffffffffffff', radix: 16))), '1b7fffffffffffffff');
    });

    const negativeVectors = <(int, String)>[(-1, '20'), (-10, '29'), (-100, '3863'), (-1000, '3903e7'), (-7, '26')];
    for (final (value, expected) in negativeVectors) {
      test('NegativeMatchesRfcVectors: $value -> $expected', () {
        expect(written((w) => w.writeNegative(value)), expected);
      });
    }

    test('WriteNegativeRejectsNonNegativeEncodingInput', () {
      expect(() => written((w) => w.writeNegative(0)), throwsArgumentError);
    });

    test('NegativeHandlesLargestNegativeHead: -2^63 + 1 -> 3b7ffffffffffffffe (VM only)', skip: bigIntSkip, () {
      expect(written((w) => w.writeNegative(-int.parse('7fffffffffffffff', radix: 16))), '3b7ffffffffffffffe');
    });

    const textVectors = <(String, String)>[('', '60'), ('a', '6161'), ('IETF', '6449455446')];
    for (final (value, expected) in textVectors) {
      test('TextStringsMatchRfcVectors: "$value" -> $expected', () {
        expect(written((w) => w.writeText(value)), expected);
      });
    }

    const byteVectors = <(String, String)>[('', '40'), ('01020304', '4401020304')];
    for (final (hex, expected) in byteVectors) {
      test('ByteStringsMatchRfcVectors: "$hex" -> $expected', () {
        expect(written((w) => w.writeBytes(hexBytes(hex))), expected);
      });
    }

    test('ByteStringLengthPrefixGrowsAtBoundaries', () {
      // 24 bytes needs a one-byte length, 256 bytes a two-byte length.
      expect(written((w) => w.writeBytes(Uint8List(24))).substring(0, 4), '5818');
      expect(written((w) => w.writeBytes(Uint8List(256))).substring(0, 6), '590100');
    });

    test('ArraysMatchRfcVectors', () {
      expect(written((w) => w.writeArrayHeader(0)), '80');
      expect(
        written((w) {
          w
            ..writeArrayHeader(3)
            ..writeUnsigned(1)
            ..writeUnsigned(2)
            ..writeUnsigned(3);
        }),
        '83010203',
      );
    });

    test('MapsMatchRfcVectors', () {
      expect(written((w) => w.writeMapHeader(0)), 'a0');
      expect(
        written((w) {
          w
            ..writeMapHeader(2)
            ..writeUnsigned(1)
            ..writeUnsigned(2)
            ..writeUnsigned(3)
            ..writeUnsigned(4);
        }),
        'a201020304',
      );
    });

    test('MapWithTextKeysMatchesRfcVector', () {
      // {"a": 1, "b": [2, 3]}
      final hex = written((w) {
        w
          ..writeMapHeader(2)
          ..writeText('a')
          ..writeUnsigned(1)
          ..writeText('b')
          ..writeArrayHeader(2)
          ..writeUnsigned(2)
          ..writeUnsigned(3);
      });
      expect(hex, 'a26161016162820203');
    });

    test('ReaderRoundTripsWriterOutput', () {
      final writer = CborWriter()
        ..writeMapHeader(3)
        ..writeText('fmt')
        ..writeText('none')
        ..writeText('attStmt')
        ..writeMapHeader(0)
        ..writeText('authData')
        ..writeBytes(Uint8List.fromList([1, 2, 3]));

      final item = CborTestReader.read(writer.toBytes()) as List<MapEntry<Object?, Object?>>;

      expect(item, hasLength(3));
      expect(item[0].value, 'none');
      expect((item[1].value as List<Object?>), isEmpty);
      expect(item[2].value, equals(Uint8List.fromList([1, 2, 3])));
    });

    test('ReaderRejectsIndefiniteLength', () {
      // 0x5f starts an indefinite-length byte string.
      expect(() => CborTestReader.read(hexBytes('5f4101ff')), throwsA(isA<CborTestException>()));
    });

    test('ReaderRejectsTrailingBytes', () {
      expect(() => CborTestReader.read(hexBytes('0102')), throwsA(isA<CborTestException>()));
    });

    test('ReaderRejectsDuplicateMapKeys', () {
      // {1: 2, 1: 3}
      expect(() => CborTestReader.read(hexBytes('a201020103')), throwsA(isA<CborTestException>()));
    });

    test('ReaderAllowsFourNestedArraysButNotFive', () {
      // Four arrays nested, each holding one element.
      expect(
        CborTestReader.read(
          hexBytes(
            '81818181'
            '00',
          ),
        ),
        isNotNull,
      );
      // Five arrays nested.
      expect(
        () => CborTestReader.read(
          hexBytes(
            '8181818181'
            '00',
          ),
        ),
        throwsA(isA<CborTestException>()),
      );
    });

    test('ReaderRejectsTruncatedInput', () {
      expect(() => CborTestReader.read(hexBytes('4401')), throwsA(isA<CborTestException>()));
    });

    test('ReaderRejectsNonShortestHead', () {
      // 1 written with a one-byte argument instead of the immediate form.
      expect(() => CborTestReader.read(hexBytes('1801')), throwsA(isA<CborTestException>()));
    });

    test('ReaderRejectsTagsAndFloats', () {
      expect(() => CborTestReader.read(hexBytes('c001')), throwsA(isA<CborTestException>()));
      expect(() => CborTestReader.read(hexBytes('f94000')), throwsA(isA<CborTestException>()));
    });

    test('ReaderRejectsIntegersAboveTheReaderRange', () {
      // A negative head with an argument of 2^63 or more.
      expect(() => CborTestReader.read(hexBytes('3b8000000000000000')), throwsA(isA<CborTestException>()));
    });

    test('ReaderRejectsInvalidUtf8', () {
      expect(() => CborTestReader.read(hexBytes('62c328')), throwsA(isA<CborTestException>()));
    });

    test('ReaderRejectsBytesWhoseCountExceedsTheInput', () {
      expect(() => CborTestReader.read(hexBytes('5affffffff')), throwsA(isA<CborTestException>()));
    });

    test('ReaderDecodesTheRfcMapWithTextKeys', () {
      final item = CborTestReader.read(hexBytes('a26161016162820203')) as List<MapEntry<Object?, Object?>>;
      expect(item[0].key, 'a');
      expect(item[0].value, 1);
      expect(item[1].key, 'b');
      expect(item[1].value, [2, 3]);
    });

    test('ReaderDecodesUtf8TextAsUtf8', () {
      expect(CborTestReader.read(Uint8List.fromList([0x64, ...utf8.encode('IETF')])), 'IETF');
    });
  });
}
