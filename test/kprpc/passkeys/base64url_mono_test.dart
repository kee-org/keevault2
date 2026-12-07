import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kprpc/passkeys/base64url.dart';

import 'base64url_mono_table.dart';
import 'passkey_test_support.dart';

// The Dart decoders must give the same result as KeePassRPC's Base64Url.cs for every row of the Mono table, including
// the lenient decoder's padding quirk with whitespace. See base64url_mono_table.dart for how the rows were made.
void main() {
  group('Base64Url against KeePassRPC Base64Url.cs under Mono', () {
    for (final (encodedInput, strict, lenient) in kBase64UrlMonoRows) {
      final input = utf8.decode(base64.decode(encodedInput));
      final shown = jsonEncode(input);

      test('DecodeStrict($shown) matches Mono', () {
        final decoded = Base64Url.decodeStrict(input);
        expect(decoded == null ? null : toHex(decoded), strict);
      });

      test('DecodeLenient($shown) matches Mono', () {
        final decoded = Base64Url.decodeLenient(input);
        expect(decoded == null ? null : toHex(decoded), lenient);
      });
    }

    test('the table has the expected number of rows', () {
      expect(kBase64UrlMonoRows, hasLength(110));
    });

    test('toHex of an empty decode is the empty string, as in the table', () {
      expect(toHex(Uint8List(0)), '');
    });
  });
}
