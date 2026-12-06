import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/ssh_agent/keys/key_file.dart';
import 'package:keevault/ssh_agent/keys/public_key.dart';
import 'package:material_ui/material_ui.dart';

import 'key_dialog_support.dart';

/// The passphrase fields of the dialog on top (the entry's host names field is also a TextField).
Finder _dialogFields() => find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));

/// The key of the entry, unencrypted, as the vault holds it.
const _entryKey = 'id_ed25519';

/// The export buttons are shown once the key can be read with the entry's Password field.
Future<void> _openKey(WidgetTester tester, EntryCubit cubit) async {
  await tester.pumpWidget(keySectionPage(cubit));
  await openKeySection(tester);
}

KdbxEntry _entryWithKey(String vector, {required String password}) {
  final file = keyTestFile();
  return keyTestEntry(
    file,
    password: password,
    attachments: {_entryKey: vectorBytes(vector)},
    settings: keyAllowedSettings,
  );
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

  testWidgets('the public key is saved as a .pub file, with its line and a newline', (tester) async {
    final entry = _entryWithKey('openssh/ed25519-256_plain', password: '');
    final cubit = EntryCubit()..startEditing(entry);
    await _openKey(tester, cubit);
    await tapText(tester, find.text(strings(tester).sshAgentEntrySavePublicKey));

    expect(exporter.saved, hasLength(1));
    final saved = exporter.saved.single;
    expect(saved.fileName, '$_entryKey.pub');
    expect(saved.mimeType, 'text/plain');
    final text = String.fromCharCodes(saved.data);
    expect(text, endsWith('\n'));
    expect(text.trim(), vectorText('openssh/ed25519-256_plain.pub').trim());
    expect(clipboard.content, isNull, reason: 'nothing is copied by saving');
  });

  testWidgets('a cancelled save of the public key writes nothing', (tester) async {
    exporter.cancel = true;
    final entry = _entryWithKey('openssh/ed25519-256_plain', password: '');
    final cubit = EntryCubit()..startEditing(entry);
    await _openKey(tester, cubit);
    await tapText(tester, find.text(strings(tester).sshAgentEntrySavePublicKey));

    expect(exporter.saved, isEmpty);
  });

  testWidgets('the private key export asks for a passphrase twice, prefilled with the entry password', (tester) async {
    final entry = _entryWithKey('openssh/ed25519-256_aes256-ctr', password: 'correct horse');
    final cubit = EntryCubit()..startEditing(entry);
    await _openKey(tester, cubit);
    final str = strings(tester);
    await tapText(tester, find.text(str.sshAgentEntryExportPrivateKey));

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text(str.sshAgentExportPassphraseBody), findsOneWidget);
    final fields = tester.widgetList<TextField>(_dialogFields()).toList();
    expect(fields, hasLength(2));
    expect(fields[0].controller!.text, 'correct horse');
    expect(fields[1].controller!.text, 'correct horse');
    expect(exporter.saved, isEmpty, reason: 'nothing is saved before the passphrase is confirmed');
  });

  testWidgets('a mismatched repeat of the passphrase is refused, and nothing is exported', (tester) async {
    final entry = _entryWithKey('openssh/ed25519-256_plain', password: 'pw');
    final cubit = EntryCubit()..startEditing(entry);
    await _openKey(tester, cubit);
    final str = strings(tester);
    await tapText(tester, find.text(str.sshAgentEntryExportPrivateKey));

    await tester.enterText(_dialogFields().last, 'different');
    await tapText(tester, find.text(str.sshAgentEntryExportPrivateKey).last);

    expect(find.text(str.sshAgentExportMismatch), findsOneWidget);
    expect(exporter.saved, isEmpty);
  });

  testWidgets('an empty passphrase is refused, so the export is never unencrypted by accident', (tester) async {
    final entry = _entryWithKey('openssh/ed25519-256_plain', password: '');
    final cubit = EntryCubit()..startEditing(entry);
    await _openKey(tester, cubit);
    final str = strings(tester);
    await tapText(tester, find.text(str.sshAgentEntryExportPrivateKey));

    await tapText(tester, find.text(str.sshAgentEntryExportPrivateKey).last);

    expect(find.text(str.sshAgentExportEmpty), findsOneWidget);
    expect(exporter.saved, isEmpty);
  });

  testWidgets('the exported private key opens with the passphrase given, and is the same key', (tester) async {
    final entry = _entryWithKey('openssh/ed25519-256_plain', password: '');
    final cubit = EntryCubit()..startEditing(entry);
    await _openKey(tester, cubit);
    final str = strings(tester);
    await tapText(tester, find.text(str.sshAgentEntryExportPrivateKey));

    await tester.enterText(_dialogFields().at(0), 'a new passphrase');
    await tester.enterText(_dialogFields().at(1), 'a new passphrase');
    await tapText(tester, find.text(str.sshAgentEntryExportPrivateKey).last);

    expect(exporter.saved, hasLength(1));
    final saved = exporter.saved.single;
    expect(saved.fileName, _entryKey);
    expect(saved.mimeType, 'application/octet-stream');

    // Without the passphrase the file cannot be read; with it, the key is the same one
    expect(parseSshKeyFile(saved.data), isA<SshKeyNeedsPassphrase>());
    final wrong = parseSshKeyFile(saved.data, passphrase: 'nope');
    expect(wrong, isA<SshKeyWrongPassphrase>());
    final parsed = await parseSshKeyFileAsync(saved.data, passphrase: 'a new passphrase');
    expect(parsed, isA<SshKeyParsed>());
    final key = (parsed as SshKeyParsed).key;
    final expected = SshPublicKey.parseAuthorizedKeysLine(vectorText('openssh/ed25519-256_plain.pub').trim())
        .fingerprintSha256();
    expect(key.publicKey.fingerprintSha256(), expected);
    key.wipe();

    expect(clipboard.content, isNull, reason: 'private key bytes never go to the clipboard');
  });

  testWidgets('an encrypted key is opened with the entry password for the export', (tester) async {
    final entry = _entryWithKey('openssh/ed25519-256_aes256-ctr', password: 'correct horse');
    final cubit = EntryCubit()..startEditing(entry);
    await _openKey(tester, cubit);
    final str = strings(tester);
    await tapText(tester, find.text(str.sshAgentEntryExportPrivateKey));
    await tester.enterText(_dialogFields().at(0), 'export pass');
    await tester.enterText(_dialogFields().at(1), 'export pass');
    await tapText(tester, find.text(str.sshAgentEntryExportPrivateKey).last);

    expect(exporter.saved, hasLength(1));
    final parsed = await parseSshKeyFileAsync(exporter.saved.single.data, passphrase: 'export pass');
    expect(parsed, isA<SshKeyParsed>());
    (parsed as SshKeyParsed).key.wipe();
  });

  testWidgets('exporting without a passphrase needs a confirmation, and cancelling exports nothing', (tester) async {
    final entry = _entryWithKey('openssh/ed25519-256_plain', password: '');
    final cubit = EntryCubit()..startEditing(entry);
    await _openKey(tester, cubit);
    final str = strings(tester);
    await tapText(tester, find.text(str.sshAgentEntryExportUnencrypted));

    expect(find.text(str.sshAgentExportUnencryptedTitle), findsOneWidget);
    expect(find.text(str.sshAgentExportUnencryptedBody), findsOneWidget);
    await tapText(tester, find.text(str.alertCancel));
    expect(exporter.saved, isEmpty);
  });

  testWidgets('a confirmed export without a passphrase writes a key that opens without one', (tester) async {
    final entry = _entryWithKey('openssh/ed25519-256_plain', password: '');
    final cubit = EntryCubit()..startEditing(entry);
    await _openKey(tester, cubit);
    final str = strings(tester);
    await tapText(tester, find.text(str.sshAgentEntryExportUnencrypted));
    await tapText(tester, find.text(str.sshAgentExportUnencryptedAction));

    expect(exporter.saved, hasLength(1));
    final parsed = await parseSshKeyFileAsync(exporter.saved.single.data);
    expect(parsed, isA<SshKeyParsed>(), reason: 'no passphrase is needed');
    (parsed as SshKeyParsed).key.wipe();
  });

  testWidgets('a cancelled passphrase dialog exports nothing', (tester) async {
    final entry = _entryWithKey('openssh/ed25519-256_plain', password: 'pw');
    final cubit = EntryCubit()..startEditing(entry);
    await _openKey(tester, cubit);
    final str = strings(tester);
    await tapText(tester, find.text(str.sshAgentEntryExportPrivateKey));
    await tapText(tester, find.text(str.alertCancel));

    expect(exporter.saved, isEmpty);
  });

  testWidgets('the export buttons are not offered while the key cannot be read', (tester) async {
    final file = keyTestFile();
    final entry = keyTestEntry(
      file,
      password: '',
      attachments: {_entryKey: vectorBytes('openssh/ed25519-256_aes256-ctr')},
      settings: keyAllowedSettings,
    );
    final cubit = EntryCubit()..startEditing(entry);
    await _openKey(tester, cubit);
    final str = strings(tester);

    expect(find.text(str.sshAgentEntryNeedsPassphrase), findsOneWidget);
    expect(find.text(str.sshAgentEntrySavePublicKey), findsNothing);
    expect(find.text(str.sshAgentEntryExportPrivateKey), findsNothing);
  });
}
