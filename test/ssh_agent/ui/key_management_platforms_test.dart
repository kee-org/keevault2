// Key management (generate, import, export) on the platforms with no agent (plan D12): the web and Android. The agent
// controls are hidden there, and the key management is the same as on the desktop. The capability is swapped for each
// test and restored afterwards.
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/ssh_agent/keys/key_file.dart';
import 'package:keevault/widgets/ssh_agent/import_key.dart';
import 'package:material_ui/material_ui.dart';

import 'key_dialog_support.dart';

/// The passphrase fields of the dialog on top (the entry's host names field is also a TextField).
Finder _dialogFields() => find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField));

void main() {
  late PlatformCapabilities original;
  late FakeFileExporter exporter;
  late FakeClipboard clipboard;

  setUp(() {
    original = PlatformCapabilities.current;
    exporter = FakeFileExporter();
    clipboard = FakeClipboard();
    installKeyDialogFakes(exporter: exporter, clipboard: clipboard);
  });

  tearDown(() {
    restoreKeyDialogFakes();
    PlatformCapabilities.current = original;
  });

  /// The same entry with a key the agent could use: on the desktop, the agent switches would be shown for it.
  KdbxEntry entryWithKey() => keyTestEntry(
    keyTestFile(),
    password: 'correct horse',
    attachments: {'id_ed25519': vectorBytes('openssh/ed25519-256_aes256-ctr')},
    settings: keyAllowedSettings,
  );

  for (final platform in <({String name, PlatformCapabilities capabilities})>[
    (name: 'web', capabilities: PlatformCapabilities.forPlatform(isWeb: true)),
    (name: 'Android', capabilities: PlatformCapabilities.forPlatform(isAndroid: true)),
  ]) {
    group('on ${platform.name}', () {
      testWidgets('the agent switches, the policy and the advanced options are hidden, the key is shown', (
        tester,
      ) async {
        PlatformCapabilities.current = platform.capabilities;
        final cubit = EntryCubit()..startEditing(entryWithKey());
        await tester.pumpWidget(keySectionPage(cubit));
        await openKeySection(tester);
        final str = strings(tester);

        expect(find.text(str.sshAgentEntryAllowUse), findsNothing);
        expect(find.text(str.sshAgentEntryOfferAutomatically), findsNothing);
        expect(find.text(str.sshAgentEntryAlwaysAsk), findsNothing);
        expect(find.text(str.sshAgentEntryUseFor), findsNothing);
        expect(find.text(str.sshAgentEntryAllowForwarded), findsNothing);
        expect(find.text(str.sshAgentEntryAdvanced), findsNothing);
        expect(find.text(str.sshAgentEntryAllowOther), findsNothing);

        // The key itself, and what to do with it, are still there
        expect(find.textContaining(str.sshAgentEntryFingerprint), findsOneWidget);
        expect(find.text(str.sshAgentEntryCopyPublicKey), findsOneWidget);
      });

      testWidgets('generate, import, save the public key and export are all offered', (tester) async {
        PlatformCapabilities.current = platform.capabilities;
        final cubit = EntryCubit()..startEditing(entryWithKey());
        await tester.pumpWidget(keySectionPage(cubit));
        await openKeySection(tester);
        final str = strings(tester);

        expect(find.text(str.sshAgentEntryGenerate), findsOneWidget);
        expect(find.text(str.sshAgentEntryImportKey), findsOneWidget);
        expect(find.text(str.sshAgentEntrySavePublicKey), findsOneWidget);
        expect(find.text(str.sshAgentEntryExportPrivateKey), findsOneWidget);
        expect(find.text(str.sshAgentEntryExportUnencrypted), findsOneWidget);
      });

      testWidgets('an entry without a key offers to generate or import one, and to use an existing attachment', (
        tester,
      ) async {
        PlatformCapabilities.current = platform.capabilities;
        final cubit = EntryCubit()..startEditing(keyTestEntry(keyTestFile(), password: 'pw'));
        await tester.pumpWidget(keySectionPage(cubit));
        await openKeySection(tester);
        final str = strings(tester);

        expect(find.text(str.sshAgentEntryUseKey), findsOneWidget);
        expect(find.text(str.sshAgentEntryGenerate), findsOneWidget);
        expect(find.text(str.sshAgentEntryImportKey), findsOneWidget);
      });

      testWidgets('an imported PPK is converted and the entry gets the key, with no agent switches', (tester) async {
        PlatformCapabilities.current = platform.capabilities;
        pickKeyFile(PickedKeyFile('ed25519-256_v2_plain.ppk', vectorBytes('ppk/ed25519-256_v2_plain.ppk')));
        final cubit = EntryCubit()..startEditing(keyTestEntry(keyTestFile(), password: 'pw'));
        await tester.pumpWidget(keySectionPage(cubit));
        await openKeySection(tester);
        final str = strings(tester);
        await tapText(tester, find.text(str.sshAgentEntryImportKey));
        await tapText(tester, find.text(str.sshAgentImportAction));

        expect(editedAttachmentNames(cubit), containsAll(['id_ed25519', 'id_ed25519.pub']));
        expect(editedEntry(cubit).ssh.settings?.location.attachmentName, 'id_ed25519');
      });

      testWidgets('the public key can be saved and the private key exported with a passphrase', (tester) async {
        PlatformCapabilities.current = platform.capabilities;
        final cubit = EntryCubit()..startEditing(entryWithKey());
        await tester.pumpWidget(keySectionPage(cubit));
        await openKeySection(tester);
        final str = strings(tester);

        await tapText(tester, find.text(str.sshAgentEntrySavePublicKey));
        expect(exporter.saved.map((s) => s.fileName), ['id_ed25519.pub']);

        await tapText(tester, find.text(str.sshAgentEntryExportPrivateKey));
        await tester.enterText(_dialogFields().at(0), 'export pass');
        await tester.enterText(_dialogFields().at(1), 'export pass');
        await tapText(tester, find.text(str.sshAgentEntryExportPrivateKey).last);

        expect(exporter.saved.map((s) => s.fileName), ['id_ed25519.pub', 'id_ed25519']);
        final exported = await parseSshKeyFileAsync(exporter.saved.last.data, passphrase: 'export pass');
        expect(exported, isA<SshKeyParsed>());
        (exported as SshKeyParsed).key.wipe();
        expect(clipboard.content, isNull);
      });
    });
  }

  testWidgets('the desktop still shows the agent switches for the same entry (the control case)', (tester) async {
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isLinux: true);
    final cubit = EntryCubit()..startEditing(entryWithKey());
    await tester.pumpWidget(keySectionPage(cubit));
    await openKeySection(tester);
    final str = strings(tester);

    expect(find.text(str.sshAgentEntryAllowUse), findsOneWidget);
    expect(find.text(str.sshAgentEntryAdvanced), findsOneWidget);
  });
}
