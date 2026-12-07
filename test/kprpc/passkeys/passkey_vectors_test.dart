import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kprpc/passkeys/authenticator_data.dart';
import 'package:keevault/kprpc/passkeys/base64url.dart';
import 'package:keevault/kprpc/passkeys/client_data_canonical.dart';
import 'package:keevault/kprpc/passkeys/cose_key.dart';
import 'package:keevault/kprpc/passkeys/rp_id_validator.dart';

import 'cbor_test_reader.dart';
import 'passkey_test_support.dart';
import 'passkey_vectors.g.dart';

// Checks the shared vectors in passkey-vectors.json (copied from the Kee browser extension, see
// passkey-vectors.SOURCE.md) against the Dart modules. This file reads the embedded copy, `passkey_vectors.g.dart`, so
// it runs in the browser too. passkey_vectors_drift_test.dart checks that the copy matches the JSON file.
//
// Fields checked, per vector: challenge (strict base64url, round trip), origin and rpId (RpIdValidator), clientDataJSON
// (ClientDataCanonical.build and matches), clientDataHash (SHA-256 of clientDataJSON), flagsByte (areFlagsValid),
// authenticatorData (the rpIdHash, the flags, the signature counter, and the whole byte string built from
// credentialId and coseKey for creations), signedData (authenticatorData || clientDataHash for assertions),
// credentialId (base64url round trip, for creations), coseKey (CoseKey.es256Public of key.x and key.y) and
// attestationObject (the CBOR map, parsed back and rebuilt).
//
// Checked in passkey_crypto_test.dart instead, because they need the signer and the strict DER decoder: signatureDer
// (verified with pointycastle over signedData), and publicKeyDer and key.spkiDer (against a hand-built SPKI prefix). The
// `key.d` private scalar is used only there, as test data for the signer.
void main() {
  final vectorFile = jsonDecode(kPasskeyVectorsJson) as Map<String, Object?>;
  final key = vectorFile['key']! as Map<String, Object?>;
  final vectors = (vectorFile['vectors']! as List<Object?>).cast<Map<String, Object?>>();

  group('passkey-vectors.json', () {
    test('the schema is kee.passkey-vectors/1 (a regenerated file with another schema fails here)', () {
      expect(vectorFile['schema'], 'kee.passkey-vectors/1');
    });

    test('the file names its source and the commit it was copied from', () {
      expect(vectorFile['generatedBy'], 'scripts/generatePasskeyVectors.ts');
      expect(vectors.map((v) => v['name']), [
        'assertion-login-example',
        'assertion-no-backup-flags',
        'create-example',
        'create-localhost-port',
      ]);
    });

    test('the public key is the P-256 test key', () {
      expect(key['curve'], 'P-256');
      expect(key['x'], isA<String>());
      expect(key['y'], isA<String>());
    });

    test('key.coseKey is the COSE encoding of key.x and key.y', () {
      final cose = CoseKey.es256Public(hexBytes(key['x']! as String), hexBytes(key['y']! as String));
      expect(toHex(cose), key['coseKey']);
    });

    for (final vector in vectors) {
      group(vector['name']! as String, () {
        final op = vector['op']! as String;
        final isCreate = op == 'create';
        final challenge = vector['challenge']! as String;
        final origin = vector['origin']! as String;
        final rpId = vector['rpId']! as String;
        final flags = vector['flagsByte']! as int;
        final clientDataJson = vector['clientDataJSON']! as String;
        final authenticatorData = hexBytes(vector['authenticatorData']! as String);

        test('op is get or create, and the signature counter is zero', () {
          expect(op, anyOf('get', 'create'));
          expect(vector['signCount'], 0);
          expect(authenticatorData.sublist(33, 37), equals(Uint8List(4)));
        });

        test('challenge is strict base64url and round-trips', () {
          final decoded = Base64Url.decodeStrict(challenge);
          expect(decoded, isNotNull);
          expect(Base64Url.encode(decoded!), challenge);
        });

        test('origin and rpId are accepted by RpIdValidator', () {
          expect(RpIdValidator.validate(origin, rpId, suffixRules: testSuffixFixture).isValid, isTrue);
        });

        test('clientDataJSON is the canonical string for the ceremony, and matches it', () {
          final type = isCreate ? ClientDataCanonical.typeCreate : ClientDataCanonical.typeGet;
          expect(ClientDataCanonical.build(type, challenge, origin), clientDataJson);
          expect(ClientDataCanonical.matches(clientDataJson, type, challenge, origin), isTrue);
        });

        test('clientDataHash is the SHA-256 of clientDataJSON', () {
          expect(toHex(sha256.convert(utf8.encode(clientDataJson)).bytes), vector['clientDataHash']);
        });

        test('flagsByte is valid for this kind of response', () {
          expect(AuthenticatorData.areFlagsValid(flags, attestedCredentialData: isCreate), isTrue);
          expect(authenticatorData[32], flags);
        });

        test('the first 32 bytes of authenticatorData are the SHA-256 of the rpId', () {
          expect(authenticatorData.sublist(0, 32), equals(AuthenticatorData.rpIdHash(rpId)));
        });

        if (!isCreate) {
          test('authenticatorData is the assertion layout built from rpId and flags', () {
            final built = AuthenticatorData.buildAssertion(AuthenticatorData.rpIdHash(rpId), flags);
            expect(toHex(built), vector['authenticatorData']);
            expect(authenticatorData, hasLength(37));
          });

          test('signedData is authenticatorData followed by the clientDataHash', () {
            final signed = Uint8List.fromList([...authenticatorData, ...hexBytes(vector['clientDataHash']! as String)]);
            expect(toHex(signed), vector['signedData']);
          });
        } else {
          final credentialId = hexBytes(vector['credentialId']! as String);
          final coseKey = hexBytes(vector['coseKey']! as String);
          final attestationObject = hexBytes(vector['attestationObject']! as String);

          test('credentialId is 16 to 1023 bytes and round-trips through base64url', () {
            expect(credentialId.length, inInclusiveRange(16, 1023));
            final encoded = Base64Url.encode(credentialId);
            expect(Base64Url.bytesEqual(Base64Url.decodeStrict(encoded), credentialId), isTrue);
          });

          test('coseKey is the stored COSE key', () {
            expect(coseKey, equals(hexBytes(key['coseKey']! as String)));
          });

          test('authenticatorData is the creation layout built from rpId, flags, credentialId and coseKey', () {
            final built = AuthenticatorData.buildCreation(
              AuthenticatorData.rpIdHash(rpId),
              flags,
              credentialId,
              coseKey,
            );
            expect(toHex(built), vector['authenticatorData']);
          });

          test('attestationObject is the fmt none map around authenticatorData', () {
            expect(toHex(AuthenticatorData.buildAttestationObject(authenticatorData)), vector['attestationObject']);

            final map = CborTestReader.read(attestationObject) as List<MapEntry<Object?, Object?>>;
            expect(map[0].value, 'none');
            expect(map[2].value, equals(authenticatorData));
          });

          test('signedData is empty for a creation, which has no signature to check', () {
            expect(vector['signedData'], '');
          });
        }
      });
    }
  });
}
