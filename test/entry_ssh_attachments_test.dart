import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/model/entry.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_settings.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_text_encoding.dart';
import 'package:keevault/ssh_agent/keeagent/keevault_ssh_policy.dart';
import 'package:keevault/ssh_agent/keeagent/ssh_key_entry.dart';
import 'package:keevault/widgets/ssh_agent/entry_ssh_key_info.dart';

KdbxFile _file() => KdbxFormat().create(
  Credentials(ProtectedValue.fromString('pw')),
  'entry model test',
  header: KdbxHeader.createV3(),
);

KdbxEntry _entry(KdbxFile file, {String title = 'Example'}) {
  final entry = KdbxEntry.create(file, file.body.rootGroup);
  entry.setString(KdbxKeyCommon.TITLE, PlainValue(title));
  entry.setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('passphrase'));
  file.body.rootGroup.addEntry(entry);
  return entry;
}

Uint8List _fixture(String name) => File('test/ssh_agent/fixtures/keeagent/$name').readAsBytesSync();

Uint8List _vector(String name) => File('test/ssh_agent/vectors/openssh/$name').readAsBytesSync();

/// Opens [entry] for editing, changes its title, and commits it.
void _editTitleAndCommit(KdbxEntry entry, {String title = 'Renamed'}) {
  final cubit = EntryCubit()..startEditing(entry);
  cubit.updateField(KdbxKeyCommon.TITLE, null, value: PlainValue(title));
  cubit.endEditing(entry);
}

void main() {
  group('attachment protection on commit', () {
    test('an existing protected attachment stays protected and is not recreated', () {
      final file = _file();
      final entry = _entry(file);
      entry.createBinary(isProtected: true, name: 'id_ed25519', bytes: Uint8List.fromList([1, 2, 3]));
      final before = entry.getBinary(KdbxKey('id_ed25519'))!;

      _editTitleAndCommit(entry);

      final after = entry.getBinary(KdbxKey('id_ed25519'))!;
      expect(after.isProtected, isTrue);
      expect(identical(after, before), isTrue);
    });

    test('an existing unprotected attachment stays unprotected', () {
      final file = _file();
      final entry = _entry(file);
      entry.createBinary(isProtected: false, name: 'notes.txt', bytes: Uint8List.fromList([4, 5]));

      _editTitleAndCommit(entry);

      expect(entry.getBinary(KdbxKey('notes.txt'))!.isProtected, isFalse);
    });

    test('a new attachment added in the editor is unprotected by default', () {
      final file = _file();
      final entry = _entry(file);
      final cubit = EntryCubit()..startEditing(entry);
      cubit.attachFile(fileName: 'notes.txt', bytes: Uint8List.fromList([6]));
      cubit.endEditing(entry);

      expect(entry.getBinary(KdbxKey('notes.txt'))!.isProtected, isFalse);
    });

    test('a key file attached through the SSH section is protected, under the name it was given', () {
      final file = _file();
      final entry = _entry(file);
      final cubit = EntryCubit()..startEditing(entry);
      final key = cubit.attachFile(fileName: 'id_ed25519', bytes: _vector('ed25519-256_plain'), isProtected: true);
      expect(key.key, 'id_ed25519');
      cubit.endEditing(entry);

      final stored = entry.getBinary(KdbxKey('id_ed25519'))!;
      expect(stored.isProtected, isTrue);
      expect(stored.value, _vector('ed25519-256_plain'));
    });

    test('a protected attachment that is removed in the editor is removed on commit', () {
      final file = _file();
      final entry = _entry(file);
      entry.createBinary(isProtected: true, name: 'id_ed25519', bytes: Uint8List.fromList([1]));
      final cubit = EntryCubit()..startEditing(entry);
      cubit.removeFile(key: KdbxKey('id_ed25519'));
      cubit.endEditing(entry);

      expect(entry.getBinary(KdbxKey('id_ed25519')), isNull);
    });
  });

  group('SSH section writes on commit (D2)', () {
    const enabled = KeeAgentSettings(
      allowUseOfSshKey: true,
      location: KeeAgentLocation(selectedType: KeeAgentLocationType.attachment, attachmentName: 'id_ed25519'),
    );

    test('enabling a key writes UTF-16LE settings with every element', () {
      final file = _file();
      final entry = _entry(file);
      entry.createBinary(isProtected: true, name: 'id_ed25519', bytes: _vector('ed25519-256_plain'));
      final cubit = EntryCubit()..startEditing(entry);
      cubit.setSshSettings(keeAgentSettingsForAttachment('id_ed25519'));
      cubit.endEditing(entry);

      final stored = entry.getBinary(KdbxKey(keeAgentSettingsAttachmentName))!.value;
      // UTF-16LE with no BOM: '<' followed by a zero byte
      expect(stored[0], 0x3C);
      expect(stored[1], 0x00);
      final text = KeeAgentTextEncoding.decode(stored).text;
      for (final element in [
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
      ]) {
        expect(text, contains('<$element'), reason: 'missing $element');
      }
      final read = KeeAgentSettings.fromBytes(stored);
      expect(read.allowUseOfSshKey, isTrue);
      expect(read.location.attachmentName, 'id_ed25519');
    });

    test('the entry is read back as an SSH key entry after commit', () {
      final file = _file();
      final entry = _entry(file);
      entry.createBinary(isProtected: true, name: 'id_ed25519', bytes: _vector('ed25519-256_plain'));
      final cubit = EntryCubit()..startEditing(entry);
      cubit.setSshSettings(keeAgentSettingsForAttachment('id_ed25519'));
      cubit.endEditing(entry);

      final info = SshKeyEntryInfo.read(entry, now: DateTime.utc(2030));
      expect(info.isEligible, isTrue);
      expect(info.keyAttachmentName, 'id_ed25519');
    });

    test('editing an unrelated field does not change the settings bytes or the policy custom data', () {
      final file = _file();
      final entry = _entry(file);
      SshKeyEntryWriter.setSettings(entry, enabled);
      SshKeyEntryWriter.setPolicy(entry, const KeeVaultSshPolicy(use: SshKeyUse.sign, order: 3));
      final settingsBefore = entry.getBinary(KdbxKey(keeAgentSettingsAttachmentName))!;
      final settingsBytes = Uint8List.fromList(settingsBefore.value);
      final policyBefore = entry.getCustomData(KeeVaultSshPolicy.customDataKey);

      _editTitleAndCommit(entry);

      expect(identical(entry.getBinary(KdbxKey(keeAgentSettingsAttachmentName)), settingsBefore), isTrue);
      expect(entry.getBinary(KdbxKey(keeAgentSettingsAttachmentName))!.value, settingsBytes);
      expect(entry.getCustomData(KeeVaultSshPolicy.customDataKey), policyBefore);
    });

    test('an unrelated edit does not overwrite a policy that cannot be read', () {
      final file = _file();
      final entry = _entry(file);
      entry.setCustomData(KeeVaultSshPolicy.customDataKey, 'not json');

      _editTitleAndCommit(entry);

      expect(entry.getCustomData(KeeVaultSshPolicy.customDataKey), 'not json');
    });

    test('changing the policy writes it to the custom data', () {
      final file = _file();
      final entry = _entry(file);
      final cubit = EntryCubit()..startEditing(entry);
      cubit.setSshPolicy(const KeeVaultSshPolicy(use: SshKeyUse.sign, allowForwarded: true));
      cubit.endEditing(entry);

      final stored = KeeVaultSshPolicy.parse(entry.getCustomData(KeeVaultSshPolicy.customDataKey)).policy;
      expect(stored.use, SshKeyUse.sign);
      expect(stored.allowForwarded, isTrue);
    });

    test('a KeePassXC UTF-8 settings attachment is not rewritten unless a value changes', () {
      final file = _file();
      final entry = _entry(file);
      final fixture = _fixture('keepassxc28_utf8.xml');
      entry.createBinary(isProtected: false, name: keeAgentSettingsAttachmentName, bytes: fixture);
      final before = entry.getBinary(KdbxKey(keeAgentSettingsAttachmentName))!;
      final settings = KeeAgentSettings.fromBytes(fixture);

      // Saving the same values, and an unrelated edit, leave the attachment as KeePassXC wrote it.
      final cubit = EntryCubit()..startEditing(entry);
      cubit.setSshSettings(settings);
      cubit.endEditing(entry);
      expect(identical(entry.getBinary(KdbxKey(keeAgentSettingsAttachmentName)), before), isTrue);
      expect(entry.getBinary(KdbxKey(keeAgentSettingsAttachmentName))!.value, fixture);

      // Changing a value rewrites it as UTF-16LE.
      final changed = keeAgentSettingsWith(settings, allowUseOfSshKey: !settings.allowUseOfSshKey);
      final again = EntryCubit()..startEditing(entry);
      again.setSshSettings(changed);
      again.endEditing(entry);
      final rewritten = entry.getBinary(KdbxKey(keeAgentSettingsAttachmentName))!.value;
      expect(rewritten[0], 0x3C);
      expect(rewritten[1], 0x00);
      expect(KeeAgentSettings.fromBytes(rewritten).allowUseOfSshKey, !settings.allowUseOfSshKey);
    });

    test('a protected settings attachment keeps its protection flag when it is rewritten', () {
      final file = _file();
      final entry = _entry(file);
      entry.createBinary(
        isProtected: true,
        name: keeAgentSettingsAttachmentName,
        bytes: _fixture('minimal_utf16le.bin'),
      );
      final settings = KeeAgentSettings.fromBytes(_fixture('minimal_utf16le.bin'));
      final cubit = EntryCubit()..startEditing(entry);
      cubit.setSshSettings(keeAgentSettingsWith(settings, addAtDatabaseOpen: !settings.addAtDatabaseOpen));
      cubit.endEditing(entry);

      expect(entry.getBinary(KdbxKey(keeAgentSettingsAttachmentName))!.isProtected, isTrue);
    });

    test('stopping use keeps the settings attachment and sets AllowUseOfSshKey to false', () {
      final file = _file();
      final entry = _entry(file);
      SshKeyEntryWriter.setSettings(entry, enabled);
      final cubit = EntryCubit()..startEditing(entry);
      final current = (cubit.state as EntryLoaded).entry.ssh.settings!;
      cubit.setSshSettings(keeAgentSettingsWith(current, allowUseOfSshKey: false));
      cubit.endEditing(entry);

      final stored = KeeAgentSettings.fromBytes(entry.getBinary(KdbxKey(keeAgentSettingsAttachmentName))!.value);
      expect(stored.allowUseOfSshKey, isFalse);
      expect(stored.location.attachmentName, 'id_ed25519');
    });

    test('commit bumps the entry modification time', () {
      final file = _file();
      final entry = _entry(file);
      final cubit = EntryCubit()..startEditing(entry);
      cubit.setSshSettings(keeAgentSettingsForAttachment('id_ed25519'));
      final before = DateTime.utc(2000);
      entry.times.lastModificationTime.set(before);
      cubit.endEditing(entry);

      expect(entry.times.lastModificationTime.get()!.isAfter(before), isTrue);
    });
  });

  test('a draft reads the stored settings and policy, and marks an unreadable settings attachment', () {
    final file = _file();
    final entry = _entry(file);
    entry.createBinary(isProtected: false, name: keeAgentSettingsAttachmentName, bytes: Uint8List.fromList([1, 2]));
    final draft = EditEntryViewModel.fromKdbxEntry(entry).ssh;
    expect(draft.settings, isNull);
    expect(draft.settingsUnreadable, isTrue);
    expect(draft.changed, isFalse);
  });
}
