import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/mapping/otp.dart';
import 'package:keevault/otpauth.dart';
import 'package:otp/otp.dart';
import 'package:base32/base32.dart';

void main() {
  group('normaliseOtp', () {
    test('empty or whitespace gives nothing', () {
      for (final raw in ['', '   ', '\t\n']) {
        final m = normaliseOtp(raw, issuer: 'Bank');
        expect(m.uri, isNull);
        expect(m.unrecognised, isNull);
        expect(m.issueCode, isNull);
      }
    });

    test('raw base32 with spaces and lower case becomes an otpauth URI with issuer and account', () {
      final m = normaliseOtp('jbsw y3dp ehpk 3pxp', issuer: 'Example Bank', account: 'alice@example.com');

      expect(m.issueCode, isNull);
      expect(m.unrecognised, isNull);
      final uri = Uri.parse(m.uri!);
      expect(uri.scheme, 'otpauth');
      expect(uri.host, 'totp');
      expect(uri.pathSegments.single, 'Example Bank:alice@example.com');
      expect(uri.queryParameters['issuer'], 'Example Bank');

      final parsed = OtpAuth.fromUri(uri);
      expect(parsed.secret, base32.decode('JBSWY3DPEHPK3PXP'));
      expect(parsed.label, 'Example Bank:alice@example.com');
    });

    test('hyphens and trailing padding are removed from a raw secret', () {
      final hyphenated = normaliseOtp('JBSW-Y3DP-EHPK-3PXP');
      final padded = normaliseOtp('JBSWY3DPEHPK3PXP====');
      expect(OtpAuth.fromUri(Uri.parse(hyphenated.uri!)).secret, base32.decode('JBSWY3DPEHPK3PXP'));
      expect(OtpAuth.fromUri(Uri.parse(padded.uri!)).secret, base32.decode('JBSWY3DPEHPK3PXP'));
    });

    test('fallback host is the issuer when the issuer is missing', () {
      final m = normaliseOtp('JBSWY3DPEHPK3PXP', account: 'alice', fallbackHost: 'bank.example.com');
      final uri = Uri.parse(m.uri!);
      expect(uri.pathSegments.single, 'bank.example.com:alice');
      expect(uri.queryParameters['issuer'], 'bank.example.com');
    });

    test('an explicit issuer wins over the fallback host', () {
      final m = normaliseOtp('JBSWY3DPEHPK3PXP', issuer: 'Bank', fallbackHost: 'bank.example.com');
      expect(Uri.parse(m.uri!).queryParameters['issuer'], 'Bank');
    });

    test('account only gives a label without an issuer parameter', () {
      final m = normaliseOtp('JBSWY3DPEHPK3PXP', account: 'alice');
      final uri = Uri.parse(m.uri!);
      expect(uri.pathSegments.single, 'alice');
      expect(uri.queryParameters.containsKey('issuer'), isFalse);
    });

    test('no label at all uses Imported', () {
      final m = normaliseOtp('JBSWY3DPEHPK3PXP');
      expect(m.uri, 'otpauth://totp/Imported?secret=JBSWY3DPEHPK3PXP');
    });

    test('an existing URI is kept trimmed, with SHA256, 8 digits and a 60 second period', () {
      const original = 'otpauth://totp/Test:alice?secret=JBSWY3DPEHPK3PXP&algorithm=SHA256&digits=8&period=60';
      final m = normaliseOtp('  $original \n', issuer: 'ignored', account: 'ignored');

      expect(m.uri, original);
      expect(m.issueCode, isNull);
      final parsed = OtpAuth.fromUri(Uri.parse(m.uri!));
      expect(parsed.algorithm, Algorithm.SHA256);
      expect(parsed.digits, 8);
      expect(parsed.period, 60);
    });

    test('the otpauth scheme is recognised case-insensitively', () {
      final m = normaliseOtp('OTPAUTH://totp/Test?secret=JBSWY3DPEHPK3PXP');
      expect(m.uri, 'OTPAUTH://totp/Test?secret=JBSWY3DPEHPK3PXP');
    });

    test('an otpauth URI without a secret is unrecognised and kept', () {
      final m = normaliseOtp('otpauth://totp/Test?issuer=Bank');
      expect(m.uri, isNull);
      expect(m.unrecognised, 'otpauth://totp/Test?issuer=Bank');
      expect(m.issueCode, ImportIssueCodes.otpNotRecognised);
    });

    test('an otpauth URI with a secret that is not base32 is unrecognised', () {
      final m = normaliseOtp('otpauth://totp/Test?secret=1801');
      expect(m.uri, isNull);
      expect(m.unrecognised, 'otpauth://totp/Test?secret=1801');
      expect(m.issueCode, ImportIssueCodes.otpNotRecognised);
    });

    test('a raw value that is too short is unrecognised', () {
      final m = normaliseOtp('ABCDE');
      expect(m.uri, isNull);
      expect(m.unrecognised, 'ABCDE');
      expect(m.issueCode, ImportIssueCodes.otpNotRecognised);
    });

    test('a raw value with characters outside base32 is unrecognised', () {
      final m = normaliseOtp('1890189018901890');
      expect(m.uri, isNull);
      expect(m.unrecognised, '1890189018901890');
      expect(m.issueCode, ImportIssueCodes.otpNotRecognised);
    });

    test('steam:// codes are kept unrecognised with the steam issue', () {
      final m = normaliseOtp('steam://JBSWY3DPEHPK3PXP', issuer: 'Game');
      expect(m.uri, isNull);
      expect(m.unrecognised, 'steam://JBSWY3DPEHPK3PXP');
      expect(m.issueCode, ImportIssueCodes.steamOtp);
    });
  });
}
