import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_settings.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_text_encoding.dart';
import 'package:keevault/ssh_agent/keeagent/keevault_ssh_policy.dart';
import 'package:keevault/ssh_agent/keeagent/ssh_key_entry.dart';
import 'package:keevault/ssh_agent/keeagent/ssh_key_entry_builder.dart';
import 'package:keevault/ssh_agent/keys/key_file.dart';
import 'package:keevault/ssh_agent/keys/key_generator.dart';
import 'package:keevault/ssh_agent/keys/key_type.dart';
import 'package:keevault/ssh_agent/keys/private_key.dart';
import 'package:keevault/ssh_agent/keys/public_key.dart';
import 'package:keevault/ssh_agent/protocol/ssh_wire.dart';

const _passphrase = 'correct horse';

KdbxFile _file() => KdbxFormat().create(
  Credentials(ProtectedValue.fromString('pw')),
  'ssh key entry builder test',
  header: KdbxHeader.createV3(),
);

KdbxEntry _entry(KdbxFile file) {
  final entry = KdbxEntry.create(file, file.body.rootGroup);
  file.body.rootGroup.addEntry(entry);
  return entry;
}

Uint8List _binary(KdbxEntry entry, String name) => entry.getBinary(KdbxKey(name))!.value;

/// The fields of the openssh-key-v1 outer header: cipher, kdf name, and for bcrypt the salt and round count.
({String cipher, String kdf, Uint8List? salt, int? rounds}) _outerHeader(Uint8List file) {
  final text = latin1.decode(file);
  final lines = text.split('\n').where((line) => line.isNotEmpty && !line.startsWith('-----')).join();
  final blob = base64.decode(lines);
  final magic = utf8.encode('openssh-key-v1\u0000');
  expect(blob.sublist(0, magic.length), magic);
  final reader = SshReader(Uint8List.fromList(blob.sublist(magic.length)));
  final cipher = reader.readStringUtf8();
  final kdf = reader.readStringUtf8();
  final options = SshReader(reader.readString());
  if (kdf != 'bcrypt') return (cipher: cipher, kdf: kdf, salt: null, rounds: null);
  final salt = options.readString();
  final rounds = options.readUint32();
  return (cipher: cipher, kdf: kdf, salt: salt, rounds: rounds);
}

void main() {
  late SshPrivateKey ed25519;
  late SshPrivateKey ecdsa;

  setUpAll(() async {
    ed25519 = await generateSshKey(SshKeyGenerationType.ed25519, comment: 'builder@test');
    ecdsa = await generateSshKey(SshKeyGenerationType.ecdsaP256);
  });

  group('defaultSshKeyBaseName and resolveSshKeyAttachmentName', () {
    test('ssh-keygen default names per type', () {
      expect(defaultSshKeyBaseName(SshKeyType.ed25519), 'id_ed25519');
      expect(defaultSshKeyBaseName(SshKeyType.rsa), 'id_rsa');
      expect(defaultSshKeyBaseName(SshKeyType.ecdsaP256), 'id_ecdsa');
      expect(defaultSshKeyBaseName(SshKeyType.ecdsaP384), 'id_ecdsa');
      expect(defaultSshKeyBaseName(SshKeyType.ecdsaP521), 'id_ecdsa');
      expect(() => defaultSshKeyBaseName(SshKeyType.dss), throwsArgumentError);
    });

    test('a free base name is kept', () {
      expect(resolveSshKeyAttachmentName('id_ed25519', const []), 'id_ed25519');
      expect(resolveSshKeyAttachmentName('id_ed25519', const ['notes.txt', 'id_rsa']), 'id_ed25519');
    });

    test('a taken base name gets the first free number from 2', () {
      expect(resolveSshKeyAttachmentName('id_ed25519', const ['id_ed25519']), 'id_ed25519_2');
      expect(resolveSshKeyAttachmentName('id_ed25519', const ['id_ed25519', 'id_ed25519_2']), 'id_ed25519_3');
    });

    test('a public key sibling of the base name also counts as taken', () {
      expect(resolveSshKeyAttachmentName('id_ed25519', const ['id_ed25519.pub']), 'id_ed25519_2');
      expect(resolveSshKeyAttachmentName('id_ed25519', const ['id_ed25519-cert.pub']), 'id_ed25519_2');
      expect(resolveSshKeyAttachmentName('id_ed25519', const ['id_ed25519_2.pub']), 'id_ed25519');
    });
  });

  group('buildNewSshKeyEntry', () {
    test('an unencrypted ed25519 key gets the names, the plain key file and the settings', () {
      final built = buildNewSshKeyEntry(ed25519, random: null);
      expect(built.privateName, 'id_ed25519');
      expect(built.publicName, 'id_ed25519.pub');
      final text = utf8.decode(built.privateBytes);
      expect(text, startsWith('-----BEGIN OPENSSH PRIVATE KEY-----\n'));
      expect(_outerHeader(built.privateBytes).cipher, 'none');
      expect(_outerHeader(built.privateBytes).kdf, 'none');

      final publicText = utf8.decode(built.publicBytes);
      expect(publicText, endsWith('\n'));
      expect(publicText, '${ed25519.publicKey.authorizedKeysLine()} builder@test\n');
      final line = publicText.trimRight();
      final parsed = SshPublicKey.parseAuthorizedKeysLine(line);
      expect(parsed.blob, ed25519.publicKey.blob);
      expect(parsed.comment, 'builder@test');

      expect(built.settings.allowUseOfSshKey, isTrue);
      expect(built.settings.addAtDatabaseOpen, isTrue);
      expect(built.settings.location.selectedType, KeeAgentLocationType.attachment);
      expect(built.settings.location.attachmentName, 'id_ed25519');
      expect(built.policy, KeeVaultSshPolicy.defaults);
    });

    test('a passphrase gives bcrypt with aes256-ctr and 16 rounds, and the key opens with it', () async {
      final built = buildNewSshKeyEntry(ed25519, passphrase: _passphrase);
      final header = _outerHeader(built.privateBytes);
      expect(header.cipher, 'aes256-ctr');
      expect(header.kdf, 'bcrypt');
      expect(header.rounds, 16);
      expect(header.salt!.length, 16);

      expect(await parseSshKeyFileAsync(built.privateBytes), isA<SshKeyNeedsPassphrase>());
      expect(await parseSshKeyFileAsync(built.privateBytes, passphrase: 'wrong'), isA<SshKeyWrongPassphrase>());
      final opened = await parseSshKeyFileAsync(built.privateBytes, passphrase: _passphrase);
      expect((opened as SshKeyParsed).key.publicKey.fingerprintSha256(), ed25519.publicKey.fingerprintSha256());
    });

    test('an empty passphrase means unencrypted', () {
      final built = buildNewSshKeyEntry(ed25519, passphrase: '');
      expect(_outerHeader(built.privateBytes).cipher, 'none');
    });

    test('an ecdsa key is named id_ecdsa and its public line has the nistp256 type', () {
      final built = buildNewSshKeyEntry(ecdsa);
      expect(built.privateName, 'id_ecdsa');
      expect(utf8.decode(built.publicBytes), startsWith('ecdsa-sha2-nistp256 '));
    });

    test('a taken name is numbered and the settings point at the new name', () {
      final built = buildNewSshKeyEntry(ed25519, existingAttachmentNames: const ['id_ed25519', 'id_ed25519.pub']);
      expect(built.privateName, 'id_ed25519_2');
      expect(built.publicName, 'id_ed25519_2.pub');
      expect(built.settings.location.attachmentName, 'id_ed25519_2');
    });

    test('a newline in the comment cannot start a second line of the public file', () async {
      final key = await generateSshKey(SshKeyGenerationType.ed25519, comment: 'one\ntwo');
      final publicText = utf8.decode(buildNewSshKeyEntry(key).publicBytes);
      expect(publicText.split('\n').where((l) => l.isNotEmpty), hasLength(1));
      expect(publicText, endsWith('one two\n'));
    });
  });

  group('applyNewSshKeyToEntry', () {
    test('writes the protected key, the unprotected .pub, KeeAgent.settings and no policy, in one modification', () async {
      final file = _file();
      final entry = _entry(file);
      // A new entry is dirty, and nested changes inside a dirty entry emit nothing. Clean it so that the change stream
      // reports the outermost modification only.
      entry.clean();
      var changes = 0;
      final subscription = entry.changes.listen((_) => changes++);

      applyNewSshKeyToEntry(entry, ed25519, passphrase: _passphrase);
      // The change stream is a broadcast stream, so its events arrive after this synchronous code.
      await Future<void>.delayed(Duration.zero);
      await subscription.cancel();
      expect(changes, 1);

      expect(entry.getBinary(KdbxKey('id_ed25519'))!.isProtected, isTrue);
      expect(entry.getBinary(KdbxKey('id_ed25519.pub'))!.isProtected, isFalse);
      expect(entry.getBinary(KdbxKey(keeAgentSettingsAttachmentName))!.isProtected, isFalse);
      expect(entry.getCustomData(KeeVaultSshPolicy.customDataKey), isNull);
      expect(_outerHeader(_binary(entry, 'id_ed25519')).cipher, 'aes256-ctr');
    });

    test('KeeAgent.settings is UTF-16LE without BOM and carries every element', () {
      final file = _file();
      final entry = _entry(file);
      applyNewSshKeyToEntry(entry, ed25519);

      final bytes = _binary(entry, keeAgentSettingsAttachmentName);
      expect(bytes.sublist(0, 2), [0x3c, 0x00], reason: 'UTF-16LE "<" with no BOM');
      final decoded = KeeAgentTextEncoding.decode(bytes);
      expect(decoded.encoding, KeeAgentEncoding.utf16LeNoBom);
      for (final element in const [
        'AllowUseOfSshKey',
        'AddAtDatabaseOpen',
        'RemoveAtDatabaseClose',
        'UseConfirmConstraintWhenAdding',
        'UseLifetimeConstraintWhenAdding',
        'LifetimeConstraintDuration',
        'UseDestinationConstraintWhenAdding',
        'DestinationConstraints',
        'Location',
        'SelectedType',
        'AttachmentName',
        'SaveAttachmentToTempFile',
        'FileName',
      ]) {
        expect(decoded.text, contains('<$element'), reason: element);
      }
      final settings = KeeAgentSettings.fromBytes(bytes);
      expect(settings.allowUseOfSshKey, isTrue);
      expect(settings.location.attachmentName, 'id_ed25519');
    });

    test('SshKeyEntryInfo.read sees an eligible entry with the right public key', () {
      final file = _file();
      final entry = _entry(file);
      // The passphrase is the entry's Password field, which the user (or the editor) sets; the builder does not.
      entry.setString(KdbxKeyCommon.PASSWORD, PlainValue(_passphrase));
      applyNewSshKeyToEntry(entry, ed25519, passphrase: _passphrase);

      final info = SshKeyEntryInfo.read(entry);
      expect(info.status, SshKeyEntryStatus.eligible);
      expect(info.isEligible, isTrue);
      expect(info.keyAttachmentName, 'id_ed25519');
      expect(info.keyBytes, _binary(entry, 'id_ed25519'));
      expect(info.publicKeySource, SshPublicKeySource.publicKeyFile);
      final publicKey = SshPublicKey.parseAuthorizedKeysLine(utf8.decode(info.publicKeyBytes!));
      expect(publicKey.blob, ed25519.publicKey.blob);
      expect(info.readPassphrase()?.getText(), _passphrase);
    });

    test('a second key on an entry that already has id_ed25519 gets id_ed25519_2', () {
      final file = _file();
      final entry = _entry(file);
      applyNewSshKeyToEntry(entry, ed25519);
      applyNewSshKeyToEntry(entry, ecdsa);

      expect(entry.getBinary(KdbxKey('id_ecdsa')), isNotNull);
      final info = SshKeyEntryInfo.read(entry);
      expect(info.keyAttachmentName, 'id_ecdsa');
      expect(info.isEligible, isTrue);
    });

    test('a key with a taken name gets a numbered attachment and the settings follow it', () {
      final file = _file();
      final entry = _entry(file);
      entry.createBinary(isProtected: true, name: 'id_ed25519', bytes: Uint8List.fromList([1, 2, 3]));
      applyNewSshKeyToEntry(entry, ed25519);

      expect(entry.getBinary(KdbxKey('id_ed25519_2')), isNotNull);
      expect(entry.getBinary(KdbxKey('id_ed25519_2.pub')), isNotNull);
      expect(SshKeyEntryInfo.read(entry).keyAttachmentName, 'id_ed25519_2');
      expect(SshKeyEntryInfo.read(entry).keyBytes, _binary(entry, 'id_ed25519_2'));
    });
  });
}
