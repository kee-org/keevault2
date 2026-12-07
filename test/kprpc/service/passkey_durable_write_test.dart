// The durable write of the vault port (plan P4.2, D6) and the passkey create that runs inside it, with the fake port,
// and the write queue's own busy wait (20 s for passkeys). The cubit side is in test/vault_cubit_durable_write_test.dart.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/kprpc/jsonrpc/dispatcher.dart';
import 'package:keevault/kprpc/passkeys/passkey_crypto.dart';
import 'package:keevault/kprpc/passkeys/passkey_errors.dart';
import 'package:keevault/kprpc/passkeys/passkey_store.dart';
import 'package:keevault/kprpc/service/write_queue.dart';

import 'fake_vault_port.dart';

KdbxFile _newVault() {
  return KdbxFormat(
    null,
    null,
  ).create(Credentials(ProtectedValue.fromString('pw')), 'durable port test', header: KdbxHeader.createV3());
}

PasskeyCredentialDraft _draft({Uint8List? credentialId, List<Uint8List> exclude = const []}) {
  return PasskeyCredentialDraft(
    rpId: 'example.com',
    rpName: 'Example',
    userName: 'alice',
    userHandle: Uint8List.fromList([1, 2]),
    credentialId: credentialId ?? Uint8List.fromList(List<int>.generate(32, (i) => i + 40)),
    privateKeyPem: PasskeyCrypto.generateKeyPair().privateKeyPem,
    excludeCredentialIds: exclude,
  );
}

/// Write-queue signals for a vault that stays busy.
class _BusySignals implements KprpcWriteSignals {
  @override
  bool get isBusy => true;
  @override
  bool get isLocked => false;
  @override
  KprpcEditedEntry? get editedEntry => null;
  @override
  Stream<void> get changes => const Stream<void>.empty();
}

void main() {
  group('the write queue', () {
    test('a busy wait given for one write replaces the default for that write only', () async {
      // The default is two minutes; the passkey write passes its own (20 s), shortened here so the test is quick
      final queue = KprpcWriteQueue(_BusySignals(), busyTimeout: const Duration(minutes: 2));
      var ran = false;
      await expectLater(
        queue.run<void>(entryUuid: null, busyWait: const Duration(milliseconds: 30), apply: () async => ran = true),
        throwsA(isA<KprpcMethodException>()),
      );
      expect(ran, isFalse);
    });
  });

  group('FakeKprpcVaultPort.applyChangeDurably (the contract the app adapter keeps)', () {
    test('a passkey create is stored once the local save has completed, and found afterwards', () async {
      final file = _newVault();
      final port = FakeKprpcVaultPort(openFile: file);
      final draft = _draft();

      final uuid = await port.applyChangeDurably<String>(
        (f) => createPasskeyEntry(f, draft),
        removeUnsavedPasskeyEntry,
      );

      expect(port.durableSaves, 1);
      expect(findPasskeys(file, 'example.com').single.entryUuid, uuid);
    });

    test(
      'a failed local save rolls the create back, records no tombstone, and fails with PASSKEY_STORAGE_FAILED',
      () async {
        final file = _newVault();
        final port = FakeKprpcVaultPort(openFile: file)..failNextLocalSave = true;
        final tombstonesBefore = file.body.deletedObjects.length;

        await expectLater(
          port.applyChangeDurably<String>((f) => createPasskeyEntry(f, _draft()), removeUnsavedPasskeyEntry),
          throwsA(isA<PasskeyError>().having((e) => e.code, 'code', PasskeyErrorCodes.storageFailed)),
        );

        expect(findPasskeys(file, 'example.com'), isEmpty);
        expect(file.body.rootGroup.getAllEntries(enterRecycleBin: true), isEmpty);
        expect(file.body.deletedObjects.length, tombstonesBefore);
        expect(port.durableSaves, 0);
      },
    );

    test('a busy vault fails with PASSKEY_STORAGE_FAILED and nothing is created', () async {
      final file = _newVault();
      final port = FakeKprpcVaultPort(openFile: file)..vaultBusy = true;
      var ran = false;

      await expectLater(
        port.applyChangeDurably<void>((f) => ran = true, (f, _) {}),
        throwsA(isA<PasskeyError>().having((e) => e.code, 'code', PasskeyErrorCodes.storageFailed)),
      );
      expect(ran, isFalse);
    });

    test('a locked vault fails with PASSKEY_DB_LOCKED and asks for no unlock', () async {
      final port = FakeKprpcVaultPort(openFile: null);

      await expectLater(
        port.applyChangeDurably<void>((f) {}, (f, _) {}),
        throwsA(isA<PasskeyError>().having((e) => e.code, 'code', PasskeyErrorCodes.dbLocked)),
      );
      expect(port.unlockRequests, 0);
      expect(port.focusRequests, 0);
    });

    test('a change that throws is not saved, and its exception is passed on', () async {
      final file = _newVault();
      final port = FakeKprpcVaultPort(openFile: file);
      await expectLater(
        port.applyChangeDurably<void>((f) => throw const PasskeyError(PasskeyErrorCodes.excluded, 'x'), (f, _) {}),
        throwsA(isA<PasskeyError>().having((e) => e.code, 'code', PasskeyErrorCodes.excluded)),
      );
      expect(port.durableSaves, 0);
    });

    test('the create checks exclusion and uniqueness inside the write, against the vault as it is then', () async {
      final file = _newVault();
      final port = FakeKprpcVaultPort(openFile: file);
      final first = _draft(credentialId: Uint8List.fromList(List<int>.filled(32, 7)));
      await port.applyChangeDurably<String>((f) => createPasskeyEntry(f, first), removeUnsavedPasskeyEntry);

      // A concurrent create with the same id, and one that excludes the first passkey, both refused inside the write
      await expectLater(
        port.applyChangeDurably<String>(
          (f) => createPasskeyEntry(f, _draft(credentialId: Uint8List.fromList(List<int>.filled(32, 7)))),
          removeUnsavedPasskeyEntry,
        ),
        throwsA(isA<PasskeyError>().having((e) => e.code, 'code', PasskeyErrorCodes.internal)),
      );
      await expectLater(
        port.applyChangeDurably<String>(
          (f) => createPasskeyEntry(f, _draft(exclude: [Uint8List.fromList(List<int>.filled(32, 7))])),
          removeUnsavedPasskeyEntry,
        ),
        throwsA(isA<PasskeyError>().having((e) => e.code, 'code', PasskeyErrorCodes.excluded)),
      );
      expect(findPasskeys(file, 'example.com'), hasLength(1));
    });

    test('canCreatePasskeys can be switched off, for the refusal the RPC layer maps later', () {
      final port = FakeKprpcVaultPort(openFile: _newVault());
      expect(port.canCreatePasskeys, isTrue);
      port.canCreatePasskeys = false;
      expect(port.canCreatePasskeys, isFalse);
    });
  });
}
