import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/import/mapping/passkeys.dart';
import 'package:keevault/kprpc/passkeys/base64url.dart';

import 'passkey_test_support.dart';

// Port of KeePassRPCTest/Base64UrlTests.cs. Test names match the C# names. The extra cases at the end cover behaviour
// that only the Dart port needs to pin (the whitespace rule of the lenient decoder and the importer's shared helper).
void main() {
  group('Base64UrlTests', () {
    test('EncodeOmitsPaddingAndUsesUrlAlphabet', () {
      // Standard base64 of FB FF is "+/8=", the URL form without padding is "-_8".
      expect(Base64Url.encode(Uint8List.fromList([0xfb, 0xff])), '-_8');
    });

    test('EncodeMatchesKnownVector', () {
      // "foob" is "Zm9vYg==" in standard base64.
      expect(Base64Url.encode(Uint8List.fromList(utf8.encode('foob'))), 'Zm9vYg');
    });

    test('RoundTripsEveryLengthUpToForty', () {
      for (var length = 0; length <= 40; length++) {
        final original = Uint8List.fromList([for (var i = 0; i < length; i++) (i * 37 + 251) & 0xff]);

        final encoded = Base64Url.encode(original);
        final decoded = Base64Url.decodeStrict(encoded);

        expect(decoded, isNotNull, reason: 'length $length');
        expect(Base64Url.bytesEqual(original, decoded), isTrue, reason: 'length $length');
      }
    });

    test('StrictDecodeOfEmptyStringIsEmptyArray', () {
      expect(Base64Url.decodeStrict(''), isEmpty);
    });

    test('StrictDecodeRejectsPadding', () {
      expect(Base64Url.decodeStrict('Zm9vYg=='), isNull);
      expect(Base64Url.decodeStrict('Zm9vYg='), isNull);
    });

    test('StrictDecodeRejectsStandardAlphabetCharacters', () {
      expect(Base64Url.decodeStrict('+/8'), isNull);
      expect(Base64Url.decodeStrict('Zm+v'), isNull);
      expect(Base64Url.decodeStrict('Zm/v'), isNull);
    });

    test('StrictDecodeRejectsWhitespace', () {
      expect(Base64Url.decodeStrict(' Zm9vYg'), isNull);
      expect(Base64Url.decodeStrict('Zm9vYg\n'), isNull);
      expect(Base64Url.decodeStrict('Zm9v Yg'), isNull);
    });

    test('StrictDecodeRejectsImpossibleLength', () {
      expect(Base64Url.decodeStrict('Zm9vY'), isNull);
    });

    test('StrictDecodeRejectsNonCanonicalTrailingBits', () {
      // "Zm9vYg" decodes to "foob"; "Zm9vYh" sets bits that a canonical encoder never produces.
      expect(Base64Url.decodeStrict('Zm9vYg'), isNotNull);
      expect(Base64Url.decodeStrict('Zm9vYh'), isNull);
    });

    test('LenientDecodeAcceptsPaddedAndUnpaddedForms', () {
      expect(utf8.decode(Base64Url.decodeLenient('Zm9vYg==')!), 'foob');
      expect(utf8.decode(Base64Url.decodeLenient('Zm9vYg')!), 'foob');
    });

    test('LenientDecodeAcceptsStandardAlphabet', () {
      // "+/8=" (standard) and "-_8" (URL) are the same bytes FB FF.
      expect(Base64Url.bytesEqual(Uint8List.fromList([0xfb, 0xff]), Base64Url.decodeLenient('+/8=')), isTrue);
      expect(Base64Url.bytesEqual(Uint8List.fromList([0xfb, 0xff]), Base64Url.decodeLenient('-_8')), isTrue);
    });

    test('LenientDecodeRejectsGarbageAndImpossibleLength', () {
      expect(Base64Url.decodeLenient('%%%%'), isNull);
      expect(Base64Url.decodeLenient('Zm9vY'), isNull);
      expect(Base64Url.decodeLenient(null), isNull);
    });

    test('BytesEqualComparesContentAndLength', () {
      expect(Base64Url.bytesEqual(Uint8List.fromList([1, 2, 3]), Uint8List.fromList([1, 2, 3])), isTrue);
      expect(Base64Url.bytesEqual(Uint8List.fromList([1, 2, 3]), Uint8List.fromList([1, 2, 4])), isFalse);
      expect(Base64Url.bytesEqual(Uint8List.fromList([1, 2]), Uint8List.fromList([1, 2, 3])), isFalse);
      expect(Base64Url.bytesEqual(null, Uint8List.fromList([1])), isFalse);
      expect(Base64Url.bytesEqual(Uint8List(0), Uint8List(0)), isTrue);
    });

    test('F14_CredentialIdsCompareAsBytesNotStrings', () {
      // The same 32 bytes written unpadded with URL alphabet and written with padding and the standard alphabet are
      // equal once decoded (SI-19b, review F-14).
      final raw = Uint8List.fromList(List.generate(32, (i) => (0xf8 + i) & 0xff));

      final canonical = Base64Url.encode(raw);
      final standardPadded = base64.encode(raw);

      expect(canonical, isNot(standardPadded));
      expect(Base64Url.bytesEqual(Base64Url.decodeLenient(canonical), Base64Url.decodeLenient(standardPadded)), isTrue);
    });
  });

  group('Base64Url additions for the Dart port', () {
    test('LenientDecodeSkipsSpaceTabLfAndCrOnlyWhenThePaddingLinesUp', () {
      // Mono (C#) computes the padding from the length including whitespace, so whitespace helps only when its count is
      // a multiple of four. These match the Mono run in base64url_mono_table.dart.
      expect(utf8.decode(Base64Url.decodeLenient('Zm9vYg    ')!), 'foob');
      expect(utf8.decode(Base64Url.decodeLenient('Zm9v    Yg')!), 'foob');
      expect(utf8.decode(Base64Url.decodeLenient('Zm9vYg\t\t\t\t')!), 'foob');
      expect(utf8.decode(Base64Url.decodeLenient('Zm9v \t\r\nYg')!), 'foob');
      expect(utf8.decode(Base64Url.decodeLenient('Zm9vYg\n\n\n\n')!), 'foob');
    });

    test('LenientDecodeRejectsWhitespaceThatBreaksThePaddingAsDotNetDoes', () {
      expect(Base64Url.decodeLenient('Zm9v Yg=='), isNull);
      expect(Base64Url.decodeLenient('Zm9vYg  =='), isNull);
    });

    test('LenientDecodeRejectsFormFeedAndVerticalTabAsDotNetDoes', () {
      // Neither is skipped by .NET or Mono, even when the count is a multiple of four.
      expect(Base64Url.decodeLenient('Zm9vYg\f\f\f\f'), isNull);
      expect(Base64Url.decodeLenient('Zm9vYg\v\v\v\v'), isNull);
      expect(Base64Url.decodeLenient('Zm9v\fYg=='), isNull);
    });

    test('LenientDecodeRejectsMisplacedPaddingAsDotNetDoes', () {
      expect(Base64Url.decodeLenient('Zm9vY==='), isNull);
      expect(Base64Url.decodeLenient('Zm==9v'), isNull);
      expect(Base64Url.decodeLenient('Zm9vYg=\n'), isNull);
    });

    test('LenientDecodeOfEmptyStringIsEmptyArray', () {
      expect(Base64Url.decodeLenient(''), isEmpty);
    });

    test('ToStandardBase64SwapsAlphabetRemovesPaddingAndRepads', () {
      expect(Base64Url.toStandardBase64('-_8'), '+/8=');
      expect(Base64Url.toStandardBase64('Zm9vYg=='), 'Zm9vYg==');
      expect(Base64Url.toStandardBase64('='), '');
      expect(Base64Url.toStandardBase64(''), '');
    });

    test('ImporterCredentialIdUsesTheSharedEncoder', () {
      // The importer's hex branch is Base64Url.encode of the 16 decoded bytes.
      const uuid = 'b0d4e1f1-2c3a-4d5e-8f60-718293a4b5c6';
      expect(credentialIdToBase64Url(uuid), Base64Url.encode(hexBytes('b0d4e1f12c3a4d5e8f60718293a4b5c6')));
    });
  });
}
