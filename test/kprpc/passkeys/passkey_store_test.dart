// The passkey store (plan P4.2, spec 14.6, C# PasskeyStore.cs and PasskeyWriteJob.cs): find, create, the exclusion and
// uniqueness checks inside the write, the entry conventions, the group choice, the rollback without a tombstone, and
// canCreate. Keys are real P-256 keys from PasskeyCrypto, so a created passkey can be checked by signing with it.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/kprpc/passkeys/kpex_fields.dart';
import 'package:keevault/kprpc/passkeys/passkey_crypto.dart';
import 'package:keevault/kprpc/passkeys/passkey_errors.dart';
import 'package:keevault/kprpc/passkeys/passkey_store.dart';
import 'package:keevault/kprpc/service/kdbx_to_dto.dart';

KdbxFile _newVault() {
  return KdbxFormat(
    null,
    null,
  ).create(Credentials(ProtectedValue.fromString('pw')), 'passkey store test', header: KdbxHeader.createV3());
}

Uint8List _id(int seed) => Uint8List.fromList(List<int>.generate(32, (i) => (seed + i) & 0xff));

String _pem() => PasskeyCrypto.generateKeyPair().privateKeyPem;

PasskeyCredentialDraft _draft({
  String rpId = 'example.com',
  String rpName = 'Example',
  String userName = 'alice',
  Uint8List? credentialId,
  String? privateKeyPem,
  List<Uint8List> exclude = const [],
  String? parentGroupUuid,
}) {
  return PasskeyCredentialDraft(
    rpId: rpId,
    rpName: rpName,
    userName: userName,
    userHandle: Uint8List.fromList([1, 2, 3, 4]),
    credentialId: credentialId ?? _id(10),
    privateKeyPem: privateKeyPem ?? _pem(),
    excludeCredentialIds: exclude,
    parentGroupUuid: parentGroupUuid,
  );
}

KdbxEntry _entryWithUuid(KdbxFile file, String hex) {
  return file.body.rootGroup
      .getAllEntries(enterRecycleBin: true)
      .values
      .singleWhere((e) => kprpcUuidHex(e.uuid) == hex);
}

/// Stores a passkey entry directly, as an earlier create would have, for the find and exclusion tests.
KdbxEntry _storePasskey(
  KdbxFile file, {
  required Uint8List credentialId,
  String rpId = 'example.com',
  String? pem,
  KdbxGroup? group,
  String title = 'stored',
}) {
  final parent = group ?? file.body.rootGroup;
  final entry = KdbxEntry.create(file, parent);
  entry.setString(KdbxKeyCommon.TITLE, PlainValue(title));
  entry.setString(KdbxKeyCommon.USER_NAME, PlainValue('bob'));
  KpexFields.writeCredential(
    entry,
    credentialId: credentialId,
    rpId: rpId,
    userName: 'bob',
    userHandle: Uint8List.fromList([9]),
    privateKeyPem: pem ?? _pem(),
  );
  parent.addEntry(entry);
  return entry;
}

void main() {
  group('find', () {
    test('returns a passkey for the RP ID, and only that RP ID (exact match)', () {
      final file = _newVault();
      _storePasskey(file, credentialId: _id(1), rpId: 'example.com');
      _storePasskey(file, credentialId: _id(2), rpId: 'sub.example.com');

      final found = findPasskeys(file, 'example.com');
      expect(found, hasLength(1));
      expect(found.single.rpId, 'example.com');
      expect(found.single.credentialId, _id(1));
      expect(findPasskeys(file, 'other.example.com'), isEmpty);
      expect(findPasskeys(file, ''), isEmpty);
    });

    test('with credential ids, returns only the ids requested (byte comparison)', () {
      final file = _newVault();
      _storePasskey(file, credentialId: _id(1));
      _storePasskey(file, credentialId: _id(2));

      expect(findPasskeys(file, 'example.com', credentialIds: [_id(2)]).map((c) => c.credentialId), [_id(2)]);
      expect(findPasskeys(file, 'example.com', credentialIds: [_id(3)]), isEmpty);
      expect(findPasskeys(file, 'example.com', credentialIds: const []), hasLength(2));
    });

    test('skips entries in the recycle bin, expired entries, and entries hidden from Kee', () {
      final file = _newVault();
      final binned = _storePasskey(file, credentialId: _id(1), title: 'binned');
      file.deleteEntry(binned); // moves it to the recycle bin
      final expired = _storePasskey(file, credentialId: _id(2), title: 'expired');
      expired.times.expires.set(true);
      expired.times.expiryTime.set(DateTime.utc(2000));
      final hidden = _storePasskey(file, credentialId: _id(3), title: 'hidden');
      hidden.browserSettings = BrowserEntrySettings(
        matcherConfigs: [EntryMatcherConfig(matcherType: EntryMatcherType.Hide)],
      );
      final live = _storePasskey(file, credentialId: _id(4), title: 'live');

      final found = findPasskeys(file, 'example.com', now: DateTime.utc(2026, 12, 7));
      expect(found.map((c) => c.entryUuid), [kprpcUuidHex(live.uuid)]);
    });

    test('lists only keys that parse as P-256', () {
      final file = _newVault();
      _storePasskey(file, credentialId: _id(1), pem: 'not a key');
      _storePasskey(file, credentialId: _id(2));

      expect(findPasskeys(file, 'example.com').map((c) => c.credentialId), [_id(2)]);
    });

    test('an entry with no credential id is never returned', () {
      final file = _newVault();
      final entry = KdbxEntry.create(file, file.body.rootGroup);
      entry.setString(KdbxKeyCommon.TITLE, PlainValue('no id'));
      KpexFields.writeCredential(
        entry,
        credentialId: Uint8List(0),
        rpId: 'example.com',
        userHandle: Uint8List(0),
        privateKeyPem: _pem(),
      );
      file.body.rootGroup.addEntry(entry);
      expect(findPasskeys(file, 'example.com'), isEmpty);
    });
  });

  group('create', () {
    test('adds the entry with the spec 14.6 conventions, and the passkey can be found and signs', () {
      final file = _newVault();
      final draft = _draft(credentialId: _id(7));
      final uuid = createPasskeyEntry(file, draft);

      final entry = _entryWithUuid(file, uuid);
      expect(entry.getString(KdbxKeyCommon.TITLE)?.getText(), 'Example (Passkey)');
      expect(entry.getString(KdbxKeyCommon.URL)?.getText(), 'https://example.com');
      expect(entry.getString(KdbxKeyCommon.USER_NAME)?.getText(), 'alice');
      expect(entry.tags.get(), ['Passkey']);
      expect(entry.browserSettings.authenticationMethods, ['passkey']);
      expect(entry.browserSettings.behaviour, BrowserAutoFillBehaviour.NeverAutoFillNeverAutoSubmit);

      // The KPEX strings: protected where the spec says, the RP ID lower case, both backup flags "1"
      expect(entry.getString(KdbxKey(KpexFields.credentialId)), isA<ProtectedValue>());
      expect(entry.getString(KdbxKey(KpexFields.userHandle)), isA<ProtectedValue>());
      expect(entry.getString(KdbxKey(KpexFields.privateKeyPem)), isA<ProtectedValue>());
      expect(entry.getString(KdbxKey(KpexFields.flagBackupEligible))?.getText(), '1');
      expect(entry.getString(KdbxKey(KpexFields.flagBackupState))?.getText(), '1');
      expect(KpexFields.readRelyingParty(entry), 'example.com');

      final found = findPasskeys(file, 'example.com');
      expect(found.single.entryUuid, uuid);
      expect(found.single.credentialId, _id(7));

      final pem = KpexFields.readPrivateKeyPemForSigning(entry)!;
      expect(pem, draft.privateKeyPem);
      final der = PasskeyCrypto.signSha256Der(pem, Uint8List.fromList([1, 2, 3]));
      expect(EcdsaDer.decode(der), isNotNull, reason: 'the stored key signs');
    });

    test('the title uses the RP ID when the name is empty', () {
      final file = _newVault();
      final uuid = createPasskeyEntry(file, _draft(rpName: ''));
      expect(_entryWithUuid(file, uuid).getString(KdbxKeyCommon.TITLE)?.getText(), 'example.com (Passkey)');
    });

    test('a credential id that is excluded refuses the create and adds nothing', () {
      final file = _newVault();
      _storePasskey(file, credentialId: _id(5));
      final before = file.body.rootGroup.getAllEntries(enterRecycleBin: true).length;

      expect(
        () => createPasskeyEntry(file, _draft(credentialId: _id(6), exclude: [_id(5)])),
        throwsA(isA<PasskeyError>().having((e) => e.code, 'code', PasskeyErrorCodes.excluded)),
      );
      expect(file.body.rootGroup.getAllEntries(enterRecycleBin: true), hasLength(before));
    });

    test('a credential id already stored anywhere (a concurrent create) refuses the write (PASSKEY_INTERNAL)', () {
      final file = _newVault();
      // A passkey with the same id, stored by a create that finished first. Even in the recycle bin it counts.
      final earlier = _storePasskey(file, credentialId: _id(8));
      file.deleteEntry(earlier);
      final before = file.body.rootGroup.getAllEntries(enterRecycleBin: true).length;

      expect(
        () => createPasskeyEntry(file, _draft(credentialId: _id(8))),
        throwsA(isA<PasskeyError>().having((e) => e.code, 'code', PasskeyErrorCodes.internal)),
      );
      expect(file.body.rootGroup.getAllEntries(enterRecycleBin: true), hasLength(before));
    });

    test('a key that is not P-256 is refused as a key format error, and nothing is added', () {
      final file = _newVault();
      expect(
        () => createPasskeyEntry(file, _draft(privateKeyPem: 'not a key')),
        throwsA(isA<PasskeyError>().having((e) => e.code, 'code', PasskeyErrorCodes.keyFormat)),
      );
      expect(file.body.rootGroup.getAllEntries(enterRecycleBin: true), isEmpty);
    });

    test('the requested group is used when it exists outside the recycle bin', () {
      final file = _newVault();
      final sub = KdbxGroup.create(ctx: file.ctx, parent: file.body.rootGroup, name: 'Sites');
      file.body.rootGroup.addGroup(sub);

      final uuid = createPasskeyEntry(file, _draft(parentGroupUuid: kprpcUuidHex(sub.uuid)));
      expect(_entryWithUuid(file, uuid).parent, sub);
    });

    test('an unknown or recycled requested group falls back to the home group (the root here)', () {
      final file = _newVault();
      final uuid = createPasskeyEntry(file, _draft(parentGroupUuid: 'FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF'));
      expect(_entryWithUuid(file, uuid).parent, file.body.rootGroup);
    });
  });

  group('rollback of an unsaved create', () {
    test('removes the entry and records no DeletedObject tombstone', () {
      final file = _newVault();
      final tombstonesBefore = file.body.deletedObjects.length;

      final uuid = createPasskeyEntry(file, _draft());
      expect(findPasskeys(file, 'example.com'), hasLength(1));

      removeUnsavedPasskeyEntry(file, uuid);

      expect(findPasskeys(file, 'example.com'), isEmpty);
      expect(file.body.rootGroup.getAllEntries(enterRecycleBin: true), isEmpty);
      expect(file.body.deletedObjects.length, tombstonesBefore, reason: 'an unsaved entry must not sync as a deletion');
    });

    test('does nothing when the entry is not in the file, so it is safe on either copy', () {
      final file = _newVault();
      final tombstonesBefore = file.body.deletedObjects.length;
      removeUnsavedPasskeyEntry(file, 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA');
      expect(file.body.deletedObjects.length, tombstonesBefore);
    });
  });

  group('passkeyCanCreate', () {
    test('is true only for a loaded, writable, non-demo vault outside autofill', () {
      bool can({bool loaded = true, bool demo = false, bool ro = false, bool autofill = false}) =>
          passkeyCanCreate(vaultLoaded: loaded, isDemo: demo, readOnly: ro, autofilling: autofill);
      expect(can(), isTrue);
      expect(can(loaded: false), isFalse);
      expect(can(demo: true), isFalse);
      expect(can(ro: true), isFalse);
      expect(can(autofill: true), isFalse);
    });
  });
}
