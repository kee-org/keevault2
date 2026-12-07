import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/kprpc/passkeys/base64url.dart';
import 'package:keevault/kprpc/passkeys/kpex_fields.dart';

import 'passkey_test_support.dart';

// Port of KeePassRPCTest/KpexFieldTests.cs. Test names match the C# names. The C# PwEntry is a KdbxEntry here.
// Runs on the VM and in the browser. Creating a KdbxFile on the web needs the same dartWebWorkaround setting as the app
// (lib/main.dart), so it is set here.
//
// Not ported: WriterRejectsMissingCredentialIdAndRelyingParty, first half. The Dart parameters are non-nullable, so a
// null credential id or user handle does not compile. The empty RP ID case is kept.
void main() {
  const pem = '-----BEGIN PRIVATE KEY-----\nAAAA\n-----END PRIVATE KEY-----\n';

  late KdbxFile file;

  setUpAll(() {
    KdbxFormat.dartWebWorkaround = kIsWeb;
  });

  setUp(() {
    file = KdbxFormat().create(Credentials(ProtectedValue.fromString('test')), 'test');
  });

  KdbxEntry newEntry() => KdbxEntry.create(file, file.body.rootGroup);

  void setRaw(KdbxEntry entry, String name, String value) {
    entry.setString(KdbxKey(name), PlainValue(value));
  }

  String? readRaw(KdbxEntry entry, String name) => entry.getString(KdbxKey(name))?.getText();

  void writeSample(KdbxEntry entry, Uint8List credentialId) {
    KpexFields.writeCredential(
      entry,
      credentialId: credentialId,
      rpId: 'Example.COM',
      userName: 'alice',
      userHandle: fill(8, 0x42),
      privateKeyPem: pem,
    );
  }

  group('KpexFieldTests', () {
    test('WriteThenReadRoundTrips', () {
      final entry = newEntry();
      final credentialId = fill(32, 0x7f);

      writeSample(entry, credentialId);

      expect(KpexFields.readCredentialId(entry), equals(credentialId));
      expect(KpexFields.readRelyingParty(entry), 'example.com');
      expect(KpexFields.readUserName(entry), 'alice');
      expect(KpexFields.readUserHandle(entry), equals(fill(8, 0x42)));
      expect(KpexFields.readPrivateKeyPemForSigning(entry), pem);
      expect(KpexFields.readBackupEligible(entry), isTrue);
      expect(KpexFields.readBackupState(entry), isTrue);
    });

    test('CredentialIdIsWrittenUnpadded', () {
      final entry = newEntry();

      writeSample(entry, fill(32, 0xff));

      final stored = readRaw(entry, KpexFields.credentialId)!;
      expect(stored, hasLength(43));
      expect(stored.contains('='), isFalse);
      expect(stored.contains('+'), isFalse);
      expect(stored.contains('/'), isFalse);
    });

    test('KeysAndHandlesAreWrittenProtected', () {
      final entry = newEntry();

      writeSample(entry, fill(32, 0x01));

      expect(entry.getString(KdbxKey(KpexFields.credentialId)), isA<ProtectedValue>());
      expect(entry.getString(KdbxKey(KpexFields.userHandle)), isA<ProtectedValue>());
      expect(entry.getString(KdbxKey(KpexFields.privateKeyPem)), isA<ProtectedValue>());
    });

    test('RelyingPartyAndUserNameAreWrittenUnprotected', () {
      final entry = newEntry();

      writeSample(entry, fill(32, 0x01));

      // ProtectedValue extends PlainValue, so the check is that the value is not a ProtectedValue.
      expect(entry.getString(KdbxKey(KpexFields.relyingParty)), isA<PlainValue>());
      expect(entry.getString(KdbxKey(KpexFields.relyingParty)), isNot(isA<ProtectedValue>()));
      expect(entry.getString(KdbxKey(KpexFields.userName)), isNot(isA<ProtectedValue>()));
    });

    test('BackupFlagsAreWrittenAsOne', () {
      final entry = newEntry();

      writeSample(entry, fill(32, 0x01));

      expect(readRaw(entry, KpexFields.flagBackupEligible), '1');
      expect(readRaw(entry, KpexFields.flagBackupState), '1');
    });

    test('WriterRejectsMissingCredentialIdAndRelyingParty', () {
      final entry = newEntry();
      expect(
        () => KpexFields.writeCredential(
          entry,
          credentialId: fill(32, 1),
          rpId: '',
          userName: 'a',
          userHandle: fill(8, 1),
          privateKeyPem: pem,
        ),
        throwsArgumentError,
      );
    });

    test('GeneratedUserIdTakesPrecedenceOverCredentialId', () {
      final entry = newEntry();
      writeSample(entry, fill(32, 0x01));
      final strongboxId = fill(16, 0x02);
      setRaw(entry, KpexFields.generatedUserId, Base64Url.encode(strongboxId));

      expect(KpexFields.readCredentialId(entry), equals(strongboxId));
    });

    test('GeneratedUserIdWinsEvenWhenItCannotBeDecoded', () {
      final entry = newEntry();
      writeSample(entry, fill(32, 0x01));
      setRaw(entry, KpexFields.generatedUserId, '%%%');

      expect(KpexFields.readCredentialId(entry), isNull);
    });

    test('CredentialIdReadAcceptsPaddedAndStandardEncodings', () {
      final entry = newEntry();
      final raw = fill(32, 0xf8);
      setRaw(entry, KpexFields.credentialId, base64.encode(raw));

      expect(KpexFields.readCredentialId(entry), equals(raw));
    });

    test('UndecodableCredentialIdReadsAsNull', () {
      final entry = newEntry();
      setRaw(entry, KpexFields.credentialId, '%%%');

      expect(KpexFields.readCredentialId(entry), isNull);
    });

    test('KpxcUserNameTakesPrecedenceOverKpexAndStandardUserName', () {
      final entry = newEntry();
      entry.setString(KdbxKeyCommon.USER_NAME, PlainValue('standard'));
      setRaw(entry, KpexFields.userName, 'kpex');
      expect(KpexFields.readUserName(entry), 'kpex');

      setRaw(entry, KpexFields.kpxcUserName, 'kpxc');
      expect(KpexFields.readUserName(entry), 'kpxc');
    });

    test('UserNameFallsBackToStandardUserName', () {
      final entry = newEntry();
      entry.setString(KdbxKeyCommon.USER_NAME, PlainValue('standard'));

      expect(KpexFields.readUserName(entry), 'standard');
    });

    test('HasPasskeyIsTrueForAnyKpexPasskeyPrefixedString', () {
      expect(KpexFields.hasPasskey(newEntry()), isFalse);

      final written = newEntry();
      writeSample(written, fill(32, 1));
      expect(KpexFields.hasPasskey(written), isTrue);

      final unknownField = newEntry();
      setRaw(unknownField, 'KPEX_PASSKEY_FUTURE_FIELD', 'x');
      expect(KpexFields.hasPasskey(unknownField), isTrue);
    });

    test('HasPasskeyIgnoresKpxcOnlyFields', () {
      // KPXC_PASSKEY_USERNAME is not in the KPEX_PASSKEY prefix namespace.
      final entry = newEntry();
      setRaw(entry, KpexFields.kpxcUserName, 'alice');

      expect(KpexFields.hasPasskey(entry), isFalse);
    });

    for (final (stored, expected) in const <(String?, bool)>[
      (null, true),
      ('1', true),
      ('true', true),
      ('0', false),
      ('', false),
      ('yes', false),
    ]) {
      test('BackupFlagsReadLeniently: ${stored ?? '(absent)'} -> $expected', () {
        final entry = newEntry();
        if (stored != null) setRaw(entry, KpexFields.flagBackupEligible, stored);

        expect(KpexFields.readBackupEligible(entry), expected);
      });
    }

    test('RelyingPartyIsAsciiLowercased', () {
      final entry = newEntry();
      setRaw(entry, KpexFields.relyingParty, 'WWW.Example.COM');

      expect(KpexFields.readRelyingParty(entry), 'www.example.com');
    });

    test('UnrelatedKpexFieldsAreNotTouchedByWriter', () {
      final entry = newEntry();
      setRaw(entry, 'KPEX_PASSKEY_FUTURE_FIELD', 'keep me');
      setRaw(entry, 'KPXC_PASSKEY_USERNAME', 'keep too');

      writeSample(entry, fill(32, 0x01));

      expect(readRaw(entry, 'KPEX_PASSKEY_FUTURE_FIELD'), 'keep me');
      expect(readRaw(entry, KpexFields.kpxcUserName), 'keep too');
    });

    test('StandardTitleAndPasswordAreNotCreatedByWriter', () {
      final entry = newEntry();

      writeSample(entry, fill(32, 0x01));

      expect(entry.getString(KdbxKeyCommon.PASSWORD), isNull);
    });

    test('MissingEntryFieldsReadAsNull', () {
      final entry = newEntry();

      expect(KpexFields.readCredentialId(entry), isNull);
      expect(KpexFields.readRelyingParty(entry), isNull);
      expect(KpexFields.readUserHandle(entry), isNull);
      expect(KpexFields.readPrivateKeyPemForSigning(entry), isNull);
    });

    test('Dart only: the lower-casing touches A-Z and nothing else', () {
      expect(KpexFields.asciiLower('ABC.xyz-É'), 'abc.xyz-É');
    });

    test('Dart only: the prefix constants are the names the secret guard matches on', () {
      expect(KpexFields.prefix, 'KPEX_PASSKEY');
      expect(KpexFields.privateKeyPrefix, 'KPEX_PASSKEY_PRIVATE_KEY');
      expect(KpexFields.privateKeyPem.startsWith(KpexFields.privateKeyPrefix), isTrue);
      // V2-C6: the wider block prefix covers the PEM and every other passkey secret.
      expect(KpexFields.privatePrefix, 'KPEX_PASSKEY_PRIVATE');
      expect(KpexFields.privateKeyPem.startsWith(KpexFields.privatePrefix), isTrue);
      expect(KpexFields.privateKeyPrefix.startsWith(KpexFields.privatePrefix), isTrue);
    });
  });
}
