import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_settings.dart';
import 'package:keevault/ssh_agent/keeagent/keevault_ssh_policy.dart';
import 'package:keevault/widgets/ssh_agent/entry_ssh_key_info.dart';
import 'package:keevault/ssh_agent/keeagent/ssh_key_entry.dart';
import 'package:keevault/ssh_agent/keys/key_file.dart';
import 'package:keevault/ssh_agent/keys/key_generator.dart';
import 'package:keevault/ssh_agent/keys/private_key.dart';
import 'package:keevault/ssh_agent/keys/public_key.dart';
import 'package:keevault/widgets/ssh_agent/generate_key_dialog.dart';
import 'package:material_ui/material_ui.dart';

import 'key_dialog_support.dart';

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

  /// Opens the section and the generate dialog of an entry with [password].
  Future<void> openGenerateDialog(WidgetTester tester, EntryCubit cubit) async {
    await tester.pumpWidget(keySectionPage(cubit));
    await openKeySection(tester);
    await tapText(tester, find.text(strings(tester).sshAgentEntryGenerate));
  }

  testWidgets('an Ed25519 key is added as a protected key, its public key, and the KeeAgent settings', (tester) async {
    final file = keyTestFile();
    final entry = keyTestEntry(file, title: 'Work server', password: 'correct horse');
    final cubit = EntryCubit()..startEditing(entry);
    await openGenerateDialog(tester, cubit);
    final str = strings(tester);

    // The comment defaults to the entry title, and the type to Ed25519
    expect(find.text('Work server'), findsOneWidget);
    expect(find.text(str.sshAgentKeyTypeEd25519), findsOneWidget);

    await tapInBackground(tester, find.text(str.sshAgentKeyGenerateAction));

    expect(find.text(str.sshAgentKeyGenerateAction), findsNothing, reason: 'the dialog closed');
    final names = editedAttachmentNames(cubit);
    expect(names, containsAll(['id_ed25519', 'id_ed25519.pub']));

    // Nothing is written to the entry until it is saved
    expect(entry.getBinary(KdbxKey('id_ed25519')), isNull);

    final draft = editedEntry(cubit).ssh;
    expect(draft.settings?.allowUseOfSshKey, isTrue);
    expect(draft.settings?.addAtDatabaseOpen, isTrue);
    expect(draft.settings?.location.attachmentName, 'id_ed25519');
    expect(draft.policy, KeeVaultSshPolicy.defaults);
    expect(draft.changed, isTrue);
  });

  testWidgets('after the entry is saved, the private key is protected and opens with the entry password', (
    tester,
  ) async {
    final file = keyTestFile();
    final entry = keyTestEntry(file, title: 'Work server', password: 'correct horse');
    final cubit = EntryCubit()..startEditing(entry);
    await openGenerateDialog(tester, cubit);
    await tapInBackground(tester, find.text(strings(tester).sshAgentKeyGenerateAction));

    cubit.endEditing(entry);

    final privateAttachment = entry.getBinary(KdbxKey('id_ed25519'))!;
    expect(privateAttachment.isProtected, isTrue);
    final publicAttachment = entry.getBinary(KdbxKey('id_ed25519.pub'))!;
    expect(publicAttachment.isProtected, isFalse);

    // The file is encrypted with the entry password, and its public key is the .pub line
    expect(parseSshKeyFile(privateAttachment.value), isA<SshKeyNeedsPassphrase>());
    final parsed = await parseSshKeyFileAsync(privateAttachment.value, passphrase: 'correct horse');
    expect(parsed, isA<SshKeyParsed>());
    final key = (parsed as SshKeyParsed).key;
    expect(key.comment, 'Work server');
    expect(key.type.wireName, 'ssh-ed25519');
    final publicLine = String.fromCharCodes(publicAttachment.value).trim();
    expect(publicLine, startsWith('ssh-ed25519 '));
    expect(publicLine, endsWith(' Work server'));
    expect(SshPublicKey.parseAuthorizedKeysLine(publicLine).blob, key.publicKey.blob);
    key.wipe();

    final info = SshKeyEntryInfo.read(entry, now: DateTime.utc(2030));
    expect(info.isEligible, isTrue);
    expect(info.keyAttachmentName, 'id_ed25519');
    expect(
      KeeAgentSettings.fromBytes(entry.getBinary(KdbxKey(keeAgentSettingsAttachmentName))!.value).allowUseOfSshKey,
      isTrue,
    );
  });

  testWidgets('a new key does not replace an attachment that already has the name', (tester) async {
    final file = keyTestFile();
    final entry = keyTestEntry(
      file,
      password: 'correct horse',
      attachments: {'id_ed25519': vectorBytes('openssh/ed25519-256_plain')},
    );
    final cubit = EntryCubit()..startEditing(entry);
    await openGenerateDialog(tester, cubit);
    await tapInBackground(tester, find.text(strings(tester).sshAgentKeyGenerateAction));

    final names = editedAttachmentNames(cubit);
    expect(names, containsAll(['id_ed25519', 'id_ed25519_2', 'id_ed25519_2.pub']));
    expect(editedEntry(cubit).ssh.settings?.location.attachmentName, 'id_ed25519_2');
  });

  testWidgets('an empty Password field offers to generate a password into it, which then protects the key', (
    tester,
  ) async {
    final file = keyTestFile();
    final entry = keyTestEntry(file, title: 'Empty');
    final cubit = EntryCubit()..startEditing(entry);
    await openGenerateDialog(tester, cubit);
    final str = strings(tester);

    await tapInBackground(tester, find.text(str.sshAgentKeyGenerateAction), wait: Duration.zero);
    expect(find.text(str.sshAgentKeyPasswordEmptyTitle), findsOneWidget);
    expect(find.text(str.sshAgentKeyUnprotectedWarning), findsOneWidget, reason: 'the choice says what it means');

    await tapInBackground(tester, find.text(str.sshAgentKeyGeneratePassword));

    final generatedPassword = editedEntry(cubit).fields
        .firstWhere((f) => f.key == KdbxKeyCommon.PASSWORD)
        .value
        .getText();
    expect(generatedPassword, isNotEmpty);
    expect(editedAttachmentNames(cubit), containsAll(['id_ed25519', 'id_ed25519.pub']));

    cubit.endEditing(entry);
    final stored = entry.getBinary(KdbxKey('id_ed25519'))!;
    final parsed = await parseSshKeyFileAsync(stored.value, passphrase: generatedPassword);
    expect(parsed, isA<SshKeyParsed>());
    (parsed as SshKeyParsed).key.wipe();
  });

  testWidgets('an empty Password field can store the key without a passphrase, after a warning', (tester) async {
    final file = keyTestFile();
    final entry = keyTestEntry(file, title: 'Plain');
    final cubit = EntryCubit()..startEditing(entry);
    await openGenerateDialog(tester, cubit);
    final str = strings(tester);

    await tapInBackground(tester, find.text(str.sshAgentKeyGenerateAction), wait: Duration.zero);
    await tapInBackground(tester, find.text(str.sshAgentKeyStoreUnencrypted));

    expect(editedEntry(cubit).fields.firstWhere((f) => f.key == KdbxKeyCommon.PASSWORD).value.getText(), isEmpty);
    cubit.endEditing(entry);
    final stored = entry.getBinary(KdbxKey('id_ed25519'))!;
    final parsed = await parseSshKeyFileAsync(stored.value);
    expect(parsed, isA<SshKeyParsed>(), reason: 'no passphrase is needed');
    (parsed as SshKeyParsed).key.wipe();
  });

  testWidgets('turning protection off stores the key without a passphrase, with the warning shown', (tester) async {
    final file = keyTestFile();
    final entry = keyTestEntry(file, password: 'correct horse');
    final cubit = EntryCubit()..startEditing(entry);
    await openGenerateDialog(tester, cubit);
    final str = strings(tester);

    await tapText(tester, find.text(str.sshAgentKeyProtectTitle));
    expect(find.text(str.sshAgentKeyUnprotectedWarning), findsOneWidget);
    await tapInBackground(tester, find.text(str.sshAgentKeyGenerateAction));

    cubit.endEditing(entry);
    final parsed = await parseSshKeyFileAsync(entry.getBinary(KdbxKey('id_ed25519'))!.value);
    expect(parsed, isA<SshKeyParsed>());
    (parsed as SshKeyParsed).key.wipe();
  });

  testWidgets('cancel adds nothing to the entry', (tester) async {
    final file = keyTestFile();
    final entry = keyTestEntry(file, password: 'correct horse');
    final cubit = EntryCubit()..startEditing(entry);
    await openGenerateDialog(tester, cubit);
    await tapText(tester, find.text(strings(tester).alertCancel));

    expect(editedAttachmentNames(cubit), isEmpty);
    expect(editedEntry(cubit).ssh.changed, isFalse);
  });

  testWidgets('the RSA choice says that generating takes a few seconds', (tester) async {
    final file = keyTestFile();
    final cubit = EntryCubit()..startEditing(keyTestEntry(file, password: 'pw'));
    await openGenerateDialog(tester, cubit);
    final str = strings(tester);

    expect(find.text(str.sshAgentKeyRsaSlow), findsNothing);
    await tapText(tester, find.byType(DropdownButton<SshKeyGenerationType>));
    await tapText(tester, find.text(str.sshAgentKeyTypeRsa4096).last);
    expect(find.text(str.sshAgentKeyRsaSlow), findsOneWidget);
  });

  testWidgets('a new key keeps the destination constraints and the policy the entry already has', (tester) async {
    final file = keyTestFile();
    final constraints = KeeAgentSettings(
      allowUseOfSshKey: false,
      location: const KeeAgentLocation(selectedType: KeeAgentLocationType.attachment, attachmentName: 'old_key'),
      destinationConstraints: [KeeAgentDestinationConstraint(toHost: 'host.example')],
    );
    final entry = keyTestEntry(file, password: 'pw', settings: constraints);
    final cubit = EntryCubit()..startEditing(entry);
    cubit.setSshPolicy(keeVaultPolicyWith(KeeVaultSshPolicy.defaults, allowForwarded: true));
    await openGenerateDialog(tester, cubit);
    await tapInBackground(tester, find.text(strings(tester).sshAgentKeyGenerateAction));

    final settings = editedEntry(cubit).ssh.settings!;
    expect(settings.allowUseOfSshKey, isTrue);
    expect(settings.location.attachmentName, 'id_ed25519');
    expect(settings.destinationConstraints.single.toHost, 'host.example');
    expect(editedEntry(cubit).ssh.policy.allowForwarded, isTrue, reason: 'the policy is not replaced');
  });

  testWidgets('a generator that fails leaves the entry alone and says so', (tester) async {
    final file = keyTestFile();
    final entry = keyTestEntry(file, password: 'pw');
    final cubit = EntryCubit()..startEditing(entry);
    Future<SshPrivateKey> failing(SshKeyGenerationType type, String comment) async =>
        throw const SshKeyGenerationException('simulated failure');
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: S.supportedLocales,
        home: Scaffold(
          body: GenerateKeyDialog(cubit: cubit, generator: failing),
        ),
      ),
    );
    final str = strings(tester);
    await tapInBackground(tester, find.text(str.sshAgentKeyGenerateAction));

    expect(find.text(str.sshAgentKeyGenerateFailed), findsOneWidget);
    expect(editedAttachmentNames(cubit), isEmpty);
    expect(editedEntry(cubit).ssh.changed, isFalse);
  });
}
