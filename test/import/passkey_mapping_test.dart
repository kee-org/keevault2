import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/import/mapping/passkeys.dart';

void main() {
  group('credentialIdToBase64Url', () {
    test('a UUID is decoded from hex and encoded as unpadded base64url', () {
      expect(credentialIdToBase64Url('b0d4e1f1-2c3a-4d5e-8f60-718293a4b5c6'), 'sNTh8Sw6TV6PYHGCk6S1xg');
    });

    test('a 32-digit hex string without dashes is decoded the same way', () {
      expect(credentialIdToBase64Url('b0d4e1f12c3a4d5e8f60718293a4b5c6'), 'sNTh8Sw6TV6PYHGCk6S1xg');
    });

    test('surrounding whitespace is ignored for the hex check', () {
      expect(credentialIdToBase64Url('  b0d4e1f1-2c3a-4d5e-8f60-718293a4b5c6 '), 'sNTh8Sw6TV6PYHGCk6S1xg');
    });

    test('other values are assumed to be base64url already and returned unchanged', () {
      expect(credentialIdToBase64Url('Y3JlZA'), 'Y3JlZA');
      expect(credentialIdToBase64Url('sNTh8Sw6TV6PYHGCk6S1xg'), 'sNTh8Sw6TV6PYHGCk6S1xg');
    });

    test('padding is removed from base64url input', () {
      expect(credentialIdToBase64Url('Y3JlZA=='), 'Y3JlZA');
    });

    test('a hex-looking value that is not 32 digits is not decoded', () {
      expect(credentialIdToBase64Url('abcd-ef01'), 'abcd-ef01');
    });

    test('a value with base64url characters is not treated as hex', () {
      expect(credentialIdToBase64Url('b0d4e1f1_2c3a4d5e8f60718293a4b5c6'), 'b0d4e1f1_2c3a4d5e8f60718293a4b5c6');
    });
  });

  group('pkcs8PemFromBase64', () {
    test('null and empty give null', () {
      expect(pkcs8PemFromBase64(null), isNull);
      expect(pkcs8PemFromBase64(''), isNull);
      expect(pkcs8PemFromBase64('   '), isNull);
    });

    test('PEM text is returned trimmed', () {
      const pem = '-----BEGIN PRIVATE KEY-----\ncHJpdktleQ==\n-----END PRIVATE KEY-----';
      expect(pkcs8PemFromBase64('  $pem\n'), pem);
    });

    test('base64 is re-padded and wrapped as PEM', () {
      expect(pkcs8PemFromBase64('cHJpdktleQ'), '-----BEGIN PRIVATE KEY-----\ncHJpdktleQ==\n-----END PRIVATE KEY-----');
    });

    test('base64url with - and _ is converted to standard base64', () {
      // 0xfb 0xff 0xbf encodes to "+/+/" in base64 and "-_-_" in base64url.
      expect(pkcs8PemFromBase64('-_-_'), '-----BEGIN PRIVATE KEY-----\n+/+/\n-----END PRIVATE KEY-----');
    });

    test('a long key is wrapped at 64 characters per line', () {
      final base64 = 'A' * 130;
      final pem = pkcs8PemFromBase64(base64)!;
      final lines = pem.split('\n');
      expect(lines.first, '-----BEGIN PRIVATE KEY-----');
      expect(lines.last, '-----END PRIVATE KEY-----');
      final body = lines.sublist(1, lines.length - 1);
      expect(body.map((l) => l.length).toList(), [64, 64, 4], reason: 'the last line includes the padding');
      expect(body.join(), '${'A' * 130}==');
    });

    test('input that is only padding gives null', () {
      expect(pkcs8PemFromBase64('='), isNull);
    });
  });
}
