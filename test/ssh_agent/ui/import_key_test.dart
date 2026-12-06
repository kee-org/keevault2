import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_settings.dart';
import 'package:keevault/ssh_agent/keys/key_file.dart';
import 'package:keevault/ssh_agent/keys/private_key.dart';
import 'package:keevault/widgets/ssh_agent/import_key.dart';
import 'package:material_ui/material_ui.dart';

import 'key_dialog_support.dart';

Future<SshPrivateKey> _openWith(Uint8List bytes, String passphrase) async {
  final parsed = await parseSshKeyFileAsync(bytes, passphrase: passphrase);
  return (parsed as SshKeyParsed).key;
}

void main() {
  late PlatformCapabilities original;
  late FakeFileExporter exporter;
  late FakeClipboard clipboard;

  setUp(() {
    original = PlatformCapabilities.current;
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isLinux: true);
    exporter = FakeFileExporter();
    clipboard = FakeClipboard();
    installKeyDialogFakes(exporter: exporter, clipboard: clipboard);
  });

  tearDown(() {
    restoreKeyDialogFakes();
    PlatformCapabilities.current = original;
  });

  /// Opens the section of an entry without a key, and presses the import button.
  Future<void> startImport(WidgetTester tester, EntryCubit cubit) async {
    await tester.pumpWidget(keySectionPage(cubit));
    await openKeySection(tester);
    await tapText(tester, find.text(strings(tester).sshAgentEntryImportKey));
  }

  testWidgets('an OpenSSH key that is already unencrypted is attached as it is, with its .pub', (tester) async {
    final bytes = vectorBytes('openssh/ed25519-256_plain');
    pickKeyFile(PickedKeyFile('id_ed25519', bytes));
    final entry = keyTestEntry(keyTestFile(), password: 'pw');
    final cubit = EntryCubit()..startEditing(entry);
    await startImport(tester, cubit);

    expect(find.text(strings(tester).sshAgentImportConvertTitle), findsNothing, reason: 'nothing to convert');
    expect(editedAttachmentNames(cubit), containsAll(['id_ed25519', 'id_ed25519.pub']));
    expect(editedEntry(cubit).ssh.settings?.location.attachmentName, 'id_ed25519');
    expect(editedEntry(cubit).ssh.settings?.allowUseOfSshKey, isTrue);

    cubit.endEditing(entry);
    final attachment = entry.getBinary(KdbxKey('id_ed25519'))!;
    expect(attachment.isProtected, isTrue);
    expect(attachment.value, bytes, reason: 'the bytes are unchanged');
    expect(entry.getBinary(KdbxKey('id_ed25519.pub'))!.isProtected, isFalse);
  });

  testWidgets('an OpenSSH key in bcrypt with aes256-ctr is attached as it is once its passphrase is given', (
    tester,
  ) async {
    final bytes = vectorBytes('openssh/ed25519-256_aes256-ctr');
    pickKeyFile(PickedKeyFile('id_ed25519', bytes));
    final entry = keyTestEntry(keyTestFile(), password: 'pw');
    final cubit = EntryCubit()..startEditing(entry);
    await startImport(tester, cubit);
    final str = strings(tester);

    // The passphrase is asked for, and the entry's Password field is not tried silently
    expect(find.text(str.sshAgentKeyPassphraseBody), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'correct horse');
    await tapText(tester, find.text(str.alertOk));

    // Already in the profile the other programs read, so no conversion is offered
    expect(find.text(str.sshAgentImportConvertOption), findsNothing);
    expect(editedAttachmentNames(cubit), contains('id_ed25519'));
    // The .pub sibling comes from the file itself
    expect(editedAttachmentNames(cubit), contains('id_ed25519.pub'));
    expect(editedEntry(cubit).ssh.settings?.location.attachmentName, 'id_ed25519');
  });

  testWidgets('a PPK v2 key is converted to OpenSSH for the entry, and the original is kept', (tester) async {
    final bytes = vectorBytes('ppk/ed25519-256_v2_plain.ppk');
    pickKeyFile(PickedKeyFile('ed25519-256_v2_plain.ppk', bytes));
    final entry = keyTestEntry(keyTestFile(), password: 'pw');
    final cubit = EntryCubit()..startEditing(entry);
    await startImport(tester, cubit);
    final str = strings(tester);

    expect(find.text(str.sshAgentImportConvertOption), findsOneWidget);
    // The conversion is on by default, and the original is kept by default
    final convertBox = tester.widget<CheckboxListTile>(
      find.widgetWithText(CheckboxListTile, str.sshAgentImportConvertOption),
    );
    expect(convertBox.value, isTrue);
    await tapText(tester, find.text(str.sshAgentImportAction));

    expect(editedAttachmentNames(cubit), containsAll(['ed25519-256_v2_plain.ppk', 'id_ed25519', 'id_ed25519.pub']));
    expect(editedEntry(cubit).ssh.settings?.location.attachmentName, 'id_ed25519');

    cubit.endEditing(entry);
    expect(entry.getBinary(KdbxKey('ed25519-256_v2_plain.ppk'))!.value, bytes, reason: 'the original is kept');
    expect(entry.getBinary(KdbxKey('ed25519-256_v2_plain.ppk'))!.isProtected, isTrue);

    final original = await _openWith(bytes, '');
    final converted = await _openWith(entry.getBinary(KdbxKey('id_ed25519'))!.value, 'pw');
    expect(converted.publicKey.fingerprintSha256(), original.publicKey.fingerprintSha256());
    expect(converted.comment, original.comment);
    original.wipe();
    converted.wipe();
  });

  testWidgets('unticking keep original converts without the original file', (tester) async {
    final bytes = vectorBytes('ppk/ed25519-256_v2_plain.ppk');
    pickKeyFile(PickedKeyFile('ed25519-256_v2_plain.ppk', bytes));
    final entry = keyTestEntry(keyTestFile(), password: 'pw');
    final cubit = EntryCubit()..startEditing(entry);
    await startImport(tester, cubit);
    final str = strings(tester);

    await tapText(tester, find.text(str.sshAgentImportKeepOriginal));
    await tapText(tester, find.text(str.sshAgentImportAction));

    expect(editedAttachmentNames(cubit), containsAll(['id_ed25519', 'id_ed25519.pub']));
    expect(editedAttachmentNames(cubit), isNot(contains('ed25519-256_v2_plain.ppk')));
  });

  testWidgets('unticking convert attaches the file as it is', (tester) async {
    final bytes = vectorBytes('ppk/ed25519-256_v2_plain.ppk');
    pickKeyFile(PickedKeyFile('ed25519-256_v2_plain.ppk', bytes));
    final entry = keyTestEntry(keyTestFile(), password: 'pw');
    final cubit = EntryCubit()..startEditing(entry);
    await startImport(tester, cubit);
    final str = strings(tester);

    await tapText(tester, find.text(str.sshAgentImportConvertOption));
    await tapText(tester, find.text(str.sshAgentImportAction));

    expect(editedAttachmentNames(cubit), contains('ed25519-256_v2_plain.ppk'));
    expect(editedAttachmentNames(cubit), isNot(contains('id_ed25519')));
    expect(editedEntry(cubit).ssh.settings?.location.attachmentName, 'ed25519-256_v2_plain.ppk');
  });

  testWidgets('an encrypted PPK asks for its passphrase, says when it is wrong, then converts', (tester) async {
    final bytes = vectorBytes('ppk/ed25519-256_v2_encrypted.ppk');
    pickKeyFile(PickedKeyFile('ed25519-256_v2_encrypted.ppk', bytes));
    final entry = keyTestEntry(keyTestFile(), password: 'pw');
    final cubit = EntryCubit()..startEditing(entry);
    await startImport(tester, cubit);
    final str = strings(tester);

    expect(find.text(str.sshAgentKeyPassphraseBody), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'not the passphrase');
    await tapText(tester, find.text(str.alertOk));
    expect(find.text(str.sshAgentKeyPassphraseWrong), findsOneWidget, reason: 'the wrong passphrase is reported');

    await tester.enterText(find.byType(TextField).last, 'correct horse');
    await tapText(tester, find.text(str.alertOk));
    expect(find.text(str.sshAgentImportConvertOption), findsOneWidget);
    await tapText(tester, find.text(str.sshAgentImportAction));

    expect(editedAttachmentNames(cubit), containsAll(['ed25519-256_v2_encrypted.ppk', 'id_ed25519', 'id_ed25519.pub']));
  });

  testWidgets('cancelling the passphrase imports nothing', (tester) async {
    final bytes = vectorBytes('ppk/ed25519-256_v2_encrypted.ppk');
    pickKeyFile(PickedKeyFile('ed25519-256_v2_encrypted.ppk', bytes));
    final entry = keyTestEntry(keyTestFile(), password: 'pw');
    final cubit = EntryCubit()..startEditing(entry);
    await startImport(tester, cubit);
    await tapText(tester, find.text(strings(tester).alertCancel));

    expect(editedAttachmentNames(cubit), isEmpty);
    expect(editedEntry(cubit).ssh.changed, isFalse);
  });

  testWidgets('a file that is not a key is refused with a message, and nothing is attached', (tester) async {
    pickKeyFile(PickedKeyFile('notes.txt', Uint8List.fromList('just some notes'.codeUnits)));
    final entry = keyTestEntry(keyTestFile(), password: 'pw');
    final cubit = EntryCubit()..startEditing(entry);
    await startImport(tester, cubit);
    final str = strings(tester);

    expect(find.text(str.sshAgentImportInvalid), findsOneWidget);
    expect(editedAttachmentNames(cubit), isEmpty);
  });

  testWidgets('a conversion with an empty Password field offers generating one, and nothing is lost', (tester) async {
    final bytes = vectorBytes('ppk/ed25519-256_v2_plain.ppk');
    pickKeyFile(PickedKeyFile('ed25519-256_v2_plain.ppk', bytes));
    final entry = keyTestEntry(keyTestFile(), title: 'Imported');
    final cubit = EntryCubit()..startEditing(entry);
    await startImport(tester, cubit);
    final str = strings(tester);

    await tapText(tester, find.text(str.sshAgentImportAction));
    expect(find.text(str.sshAgentKeyPasswordEmptyTitle), findsOneWidget);
    await tapInBackground(tester, find.text(str.sshAgentKeyGeneratePassword));

    final password = editedEntry(cubit).fields.firstWhere((f) => f.key == KdbxKeyCommon.PASSWORD).value.getText();
    expect(password, isNotEmpty);
    expect(editedAttachmentNames(cubit), containsAll(['ed25519-256_v2_plain.ppk', 'id_ed25519', 'id_ed25519.pub']));
  });

  testWidgets('the settings of an imported key allow the agent to use it', (tester) async {
    final bytes = vectorBytes('openssh/ed25519-256_plain');
    pickKeyFile(PickedKeyFile('id_ed25519', bytes));
    final entry = keyTestEntry(keyTestFile(), password: 'pw');
    final cubit = EntryCubit()..startEditing(entry);
    await startImport(tester, cubit);
    cubit.endEditing(entry);

    final settings = KeeAgentSettings.fromBytes(entry.getBinary(KdbxKey(keeAgentSettingsAttachmentName))!.value);
    expect(settings.allowUseOfSshKey, isTrue);
    expect(settings.location.attachmentName, 'id_ed25519');
  });
}
