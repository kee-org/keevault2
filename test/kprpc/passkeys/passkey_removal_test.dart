// The removal marker (section 5.3a), the history scrub (5.3b), the shared "Remove passkey" routine and the Entry2
// summary (section 2a) of the V2 server contract, checked on their own. The service tests
// (service/passkey_methods_test.dart) cover the same rules through the JSON-RPC methods.
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/kprpc/passkeys/base64url.dart';
import 'package:keevault/kprpc/passkeys/kpex_fields.dart';
import 'package:keevault/kprpc/passkeys/passkey_crypto.dart';
import 'package:keevault/kprpc/passkeys/passkey_removal.dart';
import 'package:keevault/kprpc/passkeys/passkey_store.dart';

KdbxFile _newFile() {
  return KdbxFormat(
    null,
    null,
  ).create(Credentials(ProtectedValue.fromString('pw')), 'removal test', header: KdbxHeader.createV3());
}

Uint8List _id(int seed) => Uint8List.fromList([for (var i = 0; i < 32; i++) (seed + i * 11) & 0xff]);

/// An entry with a passkey for [id], as Kee stores it, with a password and a title. It is saved (clean), so the next
/// change makes a history item, as after a save in the app.
KdbxEntry _passkeyEntry(KdbxFile file, {required Uint8List id, String rpId = 'example.com', String? pem}) {
  final entry = KdbxEntry.create(file, file.body.rootGroup);
  entry.setString(KdbxKeyCommon.TITLE, PlainValue('Bank'));
  entry.setString(KdbxKeyCommon.USER_NAME, PlainValue('alice'));
  entry.setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('correct horse'));
  entry.setString(KdbxKeyCommon.URL, PlainValue('https://example.com'));
  entry.tags.set(['bank', 'Passkey']);
  entry.browserSettings = entry.browserSettings.copyWith(authenticationMethods: ['password', 'passkey']);
  KpexFields.writeCredential(
    entry,
    credentialId: id,
    rpId: rpId,
    userName: 'alice',
    userHandle: Uint8List.fromList([7, 7]),
    privateKeyPem: pem ?? PasskeyCrypto.generateKeyPair().privateKeyPem,
  );
  file.body.rootGroup.addEntry(entry);
  entry.clean();
  return entry;
}

List<String> _markerIn(KdbxObject object) {
  final raw = object.getCustomData(kPasskeyRemovedMarkerKey);
  return raw == null ? const [] : raw.split(' ');
}

Map<String, String?> _strings(KdbxEntry entry) => {
  for (final kv in entry.stringEntries) kv.key.key: kv.value?.getText(),
};

void main() {
  group('the removal marker (section 3, 5.3a)', () {
    test('a removed credential id is stored as base64url(SHA-256(id)), newest last, and a repeat moves to the end', () {
      final file = _newFile();
      final entry = _passkeyEntry(file, id: _id(1));
      final a = _id(1);
      final b = _id(2);
      markPasskeyRemoved(entry, a);
      markPasskeyRemoved(entry, b);
      markPasskeyRemoved(entry, a);
      expect(_markerIn(entry), [passkeyRemovalHash(b), passkeyRemovalHash(a)]);
      expect(passkeyRemovalHash(a), Base64Url.encode(Uint8List.fromList(sha256Bytes(a))));
      expect(
        entry.stringEntries.any((e) => e.key.key == kPasskeyRemovedMarkerKey),
        isFalse,
        reason: 'custom data, not a string',
      );
    });

    test('the marker keeps at most 32 hashes and drops the oldest', () {
      final file = _newFile();
      final entry = _passkeyEntry(file, id: _id(1));
      for (var i = 0; i < 33; i++) {
        markPasskeyRemoved(entry, _id(100 + i));
      }
      final hashes = _markerIn(entry);
      expect(hashes, hasLength(kPasskeyRemovedMarkerMax));
      expect(hashes, isNot(contains(passkeyRemovalHash(_id(100)))), reason: 'the oldest is gone');
      expect(hashes.last, passkeyRemovalHash(_id(132)));
      expect(hashes.first, passkeyRemovalHash(_id(101)));
    });

    test('a stored marker with duplicates is written back without them', () {
      final file = _newFile();
      final entry = _passkeyEntry(file, id: _id(1));
      final h = passkeyRemovalHash(_id(3));
      final other = passkeyRemovalHash(_id(4));
      entry.setCustomData(kPasskeyRemovedMarkerKey, '$h $other $h');
      markPasskeyRemoved(entry, _id(5));
      expect(_markerIn(entry), [h, other, passkeyRemovalHash(_id(5))]);
    });

    test('a removed passkey is one whose hash is in the marker of the entry', () {
      final file = _newFile();
      final entry = _passkeyEntry(file, id: _id(1));
      expect(isPasskeyRemoved(entry, _id(1)), isFalse);
      markPasskeyRemoved(entry, _id(1));
      expect(isPasskeyRemoved(entry, _id(1)), isTrue);
      expect(isPasskeyRemoved(entry, _id(2)), isFalse, reason: 'another id is not removed');
      expect(livePasskeyCredentialId(entry), isNull, reason: 'a removed passkey is absent');
    });

    test('a marker found only in a history item also removes the passkey', () {
      final file = _newFile();
      final entry = _passkeyEntry(file, id: _id(1));
      markPasskeyRemoved(entry, _id(1));
      // A later save and change back up the state with the marker. The current copy is then one without it.
      entry.clean();
      entry.setString(KdbxKeyCommon.NOTES, PlainValue('later'));
      entry.setCustomData(kPasskeyRemovedMarkerKey, null);
      expect(_markerIn(entry), isEmpty);
      expect(entry.history.any((item) => _markerIn(item).isNotEmpty), isTrue);
      expect(isPasskeyRemoved(entry, _id(1)), isTrue);
      expect(livePasskeyCredentialId(entry), isNull);
    });

    test('FindPasskeys does not list a passkey removed in a history item, and the summary omits it', () {
      final file = _newFile();
      final entry = _passkeyEntry(file, id: _id(1));
      expect(findPasskeys(file, 'example.com'), hasLength(1));
      expect(passkeySummaryOf(entry), isNotNull);
      markPasskeyRemoved(entry, _id(1));
      entry.clean();
      entry.setString(KdbxKeyCommon.NOTES, PlainValue('later'));
      entry.setCustomData(kPasskeyRemovedMarkerKey, null);
      expect(findPasskeys(file, 'example.com'), isEmpty);
      expect(passkeySummaryOf(entry), isNull);
    });
  });

  group('the history scrub (section 2b, 5.3b)', () {
    test('KPEX_PASSKEY_PRIVATE strings leave every history item, in any case; other strings and the entry stay', () {
      final file = _newFile();
      final entry = _passkeyEntry(file, id: _id(1));
      entry.setString(KdbxKeyCommon.NOTES, PlainValue('edit one'));
      entry.clean();
      entry.setString(KdbxKeyCommon.NOTES, PlainValue('edit two'));
      final history = entry.history.length;
      expect(history, greaterThan(0));
      final current = _strings(entry);

      scrubPasskeyPrivateFromHistory(entry);

      expect(entry.history.length, history, reason: 'the scrub adds no history item');
      for (final item in entry.history) {
        final names = _strings(item).keys;
        expect(names.where((n) => n.toUpperCase().startsWith('KPEX_PASSKEY_PRIVATE')), isEmpty);
        expect(names, contains(KpexFields.relyingParty), reason: 'the rest of the passkey stays in history');
      }
      expect(_strings(entry), current, reason: 'the current entry is not touched');
    });

    test('the scrub matches the private prefix in any case and not other names', () {
      expect(isPasskeyPrivateStringName('kpex_passkey_private_key_pem'), isTrue);
      expect(isPasskeyPrivateStringName('KPEX_PASSKEY_PRIVATEX'), isTrue);
      expect(isPasskeyPrivateStringName('KPEX_PASSKEY_USERNAME'), isFalse);
      expect(isPasskeyOwnedStringName('kpxc_passkey_username'), isTrue);
      expect(isPasskeyOwnedStringName('Password'), isFalse);
    });
  });

  group('removePasskeyFromEntry, the routine both RemovePasskey and the app use (mode passkey)', () {
    test('marks the passkey, removes its strings, the tag and the method, scrubs history, and keeps the rest', () {
      final file = _newFile();
      final entry = _passkeyEntry(file, id: _id(1));
      final before = _strings(entry);
      final history = entry.history.length;

      removePasskeyFromEntry(entry);

      expect(isPasskeyRemoved(entry, _id(1)), isTrue);
      expect(entry.stringEntries.where((e) => isPasskeyOwnedStringName(e.key.key)), isEmpty);
      expect(entry.tags.get(), ['bank']);
      expect(entry.browserSettings.authenticationMethods, ['password']);
      expect(entry.history.length, history + 1, reason: 'the backup is taken before the change');
      expect(_strings(entry)[KdbxKeyCommon.TITLE.key], before[KdbxKeyCommon.TITLE.key]);
      expect(_strings(entry)[KdbxKeyCommon.USER_NAME.key], before[KdbxKeyCommon.USER_NAME.key]);
      expect(_strings(entry)[KdbxKeyCommon.PASSWORD.key], before[KdbxKeyCommon.PASSWORD.key]);
      expect(_strings(entry)[KdbxKeyCommon.URL.key], before[KdbxKeyCommon.URL.key]);
      expect(_strings(entry.history.last)[KpexFields.privateKeyPem], isNull, reason: 'scrubbed from the backup');
    });

    test('a passkey-only entry gets "password" back as its only method', () {
      final file = _newFile();
      final entry = _passkeyEntry(file, id: _id(1));
      entry.browserSettings = entry.browserSettings.copyWith(authenticationMethods: ['passkey']);
      removePasskeyFromEntry(entry);
      expect(entry.browserSettings.authenticationMethods, ['password']);
    });

    test('an entry with no passkey strings is left alone apart from the marker', () {
      final file = _newFile();
      final entry = KdbxEntry.create(file, file.body.rootGroup);
      entry.setString(KdbxKeyCommon.TITLE, PlainValue('Plain'));
      file.body.rootGroup.addEntry(entry);
      removePasskeyFromEntry(entry);
      expect(_strings(entry), {KdbxKeyCommon.TITLE.key: 'Plain'});
    });
  });

  group('PasskeyEntrySnapshot (the rollback of a failed save, plan 14.7)', () {
    test('restore puts the strings, tags, custom data, methods, times and history back exactly', () {
      final file = _newFile();
      final entry = _passkeyEntry(file, id: _id(1));
      final snapshot = PasskeyEntrySnapshot.of(file, entry);
      final strings = _strings(entry);
      final modified = entry.times.lastModificationTime.get();
      final historyCount = entry.history.length;

      removePasskeyFromEntry(entry);
      entry.setString(KdbxKeyCommon.TITLE, PlainValue('changed'));
      entry.tags.set(['other']);
      expect(entry.history.length, greaterThan(historyCount));

      snapshot.restore(file);

      expect(_strings(entry), strings);
      expect(entry.tags.get(), ['bank', 'Passkey']);
      expect(entry.browserSettings.authenticationMethods, ['password', 'passkey']);
      expect(_markerIn(entry), isEmpty);
      expect(entry.history.length, historyCount);
      expect(entry.times.lastModificationTime.get(), modified, reason: 'times are restored too');
    });

    test('restore moves a removed entry back and removes a recycle bin that the change created', () {
      final file = _newFile();
      final entry = _passkeyEntry(file, id: _id(1));
      final root = file.body.rootGroup;
      final snapshot = PasskeyEntrySnapshot.of(file, entry);
      expect(file.recycleBin, isNull);

      markPasskeyRemoved(entry, _id(1));
      file.deleteEntry(entry);
      expect(file.recycleBin, isNotNull);

      snapshot.restore(file);

      expect(entry.parent, root);
      expect(file.recycleBin, isNull);
      expect(file.body.deletedObjects, isEmpty, reason: 'no tombstone');
    });

    test('restore does nothing when the entry is not in the file', () {
      final file = _newFile();
      final other = _newFile();
      final entry = _passkeyEntry(file, id: _id(1));
      final snapshot = PasskeyEntrySnapshot.of(file, entry);
      expect(() => snapshot.restore(other), returnsNormally);
    });
  });

  group('passkeySummaryOf (section 2a)', () {
    test('holds the RP ID, user name, canonical credential id and siteUnknown false, and no key material', () {
      final file = _newFile();
      final entry = _passkeyEntry(file, id: _id(9));
      final summary = passkeySummaryOf(entry)!;
      expect(summary.rpId, 'example.com');
      expect(summary.userName, 'alice');
      expect(summary.credentialId, Base64Url.encode(_id(9)));
      expect(summary.siteUnknown, isFalse);
      expect(summary.toJson().toString(), isNot(contains('PRIVATE')));
    });

    test('is null without a passkey, without a relying party, and for a removed passkey', () {
      final file = _newFile();
      final plain = KdbxEntry.create(file, file.body.rootGroup);
      expect(passkeySummaryOf(plain), isNull);

      final noRp = _passkeyEntry(file, id: _id(2));
      noRp.setString(KdbxKey(KpexFields.relyingParty), PlainValue(''));
      expect(passkeySummaryOf(noRp), isNull);

      final removed = _passkeyEntry(file, id: _id(3));
      markPasskeyRemoved(removed, _id(3));
      expect(passkeySummaryOf(removed), isNull);
    });
  });

  group('the string names', () {
    test('KPEX and KPXC names match in any case and nothing else does', () {
      expect(isPasskeyOwnedStringName('KPEX_PASSKEY_CREDENTIAL_ID'), isTrue);
      expect(isPasskeyOwnedStringName('kpex_passkey_username'), isTrue);
      expect(isPasskeyOwnedStringName('KPXC_PASSKEY_USERNAME'), isTrue);
      expect(isPasskeyOwnedStringName('KPEX_OTHER'), isFalse);
    });
  });
}

/// SHA-256 of [bytes], for the expected value of a hash in a test.
List<int> sha256Bytes(Uint8List bytes) => sha256.convert(bytes).bytes;
