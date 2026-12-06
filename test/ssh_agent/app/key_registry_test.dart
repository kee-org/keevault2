import 'dart:convert';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/ssh_agent/app/key_registry.dart';
import 'package:keevault/ssh_agent/crypto/dart_ssh_signer.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signature.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signer.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_settings.dart';
import 'package:keevault/ssh_agent/keeagent/keevault_ssh_policy.dart';
import 'package:keevault/ssh_agent/keeagent/ssh_key_entry.dart';
import 'package:keevault/ssh_agent/keys/public_key.dart';
import 'package:keevault/ssh_agent/policy/approval.dart';

import 'ssh_agent_app_test_support.dart';

// The key registry over an in-memory vault: the scan on open, the offer order, decryption on first use, the lifetime,
// the lock, and the rescan on save. Keys come from test/ssh_agent/vectors.

final _now = DateTime.utc(2030, 1, 1);
final _data = Uint8List.fromList(utf8.encode('payload to sign'));

/// The vault most tests use. Its entries are the ones the expectations below name.
KdbxFile _sampleVault() {
  final file = memoryVault();
  final root = file.body.rootGroup;
  final work = KdbxGroup.create(ctx: file.ctx, parent: root, name: 'Work');
  root.addGroup(work);
  final ssh = KdbxGroup.create(ctx: file.ctx, parent: work, name: 'SSH');
  work.addGroup(ssh);

  addKeyEntry(file, title: 'ed25519 plain', keyFile: 'id_ed25519', keyBytes: vectorBytes('openssh/ed25519-256_plain'));
  addKeyEntry(
    file,
    title: 'ecdsa-384 lifetime',
    keyFile: 'id_ecdsa384',
    keyBytes: vectorBytes('openssh/ecdsa-384_plain'),
    settings: keySettings('id_ecdsa384', lifetime: true, lifetimeSeconds: 60),
    order: 1,
  );
  addKeyEntry(
    file,
    title: 'ecdsa-256 encrypted',
    keyFile: 'id_ecdsa256',
    keyBytes: vectorBytes('openssh/ecdsa-256_aes256-ctr'),
    passphrase: testPassphrase,
    order: 2,
  );
  addKeyEntry(
    file,
    title: 'ecdsa-256 wrong passphrase',
    keyFile: 'id_ecdsa256',
    keyBytes: vectorBytes('openssh/ecdsa-256_aes256-ctr'),
    passphrase: 'wrong horse',
    order: 3,
  );
  addKeyEntry(
    file,
    title: 'ecdsa-256 no passphrase',
    keyFile: 'id_ecdsa256',
    keyBytes: vectorBytes('openssh/ecdsa-256_aes256-ctr'),
    order: 4,
  );
  addKeyEntry(
    file,
    title: 'rsa-2048 with pub',
    keyFile: 'id_rsa',
    keyBytes: vectorBytes('openssh/rsa-2048_aes256-ctr'),
    publicKeyFile: vectorBytes('openssh/rsa-2048_aes256-ctr.pub'),
    passphrase: testPassphrase,
    order: 5,
  );
  addKeyEntry(
    file,
    title: 'ed25519 with cert',
    keyFile: 'id_ed25519_cert',
    keyBytes: vectorBytes('openssh/ed25519-256_plain'),
    publicKeyFile: vectorBytes('openssh/ed25519-256_plain-cert.pub'),
    certificate: true,
    order: 6,
  );
  addKeyEntry(
    file,
    title: 'pem encrypted without pub',
    keyFile: 'id_pem',
    keyBytes: vectorBytes('pem/rsa-4096_encrypted.pem'),
    passphrase: testPassphrase,
    order: 7,
  );
  addKeyEntry(
    file,
    title: 'ecdsa-521 not added',
    keyFile: 'id_ecdsa521',
    keyBytes: vectorBytes('openssh/ecdsa-521_plain'),
    settings: keySettings('id_ecdsa521', addAtOpen: false),
    order: 8,
  );
  addKeyEntry(
    file,
    title: 'ecdsa-256 in group',
    keyFile: 'id_group',
    keyBytes: vectorBytes('openssh/ecdsa-256_plain'),
    parent: ssh,
    order: 9,
  );

  // Not listed at all: in the recycle bin, expired, and not allowed to be used.
  addKeyEntry(
    file,
    title: 'recycled',
    keyFile: 'id_recycled',
    keyBytes: vectorBytes('openssh/rsa-2048_plain'),
    parent: file.getRecycleBinOrCreate(),
  );
  final expired = addKeyEntry(
    file,
    title: 'expired',
    keyFile: 'id_expired',
    keyBytes: vectorBytes('openssh/rsa-3072_plain'),
  );
  expired.times.expires.set(true);
  expired.times.expiryTime.set(DateTime.utc(2029, 6, 1));
  addKeyEntry(
    file,
    title: 'not allowed',
    keyFile: 'id_denied',
    keyBytes: vectorBytes('openssh/ed25519-256_aes256-gcm'),
    settings: keySettings('id_denied', allowed: false),
  );
  return file;
}

/// Deletes [entry] from [file], as the app does for an entry that is gone.
void _deleteEntry(KdbxFile file, KdbxEntry entry) => file.delete(entry);

KdbxEntry _entryTitled(KdbxFile file, String title) => file.body.rootGroup
    .getAllEntries(enterRecycleBin: true)
    .values
    .firstWhere((e) => e.getString(KdbxKeyCommon.TITLE)?.getText() == title);

/// Expects [future] to fail with a [SshKeyRegistryException] of [reason], whose text holds no passphrase.
Future<void> expectRegistryError(Future<Object?> future, SshKeyRegistryReason reason) async {
  Object? error;
  try {
    await future;
  } on Object catch (e) {
    error = e;
  }
  expect(error, isA<SshKeyRegistryException>());
  final typed = error as SshKeyRegistryException;
  expect(typed.reason, reason);
  expect(typed.toString(), isNot(contains(testPassphrase)));
}

void main() {
  late KdbxFile file;
  late FakeSshAgentVaultPort port;
  late DartSshSigner signer;
  late SshKeyRegistry registry;
  final created = <SshKeyRegistry>[];

  setUp(() {
    file = _sampleVault();
    signer = DartSshSigner();
  });

  tearDown(() {
    // A registry with a lifetime timer must be disposed, or the test runner reports a pending timer.
    for (final r in created) {
      r.dispose();
    }
    created.clear();
    port.dispose();
  });

  /// A registry over [file], started with the vault open or locked. Disposed after the test.
  SshKeyRegistry makeRegistry({bool open = true}) {
    port = FakeSshAgentVaultPort(file, open: open);
    registry = SshKeyRegistry(port: port, signer: signer, clock: Clock.fixed(_now));
    created.add(registry);
    return registry;
  }

  SshRegisteredKey keyTitled(String title) => registry.allKeys.firstWhere((k) => k.title == title);

  group('open', () {
    test('lists the eligible keys, and offers the ones added at open, in policy order', () {
      makeRegistry();
      expect(registry.isUnlocked, isTrue);
      expect(registry.hasCachedList, isTrue);
      expect(registry.offeredKeys.map((k) => k.title), [
        'ed25519 plain',
        'ecdsa-384 lifetime',
        'ecdsa-256 encrypted',
        'ecdsa-256 wrong passphrase',
        'ecdsa-256 no passphrase',
        'rsa-2048 with pub',
        'ed25519 with cert',
        'ecdsa-256 in group',
      ]);
    });

    test('recycled, expired and not-allowed entries are not listed at all', () {
      makeRegistry();
      final titles = registry.allKeys.map((k) => k.title).toList();
      expect(titles, isNot(contains('recycled')));
      expect(titles, isNot(contains('expired')));
      expect(titles, isNot(contains('not allowed')));
    });

    test('a key added at open false is listed but not offered', () {
      makeRegistry();
      final key = keyTitled('ecdsa-521 not added');
      expect(key.offered, isFalse);
      expect(key.isOffered, isFalse);
      expect(registry.findByBlob(key.publicKey!.blob), isNull);
    });

    test('the .pub sibling gives the public key of an encrypted key without a passphrase', () {
      makeRegistry();
      final rsa = keyTitled('rsa-2048 with pub');
      expect(rsa.publicKey, isA<SshPlainPublicKey>());
      expect(rsa.fingerprint, vectorFingerprint('openssh/rsa-2048_aes256-ctr'));
      expect(rsa.problem, isNull);
    });

    test('a -cert.pub sibling is preferred, and the certificate is what is served', () {
      makeRegistry();
      final cert = keyTitled('ed25519 with cert');
      expect(cert.publicKey, isA<SshCertificate>());
      expect(cert.fingerprint, vectorFingerprint('openssh/ed25519-256_plain'), reason: 'the plain key fingerprint');
      expect(registry.findByBlob(cert.publicKey!.blob)?.title, 'ed25519 with cert');
    });

    test('an OpenSSH key with no .pub file takes its public key from the clear header, encrypted or not', () {
      makeRegistry();
      final header = keyTitled('ecdsa-256 encrypted');
      expect(header.fingerprint, vectorFingerprint('openssh/ecdsa-256_aes256-ctr'));
      expect(header.problem, isNull);
    });

    test('an encrypted key with no public key file is listed with a problem, and is not offered', () {
      makeRegistry();
      final pem = keyTitled('pem encrypted without pub');
      expect(pem.publicKey, isNull);
      expect(pem.fingerprint, isNull);
      expect(pem.problem, SshKeyProblem.publicKeyNeedsDecryption);
      expect(registry.offeredKeys.map((k) => k.title), isNot(contains('pem encrypted without pub')));
    });

    test('the group path is the groups above the entry, root excluded', () {
      makeRegistry();
      expect(keyTitled('ecdsa-256 in group').groupPath, 'Work/SSH');
      expect(keyTitled('ed25519 plain').groupPath, '');
    });

    test('a vault that is locked when the agent starts is scanned when it opens', () {
      makeRegistry(open: false);
      expect(registry.isUnlocked, isFalse);
      expect(registry.hasCachedList, isFalse);
      expect(registry.offeredKeys, isEmpty);

      port.open();
      expect(registry.hasCachedList, isTrue);
      expect(registry.offeredKeys, isNotEmpty);
    });

    test('a request for a key while the vault is locked gives a locked error', () async {
      makeRegistry(open: false);
      final key = SshRegisteredKey(
        entryUuid: 'ABCDEF',
        title: 'not listed',
        groupPath: '',
        publicKey: null,
        fingerprint: null,
        comment: '',
        offered: true,
        withdrawn: false,
        problem: null,
        settings: const KeeAgentSettings(),
        policy: const KeeVaultSshPolicy(),
        keeAgentConfirm: false,
        destinationConstraints: const [],
      );
      await expectRegistryError(registry.handleFor(key), SshKeyRegistryReason.locked);
    });
  });

  group('handleFor', () {
    test('decrypts the key on first use, and the signature verifies with the listed public key', () async {
      makeRegistry();
      for (final title in ['ed25519 plain', 'ecdsa-256 encrypted', 'rsa-2048 with pub']) {
        final key = keyTitled(title);
        final handle = await registry.handleFor(key);
        final signature = await signer.sign(handle, _data, flags: sshSignFlagRsaSha512);
        expect(await verifySshSignature(key.publicKey!.blob, _data, signature), isTrue, reason: title);
      }
    });

    test('the same handle is returned until the vault locks', () async {
      makeRegistry();
      final key = keyTitled('ed25519 plain');
      final first = await registry.handleFor(key);
      expect(await registry.handleFor(key), first);
    });

    test('a wrong passphrase is a typed error that never shows the passphrase', () async {
      makeRegistry();
      await expectRegistryError(
        registry.handleFor(keyTitled('ecdsa-256 wrong passphrase')),
        SshKeyRegistryReason.wrongPassphrase,
      );
    });

    test('an encrypted key with no passphrase is a typed error', () async {
      makeRegistry();
      await expectRegistryError(
        registry.handleFor(keyTitled('ecdsa-256 no passphrase')),
        SshKeyRegistryReason.needsPassphrase,
      );
    });

    test('the passphrase is resolved with the placeholder resolver, as KeeAgent does', () async {
      final vault = memoryVault();
      addKeyEntry(
        vault,
        title: 'source',
        keyFile: 'id_source',
        keyBytes: vectorBytes('openssh/ecdsa-256_aes256-ctr'),
        passphrase: testPassphrase,
      );
      addKeyEntry(
        vault,
        title: 'referring',
        keyFile: 'id_referring',
        keyBytes: vectorBytes('openssh/ecdsa-256_aes256-ctr'),
        passphrase: '{REF:P@T:source}',
        order: 1,
      );
      file = vault;
      makeRegistry();
      final handle = await registry.handleFor(keyTitled('referring'));
      final signature = await signer.sign(handle, _data);
      expect(await verifySshSignature(keyTitled('referring').publicKey!.blob, _data, signature), isTrue);
    });

    test('a key with no public key file is listed once it has been decrypted', () async {
      makeRegistry();
      expect(keyTitled('pem encrypted without pub').problem, SshKeyProblem.publicKeyNeedsDecryption);

      await registry.handleFor(keyTitled('pem encrypted without pub'));

      final learned = keyTitled('pem encrypted without pub');
      expect(learned.problem, isNull);
      expect(learned.fingerprint, vectorFingerprint('pem/rsa-4096_encrypted.pem'));
      expect(registry.offeredKeys.map((k) => k.title), contains('pem encrypted without pub'));
    });

    test('a key whose entry is gone is a typed error', () async {
      makeRegistry();
      final key = keyTitled('ed25519 plain');
      _deleteEntry(file, _entryTitled(file, 'ed25519 plain'));
      port.save();
      await expectRegistryError(registry.handleFor(key), SshKeyRegistryReason.entryGone);
    });

    test('findByBlob matches only offered keys, by the blob that is served', () {
      makeRegistry();
      final ed = keyTitled('ed25519 plain');
      expect(registry.findByBlob(ed.publicKey!.blob)?.title, 'ed25519 plain');
      expect(registry.findByBlob(Uint8List(4)), isNull);
    });
  });

  group('lifetime', () {
    test('a key with a lifetime constraint is withdrawn 60 s after the vault opens', () {
      fakeAsync((async) {
        port = FakeSshAgentVaultPort(file);
        final r = SshKeyRegistry(port: port, signer: signer, clock: Clock.fixed(_now));
        expect(r.offeredKeys.map((k) => k.title), contains('ecdsa-384 lifetime'));

        async.elapse(const Duration(seconds: 59));
        expect(r.offeredKeys.map((k) => k.title), contains('ecdsa-384 lifetime'));

        async.elapse(const Duration(seconds: 1));
        expect(r.offeredKeys.map((k) => k.title), isNot(contains('ecdsa-384 lifetime')));
        expect(r.allKeys.firstWhere((k) => k.title == 'ecdsa-384 lifetime').withdrawn, isTrue);
        expect(r.offeredKeys.map((k) => k.title), contains('ed25519 plain'), reason: 'no lifetime, no change');
        r.dispose();
      });
    });

    test('a withdrawn key releases its handle and cannot be signed with', () async {
      final vault = memoryVault();
      addKeyEntry(
        vault,
        title: 'short lived',
        keyFile: 'id_short',
        keyBytes: vectorBytes('openssh/ed25519-256_plain'),
        settings: keySettings('id_short', lifetime: true, lifetimeSeconds: 1),
      );
      file = vault;
      makeRegistry();
      final key = keyTitled('short lived');
      final handle = await registry.handleFor(key);

      await Future<void>.delayed(const Duration(milliseconds: 1200));
      expect(registry.offeredKeys, isEmpty);
      await expectRegistryError(registry.handleFor(key), SshKeyRegistryReason.withdrawn);
      await expectLater(signer.sign(handle, _data), throwsA(isA<SshSignException>()));
    });
  });

  group('closed', () {
    test('releases every handle, keeps the public list, and clears the approvals', () async {
      makeRegistry();
      final ed = await registry.handleFor(keyTitled('ed25519 plain'));
      final ecdsa = await registry.handleFor(keyTitled('ecdsa-256 encrypted'));
      registry.approvals.remember(
        ApprovalCacheKey(
          entryUuid: keyTitled('ed25519 plain').entryUuid,
          keyFingerprint: keyTitled('ed25519 plain').fingerprint!,
          peerIdentity: 'peer',
          scope: const ApprovalScopeLocal('host'),
          payloadKind: 'userauth',
        ),
      );
      expect(registry.approvals.length, 1);

      port.close();

      expect(registry.isUnlocked, isFalse);
      expect(registry.hasCachedList, isTrue);
      expect(registry.approvals.length, 0);
      expect(registry.offeredKeys.map((k) => k.title), contains('ed25519 plain'), reason: 'the list is kept');
      await expectLater(signer.sign(ed, _data), throwsA(isA<SshSignException>()));
      await expectLater(signer.sign(ecdsa, _data), throwsA(isA<SshSignException>()));
      await expectRegistryError(registry.handleFor(keyTitled('ed25519 plain')), SshKeyRegistryReason.locked);
    });

    test('a key used after the vault is unlocked again is decrypted again', () async {
      makeRegistry();
      final first = await registry.handleFor(keyTitled('ed25519 plain'));
      port.close();
      port.open();
      final second = await registry.handleFor(keyTitled('ed25519 plain'));
      expect(second, isNot(first));
      await expectLater(signer.sign(first, _data), throwsA(isA<SshSignException>()));
      final signature = await signer.sign(second, _data);
      expect(await verifySshSignature(keyTitled('ed25519 plain').publicKey!.blob, _data, signature), isTrue);
    });

    test('a decryption that is still running when the vault locks does not keep its handle', () async {
      makeRegistry();
      final pending = registry.handleFor(keyTitled('ecdsa-256 encrypted'));
      port.close();
      await expectRegistryError(pending, SshKeyRegistryReason.locked);
      expect(registry.allKeys.map((k) => k.title), contains('ecdsa-256 encrypted'));
    });
  });

  group('saved', () {
    test('a key edited on another device is released, and the new key is listed', () async {
      makeRegistry();
      final oldBlob = keyTitled('ed25519 plain').publicKey!.blob;
      final oldHandle = await registry.handleFor(keyTitled('ed25519 plain'));

      // The other device replaces the key attachment of the entry.
      SshKeyEntryWriter.setKeyAttachment(
        _entryTitled(file, 'ed25519 plain'),
        'id_ed25519',
        vectorBytes('openssh/ecdsa-256_plain'),
      );
      port.save();

      await expectLater(signer.sign(oldHandle, _data), throwsA(isA<SshSignException>()));
      final listed = keyTitled('ed25519 plain');
      expect(listed.fingerprint, vectorFingerprint('openssh/ecdsa-256_plain'));
      expect(registry.findByBlob(oldBlob), isNull);
      expect(registry.findByBlob(listed.publicKey!.blob)?.title, 'ed25519 plain');
    });

    test('a changed passphrase releases that handle, and an unchanged key keeps its handle', () async {
      makeRegistry();
      final changed = await registry.handleFor(keyTitled('ecdsa-256 encrypted'));
      final untouched = await registry.handleFor(keyTitled('ed25519 plain'));

      _entryTitled(
        file,
        'ecdsa-256 encrypted',
      ).setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('changed horse'));
      port.save();

      await expectLater(signer.sign(changed, _data), throwsA(isA<SshSignException>()));
      expect(await registry.handleFor(keyTitled('ed25519 plain')), untouched);
      expect(await signer.sign(untouched, _data), isNotEmpty);
    });

    test('an entry that is deleted is released and no longer listed', () async {
      makeRegistry();
      final handle = await registry.handleFor(keyTitled('ed25519 plain'));
      _deleteEntry(file, _entryTitled(file, 'ed25519 plain'));
      port.save();
      await expectLater(signer.sign(handle, _data), throwsA(isA<SshSignException>()));
      expect(registry.allKeys.map((k) => k.title), isNot(contains('ed25519 plain')));
    });

    test('a save while locked does nothing', () {
      makeRegistry(open: false);
      port.save();
      expect(registry.hasCachedList, isFalse);
    });
  });

  test('dispose releases every handle and stops following the port', () async {
    makeRegistry();
    final handle = await registry.handleFor(keyTitled('ed25519 plain'));
    registry.dispose();
    await expectLater(signer.sign(handle, _data), throwsA(isA<SshSignException>()));
    port.close();
    expect(registry.isUnlocked, isTrue, reason: 'the registry no longer reacts to the port');
  });
}
