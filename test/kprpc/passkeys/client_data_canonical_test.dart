import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kprpc/passkeys/client_data_canonical.dart';

// Port of KeePassRPCTest/ClientDataCanonicalTests.cs. Test names match the C# names.
//
// Not ported: the `null` rows of ChallengeMustBeStrictBase64Url and OriginMustBePlainAscii. The Dart parameters are
// non-nullable, so the compiler rules null out. The null received string is still tested (Matches takes a String?).
void main() {
  // base64url of bytes 00 01 02 03
  const challenge = 'AAECAw';

  group('ClientDataCanonicalTests', () {
    test('CreateBytesArePinned', () {
      expect(
        ClientDataCanonical.build(ClientDataCanonical.typeCreate, challenge, 'https://example.com'),
        '{"type":"webauthn.create","challenge":"AAECAw","origin":"https://example.com","crossOrigin":false}',
      );
    });

    test('GetBytesArePinned', () {
      expect(
        ClientDataCanonical.build(ClientDataCanonical.typeGet, challenge, 'https://example.com'),
        '{"type":"webauthn.get","challenge":"AAECAw","origin":"https://example.com","crossOrigin":false}',
      );
    });

    test('PortOriginIsPinned', () {
      expect(
        ClientDataCanonical.build(ClientDataCanonical.typeGet, challenge, 'https://example.com:8443'),
        '{"type":"webauthn.get","challenge":"AAECAw","origin":"https://example.com:8443","crossOrigin":false}',
      );
    });

    test('IPv6LocalhostOriginIsPinned', () {
      expect(
        ClientDataCanonical.build(ClientDataCanonical.typeCreate, challenge, 'http://[::1]:3000'),
        '{"type":"webauthn.create","challenge":"AAECAw","origin":"http://[::1]:3000","crossOrigin":false}',
      );
    });

    test('ExactStringIsAccepted', () {
      final expected = ClientDataCanonical.build(ClientDataCanonical.typeCreate, challenge, 'https://example.com');

      expect(
        ClientDataCanonical.matches(expected, ClientDataCanonical.typeCreate, challenge, 'https://example.com'),
        isTrue,
      );
    });

    test('F_SI4_ReorderedKeysAreRejected', () {
      const reordered =
          '{"challenge":"AAECAw","type":"webauthn.create","origin":"https://example.com","crossOrigin":false}';

      expect(
        ClientDataCanonical.matches(reordered, ClientDataCanonical.typeCreate, challenge, 'https://example.com'),
        isFalse,
      );
    });

    test('F_SI4_WhitespaceIsRejected', () {
      const spaced =
          '{ "type":"webauthn.create","challenge":"AAECAw","origin":"https://example.com","crossOrigin":false}';

      expect(
        ClientDataCanonical.matches(spaced, ClientDataCanonical.typeCreate, challenge, 'https://example.com'),
        isFalse,
      );
    });

    test('F_SI4_ExtraMembersAreRejected', () {
      const extra =
          '{"type":"webauthn.create","challenge":"AAECAw","origin":"https://example.com","crossOrigin":false,"topOrigin":"https://a.example"}';

      expect(
        ClientDataCanonical.matches(extra, ClientDataCanonical.typeCreate, challenge, 'https://example.com'),
        isFalse,
      );
    });

    test('F_SI4_CrossOriginTrueIsRejected', () {
      const crossOrigin =
          '{"type":"webauthn.create","challenge":"AAECAw","origin":"https://example.com","crossOrigin":true}';

      expect(
        ClientDataCanonical.matches(crossOrigin, ClientDataCanonical.typeCreate, challenge, 'https://example.com'),
        isFalse,
      );
    });

    test('F_SI4_DifferentOriginChallengeOrTypeAreRejected', () {
      final received = ClientDataCanonical.build(ClientDataCanonical.typeCreate, challenge, 'https://example.com');

      expect(
        ClientDataCanonical.matches(received, ClientDataCanonical.typeCreate, challenge, 'https://example.org'),
        isFalse,
      );
      expect(
        ClientDataCanonical.matches(received, ClientDataCanonical.typeCreate, 'AAECBA', 'https://example.com'),
        isFalse,
      );
      expect(
        ClientDataCanonical.matches(received, ClientDataCanonical.typeGet, challenge, 'https://example.com'),
        isFalse,
      );
    });

    test('NullReceivedStringIsRejected', () {
      expect(
        ClientDataCanonical.matches(null, ClientDataCanonical.typeCreate, challenge, 'https://example.com'),
        isFalse,
      );
    });

    test('UnknownTypeIsRejected', () {
      expect(() => ClientDataCanonical.build('webauthn.foo', challenge, 'https://example.com'), throwsArgumentError);
    });

    for (final (value, why) in const <(String, String)>[
      ('', 'empty'),
      ('AA==', 'padding'),
      ('AA+B', 'standard alphabet'),
      ('AA B', 'whitespace'),
    ]) {
      test('ChallengeMustBeStrictBase64Url: $why', () {
        expect(
          () => ClientDataCanonical.build(ClientDataCanonical.typeCreate, value, 'https://example.com'),
          throwsArgumentError,
        );
      });
    }

    for (final (origin, why) in const <(String, String)>[
      ('https://exa"mple.com', 'quote'),
      (r'https://exa\mple.com', 'backslash'),
      ('https://exam\nple.com', 'control character'),
      ('', 'empty'),
    ]) {
      test('OriginMustBePlainAscii: $why', () {
        expect(() => ClientDataCanonical.build(ClientDataCanonical.typeCreate, challenge, origin), throwsArgumentError);
      });
    }
  });
}
