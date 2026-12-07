// Passkey entries through a KDBX save, a read back, and the sync merge (plan P4.8). The KPEX_PASSKEY_* strings are
// ordinary entry strings with protection flags, so they must come through every save and merge unchanged: the same
// names, the same text and the same protected flag. kdbx.dart's merge works per entry, not per string: the entry with
// the later lastModificationTime replaces the other copy's strings, and the other copy survives only as history
// (kdbx_entry.dart `merge` and `_overwriteFrom`). The scenarios below record what that means for passkeys.
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/kprpc/passkeys/kpex_fields.dart';
import 'package:keevault/kprpc/passkeys/passkey_crypto.dart';
import 'package:keevault/kprpc/passkeys/passkey_store.dart';
import 'package:keevault/kprpc/service/kdbx_to_dto.dart';

final _t0 = DateTime.utc(2026, 1, 2, 3, 4, 5);
final _t1 = DateTime.utc(2026, 2, 3, 4, 5, 6);
final _t2 = DateTime.utc(2026, 3, 4, 5, 6, 7);
final _t3 = DateTime.utc(2026, 4, 5, 6, 7, 8);

final _credentials = Credentials(ProtectedValue.fromString('pw'));

/// KDBX 4, as the app writes it, so that custom data and times keep their precision.
KdbxFile _newVault() => withClock(
  Clock.fixed(_t0),
  () => KdbxFormat().create(_credentials, 'passkey file compat', header: KdbxHeader.createV4()),
);

/// Saves [file] to bytes and opens them again with the app's credentials.
Future<KdbxFile> _reload(KdbxFile file) async => KdbxFormat().read(await file.save(), _credentials);

/// A passkey draft with a real P-256 key, so the stored key can be checked by signing with it.
PasskeyCredentialDraft _draft({int seed = 10}) {
  return PasskeyCredentialDraft(
    rpId: 'example.com',
    rpName: 'Example',
    userName: 'alice',
    userHandle: Uint8List.fromList([1, 2, 3, seed]),
    credentialId: Uint8List.fromList(List<int>.generate(32, (i) => (seed + i) & 0xff)),
    privateKeyPem: PasskeyCrypto.generateKeyPair().privateKeyPem,
  );
}

/// The KPEX_PASSKEY and KPXC_PASSKEY strings of [entry] as name -> (text, protected). Compared as a whole, so a missing
/// string, an extra string, a changed value and a changed protection flag all show up.
Map<String, (String, bool)> _passkeyStrings(KdbxEntry entry) {
  return {
    for (final kv in entry.stringEntries)
      if (kv.key.key.startsWith(KpexFields.prefix) || kv.key.key.startsWith('KPXC_PASSKEY'))
        kv.key.key: (kv.value!.getText(), kv.value is ProtectedValue),
  };
}

/// The protection flags the passkey strings must have (plan section 14.6): identifiers and the key are protected,
/// the RP ID, user name and the backup flags are not.
const Map<String, bool> _expectedProtection = {
  KpexFields.credentialId: true,
  KpexFields.userHandle: true,
  KpexFields.privateKeyPem: true,
  KpexFields.relyingParty: false,
  KpexFields.userName: false,
  KpexFields.flagBackupEligible: false,
  KpexFields.flagBackupState: false,
};

KdbxEntry _entryByUuid(KdbxFile file, String hex) =>
    file.body.rootGroup.getAllEntries(enterRecycleBin: true).values.singleWhere((e) => kprpcUuidHex(e.uuid) == hex);

/// The entry with [hex] in [file], or null when it is not there.
KdbxEntry? _entryIfPresent(KdbxFile file, String hex) {
  final matches = file.body.rootGroup
      .getAllEntries(enterRecycleBin: true)
      .values
      .where((e) => kprpcUuidHex(e.uuid) == hex);
  return matches.isEmpty ? null : matches.single;
}

/// Checks that [entry] holds exactly the passkey strings [expected] (names, text and protection flags), the protection
/// flags of spec 14.6, and the Kee `passkey` authentication method.
void _expectPasskeyIntact(KdbxEntry entry, Map<String, (String, bool)> expected, {required String reason}) {
  final actual = _passkeyStrings(entry);
  expect(actual, expected, reason: 'passkey strings (names, text, protected flag): $reason');
  for (final MapEntry(key: name, value: protected) in _expectedProtection.entries) {
    expect(actual[name]?.$2, protected, reason: '$name protection flag: $reason');
  }
  expect(entry.browserSettings.authenticationMethods, ['passkey'], reason: 'Kee authenticationMethods: $reason');
}

/// Creates a passkey at [_t1] (the clock matters: the merges compare modification times).
String _create(KdbxFile file, PasskeyCredentialDraft draft) {
  return withClock(Clock.fixed(_t1), () => createPasskeyEntry(file, draft, now: _t1));
}

/// Two copies of one vault that already holds an ordinary entry, as two devices that last synced would have.
Future<(KdbxFile, KdbxFile)> _twoDevices() async {
  final base = withClock(Clock.fixed(_t0), () {
    final file = _newVault();
    final entry = KdbxEntry.create(file, file.body.rootGroup);
    entry.setString(KdbxKeyCommon.TITLE, PlainValue('shared'));
    file.body.rootGroup.addEntry(entry);
    return file;
  });
  final bytes = await base.save();
  return (await KdbxFormat().read(bytes, _credentials), await KdbxFormat().read(bytes, _credentials));
}

void main() {
  group('save and reopen (KDBX 4)', () {
    test(
      'every KPEX_PASSKEY string keeps its text and protection flag, and authenticationMethods stays passkey',
      () async {
        final file = _newVault();
        final uuid = _create(file, _draft());
        final before = _passkeyStrings(_entryByUuid(file, uuid));
        expect(before.keys.toSet(), _expectedProtection.keys.toSet(), reason: 'the canonical set from spec 14.6');

        final reopened = await _reload(file);
        _expectPasskeyIntact(_entryByUuid(reopened, uuid), before, reason: 'after save and reopen');
      },
    );

    test('the stored key and credential id are the same after a reopen, and the passkey is still found', () async {
      final file = _newVault();
      final uuid = _create(file, _draft());
      final reopened = await _reload(file);
      final before = _entryByUuid(file, uuid);
      final after = _entryByUuid(reopened, uuid);
      expect(KpexFields.readPrivateKeyPemForSigning(after), KpexFields.readPrivateKeyPemForSigning(before));
      expect(KpexFields.readCredentialId(after), KpexFields.readCredentialId(before));
      expect(findPasskeys(reopened, 'example.com'), hasLength(1));
    });
  });

  group('sync merge', () {
    test(
      '(a) a passkey created on A and merged into B, which lacks it: present with identical strings and flags',
      () async {
        final (a, b) = await _twoDevices();
        final uuid = _create(a, _draft());
        final expected = _passkeyStrings(_entryByUuid(a, uuid));

        b.merge(await _reload(a));

        _expectPasskeyIntact(_entryByUuid(b, uuid), expected, reason: 'merged into B');
        _expectPasskeyIntact(_entryByUuid(await _reload(b), uuid), expected, reason: 'B after save and reopen');
      },
    );

    test('(b) edited on both sides (title on A, notes on B): the later edit wins the entry, KPEX strings and flags kept', () async {
      final (a, _) = await _twoDevices();
      final uuid = _create(a, _draft());
      final expected = _passkeyStrings(_entryByUuid(a, uuid));
      final common = await _reload(a);

      // Both devices start from the same saved state with the passkey, then each edits the entry
      final onA = await _reload(common);
      final onB = await _reload(common);
      withClock(
        Clock.fixed(_t2),
        () => _entryByUuid(onA, uuid).setString(KdbxKeyCommon.TITLE, PlainValue('renamed on A')),
      );
      withClock(
        Clock.fixed(_t3),
        () => _entryByUuid(onB, uuid).setString(KdbxKeyCommon.NOTES, PlainValue('notes on B')),
      );

      onB.merge(await _reload(onA));
      final merged = _entryByUuid(onB, uuid);
      // Per-entry merge: B's copy is the newer one, so its notes are kept and A's title edit is not (it is in history).
      expect(merged.getString(KdbxKeyCommon.NOTES)?.getText(), 'notes on B');
      expect(merged.getString(KdbxKeyCommon.TITLE)?.getText(), isNot('renamed on A'));
      _expectPasskeyIntact(merged, expected, reason: 'both edited, B newer');

      // Merged the other way, A ends with the same passkey strings
      final aMerged = await _reload(onA);
      aMerged.merge(await _reload(onB));
      _expectPasskeyIntact(_entryByUuid(aMerged, uuid), expected, reason: 'both edited, merged back into A');
    });

    test('(c) removed on A while B edited another field: the later modification decides, the removal is not field-level', () async {
      final (a, _) = await _twoDevices();
      final uuid = _create(a, _draft());
      final expected = _passkeyStrings(_entryByUuid(a, uuid));
      final common = await _reload(a);

      // "Remove passkey" (entry_cubit.dart `removePasskey`) deletes every KPEX_PASSKEY* string and sets the Kee
      // authentication methods to password. The same string deletes are made here, at [at].
      Future<KdbxFile> removedOn(DateTime at) async {
        final file = await _reload(common);
        withClock(Clock.fixed(at), () {
          final entry = _entryByUuid(file, uuid);
          for (final name in expected.keys) {
            entry.removeString(KdbxKey(name));
          }
          entry.browserSettings = entry.browserSettings.copyWith(authenticationMethods: ['password']);
        });
        return file;
      }

      // c1: A removes at t2, B edits the notes at t3. B's copy is newer and wins as a whole, so the removal is lost and
      // the passkey strings come back on both devices. The user's removal is undone by an unrelated edit elsewhere.
      final removedOnA = await removedOn(_t2);
      final onB = await _reload(common);
      withClock(
        Clock.fixed(_t3),
        () => _entryByUuid(onB, uuid).setString(KdbxKeyCommon.NOTES, PlainValue('notes on B')),
      );
      onB.merge(await _reload(removedOnA));
      final c1 = _entryByUuid(onB, uuid);
      expect(c1.getString(KdbxKeyCommon.NOTES)?.getText(), 'notes on B');
      _expectPasskeyIntact(c1, expected, reason: 'c1: B newer, so the passkey removal on A is overridden');

      // c2: B edits the notes at t2, A removes at t3. A's copy is newer and wins as a whole: the removal is kept with no
      // KPEX string left behind, and B's notes edit survives only in history.
      final onB2 = await _reload(common);
      withClock(
        Clock.fixed(_t2),
        () => _entryByUuid(onB2, uuid).setString(KdbxKeyCommon.NOTES, PlainValue('notes on B')),
      );
      final removedOnA2 = await removedOn(_t3);
      onB2.merge(await _reload(removedOnA2));
      final c2 = _entryByUuid(onB2, uuid);
      expect(c2.getString(KdbxKeyCommon.NOTES)?.getText(), isNot('notes on B'));
      expect(_passkeyStrings(c2), isEmpty, reason: 'c2: A newer, so the removal is kept');
      expect(c2.browserSettings.authenticationMethods, ['password']);
    });

    test('(d) an unsaved passkey rolled back with removeUnsavedPasskeyEntry leaves no tombstone, and a merge deletes nothing', () async {
      final (a, b) = await _twoDevices();
      // B has a saved passkey that A does not have
      final bUuid = _create(b, _draft(seed: 40));
      final bSaved = await _reload(b);
      final tombstonesBefore = a.body.deletedObjects.length;

      // A creates a passkey, the save fails, and the change is rolled back
      final aUuid = _create(a, _draft(seed: 70));
      expect(_entryIfPresent(a, aUuid), isNotNull);
      removeUnsavedPasskeyEntry(a, aUuid);
      expect(_entryIfPresent(a, aUuid), isNull);
      expect(a.body.deletedObjects.length, tombstonesBefore, reason: 'no tombstone from the rollback');

      // A's rolled-back copy merged into B (which has the saved passkey): nothing is deleted
      final expected = _passkeyStrings(_entryByUuid(bSaved, bUuid));
      bSaved.merge(await _reload(a));
      expect(_entryIfPresent(bSaved, aUuid), isNull, reason: 'the rolled-back entry never existed on B');
      _expectPasskeyIntact(_entryByUuid(bSaved, bUuid), expected, reason: 'B passkey after merge with the rollback');
      expect(bSaved.body.deletedObjects.length, 0, reason: 'nothing was recorded as deleted');

      // And B's passkey arrives intact on A, which had rolled its own copy back
      a.merge(await _reload(bSaved));
      _expectPasskeyIntact(_entryByUuid(a, bUuid), expected, reason: "B's passkey merged into A");
    });
  });
}
