import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/ssh_agent/app/ssh_agent_settings.dart';
import 'package:keevault/ssh_agent/policy/approval.dart';
import 'package:keevault/vault_settings/vault_settings.dart';
import 'package:keevault/widgets/vault_settings.dart';
import 'package:material_ui/material_ui.dart';

// The SSH agent's two vault-wide settings: the rows of the vault settings form, and how they are read and written.

final _credentials = Credentials(ProtectedValue.fromString('pw'));

KdbxFile _emptyFile() => KdbxFormat().create(_credentials, 'Test vault');

VaultSettings _settings(KdbxFile file) => VaultSettings.read(file);

void main() {
  setUp(() async {
    await CurrentStrings.load(const Locale('en'));
  });

  group('the model', () {
    test('a vault with no SSH settings reads the defaults', () {
      final read = _settings(_emptyFile());
      expect(read.sshAlwaysConfirm, isFalse);
      expect(read.sshDefaultApproval, SshVaultApprovalDefault.eachDevice);
    });

    test('applying the settings writes them, and a second apply of the same values writes nothing', () {
      final file = _emptyFile();
      final next = _settings(file)
          .copyWith(sshAlwaysConfirm: true, sshDefaultApproval: SshVaultApprovalDefault.askEveryTime);
      final changes = VaultSettings.apply(file, next);
      expect(changes.contains(VaultSettingsField.sshAlwaysConfirm), isTrue);
      expect(changes.contains(VaultSettingsField.sshDefaultApproval), isTrue);

      final read = _settings(file);
      expect(read.sshAlwaysConfirm, isTrue);
      expect(read.sshDefaultApproval, SshVaultApprovalDefault.askEveryTime);
      expect(sshAgentAlwaysConfirmSetting.isStored(file), isTrue);

      expect(VaultSettings.apply(file, next).isEmpty, isTrue);
    });

    test('an untouched default is not written to the vault', () {
      final file = _emptyFile();
      final changes = VaultSettings.apply(file, _settings(file));
      expect(changes.contains(VaultSettingsField.sshAlwaysConfirm), isFalse);
      expect(changes.contains(VaultSettingsField.sshDefaultApproval), isFalse);
      expect(sshAgentDefaultApprovalSetting.isStored(file), isFalse);
    });

    test('editsAppliedTo keeps a change from another device for an SSH setting the draft did not touch', () {
      final initial = _settings(_emptyFile());
      final draft = initial.copyWith(sshAlwaysConfirm: true);
      final latest = initial.copyWith(sshDefaultApproval: SshVaultApprovalDefault.neverAsk);
      final merged = draft.editsAppliedTo(initial: initial, latest: latest);
      expect(merged.sshAlwaysConfirm, isTrue);
      expect(merged.sshDefaultApproval, SshVaultApprovalDefault.neverAsk);
    });
  });

  group('the form', () {
    Future<void> pumpForm(WidgetTester tester, VaultSettings initial, List<VaultSettings> saves) async {
      tester.view.physicalSize = const Size(800, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: S.supportedLocales,
          home: VaultSettingsForm(
            initial: initial,
            customBoostOffered: false,
            onSave: (draft, _) async {
              saves.add(draft);
              return true;
            },
          ),
        ),
      );
      await tester.pump();
    }

    Finder byKey(String key) => find.byKey(ValueKey(key));
    Finder saveButton() => find.widgetWithText(FilledButton, 'SAVE');

    testWidgets('the SSH agent section shows both rows, and the confirmation switch edits the draft', (tester) async {
      final saves = <VaultSettings>[];
      await pumpForm(tester, _settings(_emptyFile()), saves);
      final section = find.text('SSH agent');
      await tester.scrollUntilVisible(section, 200, scrollable: find.byType(Scrollable).first);
      expect(section, findsOneWidget);
      expect(find.text('Require confirmation for every SSH key use'), findsOneWidget);
      expect(find.text('Default SSH approval'), findsOneWidget);
      expect(find.text('Each device decides (set in that device\'s settings)'), findsOneWidget);
      expect(find.text('Ask every time'), findsOneWidget);
      expect(find.text('Ask once, remember until the vault locks'), findsOneWidget);
      expect(find.text('Never ask'), findsOneWidget);

      final toggle = byKey('vault-settings-ssh-always-confirm');
      await tester.scrollUntilVisible(toggle, 200, scrollable: find.byType(Scrollable).first);
      expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
      expect(tester.widget<FilledButton>(saveButton()).onPressed, isNull);

      await tester.tap(toggle);
      await tester.pump();
      expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
      await tester.tap(saveButton());
      await tester.pump();
      expect(saves.single.sshAlwaysConfirm, isTrue);
      expect(saves.single.sshDefaultApproval, SshVaultApprovalDefault.eachDevice);
    });

    testWidgets('choosing a default approval edits the draft, and never ask warns', (tester) async {
      final saves = <VaultSettings>[];
      await pumpForm(tester, _settings(_emptyFile()), saves);
      final never = byKey('vault-settings-ssh-approval-never-ask');
      await tester.scrollUntilVisible(never, 200, scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('Never ask lets every program'), findsNothing);

      await tester.tap(find.text('Never ask'));
      await tester.pump();
      expect(find.textContaining('Never ask lets every program'), findsOneWidget);

      await tester.tap(saveButton());
      await tester.pump();
      expect(saves.single.sshDefaultApproval, SshVaultApprovalDefault.neverAsk);
    });

    testWidgets('with nothing stored, each device decides is selected and is not a change', (tester) async {
      final saves = <VaultSettings>[];
      await pumpForm(tester, _settings(_emptyFile()), saves);
      final eachDevice = byKey('vault-settings-ssh-approval-device');
      await tester.scrollUntilVisible(eachDevice, 200, scrollable: find.byType(Scrollable).first);
      expect(
        tester.widget<RadioListTile<SshVaultApprovalDefault>>(eachDevice).groupValue,
        SshVaultApprovalDefault.eachDevice,
      );
      expect(find.textContaining('Never ask lets every program'), findsNothing);

      expect(tester.widget<FilledButton>(saveButton()).onPressed, isNull);
    });

    testWidgets('a stored never-ask shows the warning, and choosing each device stores it and drops the warning', (
      tester,
    ) async {
      final file = _emptyFile();
      SshAgentVaultSettings.applyDefaultApproval(file, SshVaultApprovalDefault.neverAsk);
      final saves = <VaultSettings>[];
      await pumpForm(tester, _settings(file), saves);
      expect(find.textContaining('Never ask lets every program'), findsOneWidget);

      final eachDevice = byKey('vault-settings-ssh-approval-device');
      await tester.scrollUntilVisible(eachDevice, 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(find.text('Each device decides (set in that device\'s settings)'));
      await tester.pump();
      expect(find.textContaining('Never ask lets every program'), findsNothing);

      await tester.tap(saveButton());
      await tester.pump();
      expect(saves.single.sshDefaultApproval, SshVaultApprovalDefault.eachDevice);

      VaultSettings.apply(file, saves.single);
      expect(file.body.meta.customData['KeeVault.SshAgent.DefaultApproval']?.value, 'device');
      expect(
        SshAgentVaultSettings.approvalSettings(file, deviceDefault: SshApprovalDefault.askEveryTime).defaultMode,
        SshApprovalDefault.askEveryTime,
      );
    });
  });
}
