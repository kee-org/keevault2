import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_database_settings.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_settings.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_text_encoding.dart';
import 'package:keevault/ssh_agent/keeagent/keevault_ssh_policy.dart';
import 'package:keevault/ssh_agent/keeagent/ssh_key_entry.dart';

final _now = DateTime.utc(2030, 1, 1);
final _keyBytes = Uint8List.fromList(List.generate(40, (i) => i + 1));
final _pubBytes = Uint8List.fromList('ssh-ed25519 AAAA test'.codeUnits);
final _certBytes = Uint8List.fromList('ssh-ed25519-cert-v01@openssh.com AAAA'.codeUnits);

KdbxFile _file() => KdbxFormat().create(
  Credentials(ProtectedValue.fromString('pw')),
  'ssh key entry test',
  header: KdbxHeader.createV3(),
);

KdbxEntry _entry(KdbxFile file, {KdbxGroup? parent}) {
  final entry = KdbxEntry.create(file, parent ?? file.body.rootGroup);
  (parent ?? file.body.rootGroup).addEntry(entry);
  return entry;
}

/// An entry with the settings written by the writer under test, so that these tests use the real writer.
KdbxEntry _keyEntry(
  KdbxFile file, {
  KeeAgentSettings settings = const KeeAgentSettings(
    allowUseOfSshKey: true,
    location: KeeAgentLocation(selectedType: KeeAgentLocationType.attachment, attachmentName: 'id_ed25519'),
  ),
  KdbxGroup? parent,
}) {
  final entry = _entry(file, parent: parent);
  SshKeyEntryWriter.setSettings(entry, settings);
  return entry;
}

void main() {
  group('SshKeyEntryInfo.read status', () {
    test('an entry with no settings attachment is not an SSH key entry', () {
      final info = SshKeyEntryInfo.read(_entry(_file()), now: _now);
      expect(info.status, SshKeyEntryStatus.noKeeAgentSettings);
      expect(info.isEligible, isFalse);
      expect(info.settings, isNull);
      expect(info.keyBytes, isNull);
    });

    test('unreadable settings are invalid', () {
      final file = _file();
      final entry = _entry(file);
      entry.createBinary(isProtected: false, name: keeAgentSettingsAttachmentName, bytes: Uint8List.fromList([1, 2]));
      expect(SshKeyEntryInfo.read(entry, now: _now).status, SshKeyEntryStatus.invalidSettings);
    });

    test('AllowUseOfSshKey false is not allowed', () {
      final file = _file();
      final entry = _keyEntry(file, settings: const KeeAgentSettings(allowUseOfSshKey: false));
      entry.createBinary(isProtected: true, name: 'id_ed25519', bytes: _keyBytes);
      expect(SshKeyEntryInfo.read(entry, now: _now).status, SshKeyEntryStatus.notAllowed);
    });

    test('an entry in the recycle bin is not offered', () {
      final file = _file();
      final bin = file.getRecycleBinOrCreate();
      final entry = _keyEntry(file, parent: bin);
      entry.createBinary(isProtected: true, name: 'id_ed25519', bytes: _keyBytes);
      final info = SshKeyEntryInfo.read(entry, recycleBin: bin, now: _now);
      expect(info.status, SshKeyEntryStatus.inRecycleBin);
    });

    test('an expired entry is not offered unless AllowAutoLoadExpiredEntryKey is set', () {
      final file = _file();
      final entry = _keyEntry(file);
      entry.createBinary(isProtected: true, name: 'id_ed25519', bytes: _keyBytes);
      entry.times.expires.set(true);
      entry.times.expiryTime.set(DateTime.utc(2029, 6, 1));

      expect(SshKeyEntryInfo.read(entry, now: _now).status, SshKeyEntryStatus.expired);
      expect(
        SshKeyEntryInfo.read(
          entry,
          now: _now,
          dbSettings: const KeeAgentDatabaseSettings(allowAutoLoadExpiredEntryKey: true),
        ).status,
        SshKeyEntryStatus.eligible,
      );
    });

    test('an entry that expires in the future is not expired', () {
      final file = _file();
      final entry = _keyEntry(file);
      entry.createBinary(isProtected: true, name: 'id_ed25519', bytes: _keyBytes);
      entry.times.expires.set(true);
      entry.times.expiryTime.set(DateTime.utc(2031, 1, 1));
      expect(SshKeyEntryInfo.read(entry, now: _now).status, SshKeyEntryStatus.eligible);
    });

    test('a file location is reported, not read', () {
      final file = _file();
      final entry = _keyEntry(
        file,
        settings: const KeeAgentSettings(
          allowUseOfSshKey: true,
          location: KeeAgentLocation(selectedType: KeeAgentLocationType.file, fileName: '~/.ssh/id'),
        ),
      );
      final info = SshKeyEntryInfo.read(entry, now: _now);
      expect(info.status, SshKeyEntryStatus.fileLocation);
      expect(info.keyBytes, isNull);
    });

    test('a location that is not set', () {
      final file = _file();
      final entry = _keyEntry(file, settings: const KeeAgentSettings(allowUseOfSshKey: true));
      expect(SshKeyEntryInfo.read(entry, now: _now).status, SshKeyEntryStatus.noLocation);
    });

    test('an attachment location with no attachment, or no name', () {
      final file = _file();
      final missing = _keyEntry(file);
      expect(SshKeyEntryInfo.read(missing, now: _now).status, SshKeyEntryStatus.noKeyAttachment);

      final unnamed = _keyEntry(
        file,
        settings: const KeeAgentSettings(
          allowUseOfSshKey: true,
          location: KeeAgentLocation(selectedType: KeeAgentLocationType.attachment),
        ),
      );
      expect(SshKeyEntryInfo.read(unnamed, now: _now).status, SshKeyEntryStatus.noKeyAttachment);
    });

    test('an eligible entry returns the raw key bytes', () {
      final file = _file();
      final entry = _keyEntry(file);
      entry.createBinary(isProtected: true, name: 'id_ed25519', bytes: _keyBytes);
      final info = SshKeyEntryInfo.read(entry, now: _now);
      expect(info.isEligible, isTrue);
      expect(info.keyAttachmentName, 'id_ed25519');
      expect(info.keyBytes, _keyBytes);
      expect(info.settings?.allowUseOfSshKey, isTrue);
    });
  });

  group('public key lookup order', () {
    test('a certificate sibling wins over a .pub sibling', () {
      final file = _file();
      final entry = _keyEntry(file);
      entry.createBinary(isProtected: true, name: 'id_ed25519', bytes: _keyBytes);
      entry.createBinary(isProtected: false, name: 'id_ed25519.pub', bytes: _pubBytes);
      entry.createBinary(isProtected: false, name: 'id_ed25519-cert.pub', bytes: _certBytes);

      final info = SshKeyEntryInfo.read(entry, now: _now);
      expect(info.publicKeySource, SshPublicKeySource.certificateFile);
      expect(info.publicKeyBytes, _certBytes);
    });

    test('a .pub sibling is used when there is no certificate', () {
      final file = _file();
      final entry = _keyEntry(file);
      entry.createBinary(isProtected: true, name: 'id_ed25519', bytes: _keyBytes);
      entry.createBinary(isProtected: false, name: 'id_ed25519.pub', bytes: _pubBytes);

      final info = SshKeyEntryInfo.read(entry, now: _now);
      expect(info.publicKeySource, SshPublicKeySource.publicKeyFile);
      expect(info.publicKeyBytes, _pubBytes);
    });

    test('with neither sibling the key is embedded in the private key', () {
      final file = _file();
      final entry = _keyEntry(file);
      entry.createBinary(isProtected: true, name: 'id_ed25519', bytes: _keyBytes);

      final info = SshKeyEntryInfo.read(entry, now: _now);
      expect(info.publicKeySource, SshPublicKeySource.embeddedInPrivateKey);
      expect(info.publicKeyBytes, isNull);
    });
  });

  group('passphrase and policy', () {
    test('the passphrase is the Password field, as a ProtectedValue, and empty gives null', () {
      final file = _file();
      final entry = _keyEntry(file);
      entry.createBinary(isProtected: true, name: 'id_ed25519', bytes: _keyBytes);

      final info = SshKeyEntryInfo.read(entry, now: _now);
      expect(info.readPassphrase(), isNull);

      entry.setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('correct horse'));
      final again = SshKeyEntryInfo.read(entry, now: _now);
      expect(again.readPassphrase()?.getText(), 'correct horse');
    });

    test('a stored policy is read, and the defaults apply when there is none', () {
      final file = _file();
      final entry = _keyEntry(file);
      entry.createBinary(isProtected: true, name: 'id_ed25519', bytes: _keyBytes);
      expect(SshKeyEntryInfo.read(entry, now: _now).policy, KeeVaultSshPolicy.defaults);

      const policy = KeeVaultSshPolicy(approval: SshApprovalMode.ask, hosts: ['h']);
      SshKeyEntryWriter.setPolicy(entry, policy);
      final info = SshKeyEntryInfo.read(entry, now: _now);
      expect(info.policy, policy);
      expect(info.policyMalformed, isFalse);
    });

    test('a malformed stored policy gives the defaults and the flag', () {
      final file = _file();
      final entry = _keyEntry(file);
      entry.setCustomData(KeeVaultSshPolicy.customDataKey, '{oops');
      final info = SshKeyEntryInfo.read(entry, now: _now);
      expect(info.policy, KeeVaultSshPolicy.defaults);
      expect(info.policyMalformed, isTrue);
    });
  });

  test('reading never writes the entry', () {
    final file = _file();
    final entry = _keyEntry(file);
    entry.createBinary(isProtected: true, name: 'id_ed25519', bytes: _keyBytes);
    entry.createBinary(isProtected: false, name: 'id_ed25519.pub', bytes: _pubBytes);
    final binaries = entry.binaryEntries.length;
    expect(entry.getCustomData(KeeVaultSshPolicy.customDataKey), isNull);
    final modified = entry.times.lastModificationTime.get();

    SshKeyEntryInfo.read(entry, now: _now);

    expect(entry.binaryEntries.length, binaries);
    expect(entry.getCustomData(KeeVaultSshPolicy.customDataKey), isNull);
    expect(entry.times.lastModificationTime.get(), modified);
  });

  group('SshKeyEntryWriter', () {
    test('setSettings stores UTF-16LE, unprotected, and writes nothing the second time', () {
      final file = _file();
      final entry = _entry(file);
      const settings = KeeAgentSettings(allowUseOfSshKey: true);

      expect(SshKeyEntryWriter.setSettings(entry, settings), isTrue);
      final stored = entry.getBinary(KdbxKey(keeAgentSettingsAttachmentName))!;
      expect(stored.isProtected, isFalse);
      expect(stored.value.sublist(0, 2), [0x3C, 0x00]);
      expect(KeeAgentSettings.fromBytes(stored.value), settings);

      expect(SshKeyEntryWriter.setSettings(entry, settings), isFalse);
      expect(entry.binaryEntries.where((e) => e.key.key == keeAgentSettingsAttachmentName), hasLength(1));
    });

    test('setSettings keeps the protection flag of an existing attachment', () {
      final file = _file();
      final entry = _entry(file);
      entry.createBinary(
        isProtected: true,
        name: keeAgentSettingsAttachmentName,
        bytes: KeeAgentTextEncoding.encodeUtf16LeNoBom('<EntrySettings/>'),
      );
      SshKeyEntryWriter.setSettings(entry, const KeeAgentSettings(allowUseOfSshKey: true));
      expect(entry.getBinary(KdbxKey(keeAgentSettingsAttachmentName))!.isProtected, isTrue);
    });

    test('setSettings does not churn an entry whose settings are already equal in another encoding', () {
      final file = _file();
      final entry = _entry(file);
      final utf8 = KeeAgentSettings.fromBytes(
        Uint8List.fromList('<EntrySettings><AllowUseOfSshKey>true</AllowUseOfSshKey></EntrySettings>'.codeUnits),
      );
      entry.createBinary(isProtected: false, name: keeAgentSettingsAttachmentName, bytes: utf8.toBytes());
      final modified = entry.times.lastModificationTime.get();

      expect(SshKeyEntryWriter.setSettings(entry, utf8), isFalse);
      expect(entry.times.lastModificationTime.get(), modified);
    });

    test('setKeyAttachment is protected when new, keeps an existing flag, and skips identical bytes', () {
      final file = _file();
      final entry = _entry(file);

      expect(SshKeyEntryWriter.setKeyAttachment(entry, 'k', _keyBytes), isTrue);
      expect(entry.getBinary(KdbxKey('k'))!.isProtected, isTrue);
      expect(SshKeyEntryWriter.setKeyAttachment(entry, 'k', _keyBytes), isFalse);

      final changed = Uint8List.fromList([9, 9, 9]);
      expect(SshKeyEntryWriter.setKeyAttachment(entry, 'k', changed), isTrue);
      expect(entry.getBinary(KdbxKey('k'))!.value, changed);
      expect(entry.getBinary(KdbxKey('k'))!.isProtected, isTrue);

      entry.createBinary(isProtected: false, name: 'plain', bytes: _keyBytes);
      SshKeyEntryWriter.setKeyAttachment(entry, 'plain', changed);
      expect(entry.getBinary(KdbxKey('plain'))!.isProtected, isFalse);
    });

    test('setPolicy writes only a change, and bumps the modification time only then', () {
      final file = _file();
      final entry = _entry(file);
      final old = DateTime.utc(2000, 1, 1);
      entry.times.lastModificationTime.set(old);

      expect(SshKeyEntryWriter.setPolicy(entry, KeeVaultSshPolicy.defaults), isFalse);
      expect(entry.times.lastModificationTime.get(), old);
      expect(entry.getCustomData(KeeVaultSshPolicy.customDataKey), isNull);

      const policy = KeeVaultSshPolicy(allowForwarded: true);
      expect(SshKeyEntryWriter.setPolicy(entry, policy), isTrue);
      expect(entry.getCustomData(KeeVaultSshPolicy.customDataKey), policy.toJson());
      expect(entry.times.lastModificationTime.get()!.isAfter(old), isTrue);

      final afterChange = entry.times.lastModificationTime.get();
      expect(SshKeyEntryWriter.setPolicy(entry, policy), isFalse);
      expect(entry.times.lastModificationTime.get(), afterChange);
    });
  });
}
