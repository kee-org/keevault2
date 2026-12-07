import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kprpc/passkeys/authenticator_data.dart';
import 'package:keevault/kprpc/passkeys/cbor_writer.dart';

import 'cbor_test_reader.dart';
import 'passkey_test_support.dart';

// Port of KeePassRPCTest/AuthenticatorDataTests.cs. Test names match the C# names.
//
// Not ported: AttestationObjectRejectsNullAuthData. The Dart parameters are non-nullable, so the compiler rules null out.
void main() {
  group('AuthenticatorDataTests', () {
    test('RpIdHashIsSha256OfUtf8RpId', () {
      expect(toHex(AuthenticatorData.rpIdHash('example.com')), exampleComRpIdHashHex);
      expect(toHex(AuthenticatorData.rpIdHash('localhost')), localhostRpIdHashHex);
    });

    test('AssertionIs37BytesWithZeroCounter', () {
      final authData = AuthenticatorData.buildAssertion(AuthenticatorData.rpIdHash('example.com'), 0x01);

      expect(authData, hasLength(37));
      expect(
        toHex(authData),
        '${exampleComRpIdHashHex}01'
        '00000000',
      );
    });

    test('AssertionFlagsAcceptedForV1', () {
      final hash = AuthenticatorData.rpIdHash('example.com');
      expect(AuthenticatorData.buildAssertion(hash, 0x01)[32], 0x01);
      expect(AuthenticatorData.buildAssertion(hash, 0x09)[32], 0x09);
      expect(AuthenticatorData.buildAssertion(hash, 0x19)[32], 0x19);
    });

    for (final (flags, why) in const <(int, String)>[
      (0x00, 'no user presence'),
      (0x05, 'UV set (F-15: never in v1)'),
      (0x03, 'RFU bit 1 set'),
      (0x21, 'RFU bit 5 set'),
      (0x11, 'BS without BE'),
      (0x81, 'ED set'),
      (0x41, 'AT set on an assertion'),
    ]) {
      test('AssertionFlagsRejectedWhenNotV1Valid: 0x${flags.toRadixString(16)} ($why)', () {
        expect(
          () => AuthenticatorData.buildAssertion(AuthenticatorData.rpIdHash('example.com'), flags),
          throwsArgumentError,
        );
      });
    }

    test('F15_UserVerifiedFlagIsRejectedForCreationToo', () {
      expect(
        () => AuthenticatorData.buildCreation(
          AuthenticatorData.rpIdHash('example.com'),
          0x45,
          fill(32, 0x33),
          hexBytes(coseKeyHex),
        ),
        throwsArgumentError,
      );
    });

    test('F28_CreationFlagsRequireAttestedDataBit', () {
      // UP without AT is not a creation response.
      expect(
        () => AuthenticatorData.buildCreation(
          AuthenticatorData.rpIdHash('example.com'),
          0x01,
          fill(32, 0x33),
          hexBytes(coseKeyHex),
        ),
        throwsArgumentError,
      );
      // ED is never allowed.
      expect(
        () => AuthenticatorData.buildCreation(
          AuthenticatorData.rpIdHash('example.com'),
          0xc1,
          fill(32, 0x33),
          hexBytes(coseKeyHex),
        ),
        throwsArgumentError,
      );
    });

    test('CreationLayoutMatchesPinnedBytes', () {
      final authData = AuthenticatorData.buildCreation(
        AuthenticatorData.rpIdHash('example.com'),
        0x41,
        fill(32, 0x33),
        hexBytes(coseKeyHex),
      );

      final expected =
          '$exampleComRpIdHashHex'
          '41'
          '00000000'
          '00000000000000000000000000000000'
          '0020'
          '${'3' * 64}'
          '$coseKeyHex';
      expect(toHex(authData), expected);
      expect(authData, hasLength(164));
    });

    test('CreationAaguidIsAllZeros', () {
      final authData = AuthenticatorData.buildCreation(
        AuthenticatorData.rpIdHash('example.com'),
        0x59,
        fill(16, 0x44),
        hexBytes(coseKeyHex),
      );

      expect(authData.sublist(37, 53), equals(Uint8List(16)));
    });

    for (final (length, accepted) in const <(int, bool)>[(15, false), (16, true), (1023, true), (1024, false)]) {
      test('CredentialIdLengthIsBounded: $length -> ${accepted ? 'accepted' : 'rejected'}', () {
        final hash = AuthenticatorData.rpIdHash('example.com');
        if (accepted) {
          final authData = AuthenticatorData.buildCreation(hash, 0x41, fill(length, 0x55), hexBytes(coseKeyHex));
          expect(authData, hasLength(37 + 16 + 2 + length + 77));
        } else {
          expect(
            () => AuthenticatorData.buildCreation(hash, 0x41, fill(length, 0x55), hexBytes(coseKeyHex)),
            throwsArgumentError,
          );
        }
      });
    }

    test('RpIdHashMustBe32Bytes', () {
      expect(() => AuthenticatorData.buildAssertion(fill(31, 0), 0x01), throwsArgumentError);
      expect(() => AuthenticatorData.buildAssertion(fill(33, 0), 0x01), throwsArgumentError);
    });

    test('AttestationObjectMatchesPinnedBytesForAssertionSizedAuthData', () {
      final authData = AuthenticatorData.buildAssertion(AuthenticatorData.rpIdHash('example.com'), 0x01);

      final attestation = AuthenticatorData.buildAttestationObject(authData);

      // a3 "fmt" "none" "attStmt" a0 "authData" bstr(37)
      expect(toHex(attestation), 'a363666d74646e6f6e656761747453746d74a06861757468446174615825${toHex(authData)}');
    });

    test('AttestationObjectParsesBackToFmtNoneAndSameAuthData', () {
      final authData = AuthenticatorData.buildCreation(
        AuthenticatorData.rpIdHash('example.com'),
        0x41,
        fill(32, 0x33),
        hexBytes(coseKeyHex),
      );

      final map =
          CborTestReader.read(AuthenticatorData.buildAttestationObject(authData)) as List<MapEntry<Object?, Object?>>;

      expect(map, hasLength(3));
      expect(map[0].key, 'fmt');
      expect(map[0].value, 'none');
      expect(map[1].key, 'attStmt');
      expect(map[1].value, isEmpty);
      expect(map[2].key, 'authData');
      expect(map[2].value, equals(authData));
    });

    test('Dart only: flags outside a byte are never valid', () {
      expect(AuthenticatorData.areFlagsValid(0x101, attestedCredentialData: false), isFalse);
      expect(AuthenticatorData.areFlagsValid(-1, attestedCredentialData: false), isFalse);
      expect(
        () => AuthenticatorData.buildAssertion(AuthenticatorData.rpIdHash('example.com'), 0x101),
        throwsArgumentError,
      );
    });

    test('Dart only: the attestation object is the same bytes the writer gives for the same map', () {
      final authData = AuthenticatorData.buildAssertion(AuthenticatorData.rpIdHash('example.com'), 0x01);
      final writer = CborWriter()
        ..writeMapHeader(3)
        ..writeText('fmt')
        ..writeText('none')
        ..writeText('attStmt')
        ..writeMapHeader(0)
        ..writeText('authData')
        ..writeBytes(authData);
      expect(AuthenticatorData.buildAttestationObject(authData), equals(writer.toBytes()));
    });
  });
}
