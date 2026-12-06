// The SSH config block, Git signing and SSH_AUTH_SOCK helpers. The helpers are replaced by a fake that records every
// command and file request, so nothing runs and no file is written.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/ssh_agent/app/config_snippets.dart';
import 'package:keevault/ssh_agent/app/ssh_helpers_base.dart';
import 'package:keevault/ssh_agent/keeagent/keevault_ssh_policy.dart';
import 'package:keevault/widgets/ssh_agent/auth_sock_helpers.dart';
import 'package:keevault/widgets/ssh_agent/git_signing_dialog.dart';
import 'package:keevault/widgets/ssh_agent/helpers.dart';
import 'package:material_ui/material_ui.dart';

import 'key_dialog_support.dart';

/// Records every run and every file request. [exitCodes] gives the exit code for a command, by its arguments.
class FakeSshHelpers implements SshHelpers {
  FakeSshHelpers({
    this.home = '/home/tester',
    this.systemd = false,
    this.macOS = false,
    this.windows = false,
    this.exitCodeFor,
  });

  final String? home;
  final bool systemd;
  final bool macOS;
  final bool windows;
  final int? Function(List<String> arguments)? exitCodeFor;

  final List<({String executable, List<String> arguments})> runs = [];
  final List<String> calls = [];

  @override
  Future<SshHelperEnvironment> environment() async =>
      SshHelperEnvironment(homeDirectory: home, systemdUserSession: systemd, macOS: macOS, windows: windows);

  @override
  Future<int?> run(String executable, List<String> arguments) async {
    runs.add((executable: executable, arguments: arguments));
    return exitCodeFor?.call(arguments) ?? 0;
  }

  @override
  Future<OwnedFileState> environmentDState(String home) async => OwnedFileState.absent;

  @override
  Future<OwnedFileOutcome> writeEnvironmentD(String home, String socketPath) async {
    calls.add('writeEnvironmentD $home $socketPath');
    return OwnedFileOutcome.written;
  }

  @override
  Future<OwnedFileOutcome> removeEnvironmentD(String home) async => OwnedFileOutcome.absent;

  @override
  Future<OwnedFileState> launchAgentState(String home) async => OwnedFileState.absent;

  @override
  Future<OwnedFileOutcome> writeLaunchAgent(String home, String socketPath) async => OwnedFileOutcome.written;

  @override
  Future<OwnedFileOutcome> removeLaunchAgent(String home) async => OwnedFileOutcome.absent;
}

/// The entry with the key vector (the username is set on it, as the section reads it).
const _keyName = 'id_ed25519';

KdbxEntry _entry(KdbxFile file, {String username = ''}) {
  final entry = keyTestEntry(
    file,
    attachments: {_keyName: vectorBytes('openssh/ed25519-256_plain')},
    settings: keyAllowedSettings,
  );
  entry.setString(KdbxKeyCommon.USER_NAME, PlainValue(username));
  return entry;
}

String _publicLine() => vectorText('openssh/ed25519-256_plain.pub').trim();

/// A SelectableText with exactly [text], as the dialogs show their commands.
Finder selectable(String text) => find.byWidgetPredicate((w) => w is SelectableText && w.data == text);

Future<void> _tapFinder(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder.last);
  await tester.pumpAndSettle();
  await tester.tap(finder.last);
  await tester.pumpAndSettle();
}

/// A page with a button that opens the Git dialog for the key, with the fake helpers installed.
Widget _gitPage({required String username}) => MaterialApp(
  localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
  supportedLocales: S.supportedLocales,
  home: Scaffold(
    body: Builder(
      builder: (context) => Center(
        child: ElevatedButton(
          onPressed: () => showGitSigningDialog(
            context,
            keyName: _keyName,
            authorizedKeysLine: _publicLine(),
            defaultEmail: username,
          ),
          child: const Text('open'),
        ),
      ),
    ),
  ),
);

void main() {
  late PlatformCapabilities original;
  late FakeSshHelpers helpers;
  late FakeClipboard clipboard;
  late FakeFileExporter exporter;
  late SshHelpers originalHelpers;

  void installHelpers(FakeSshHelpers fake) {
    helpers = fake;
    sshHelpers = fake;
  }

  setUp(() {
    original = PlatformCapabilities.current;
    originalHelpers = sshHelpers;
    clipboard = FakeClipboard();
    exporter = FakeFileExporter();
    installKeyDialogFakes(exporter: exporter, clipboard: clipboard);
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isLinux: true);
    installHelpers(FakeSshHelpers());
  });

  tearDown(() {
    PlatformCapabilities.current = original;
    sshHelpers = originalHelpers;
    restoreKeyDialogFakes();
  });

  group('host names', () {
    testWidgets('adding a host writes it to the draft policy', (tester) async {
      final file = keyTestFile();
      final cubit = EntryCubit()..startEditing(_entry(file));
      await tester.pumpWidget(keySectionPage(cubit));
      await openKeySection(tester);

      await tester.enterText(find.byKey(const ValueKey('ssh-hosts-field')), 'github.com');
      await _tapFinder(tester, find.byKey(const ValueKey('ssh-hosts-add')));

      expect(editedEntry(cubit).ssh.policy.hosts, ['github.com']);
      expect(editedEntry(cubit).isDirty, isTrue);
    });

    testWidgets('a removed host leaves the draft policy', (tester) async {
      final file = keyTestFile();
      final cubit = EntryCubit()..startEditing(_entry(file));
      cubit.setSshPolicy(const KeeVaultSshPolicy(hosts: ['a.example', 'b.example']));
      await tester.pumpWidget(keySectionPage(cubit));
      await openKeySection(tester);

      final chip = find.widgetWithText(Chip, 'a.example');
      await _tapFinder(tester, find.descendant(of: chip, matching: find.byIcon(Icons.cancel)));

      expect(editedEntry(cubit).ssh.policy.hosts, ['b.example']);
    });

    testWidgets('an invalid pattern is refused, with a message, and the draft is unchanged', (tester) async {
      final file = keyTestFile();
      final cubit = EntryCubit()..startEditing(_entry(file));
      await tester.pumpWidget(keySectionPage(cubit));
      await openKeySection(tester);
      final str = strings(tester);

      for (final bad in ['two words', '"quoted"', r'back\slash']) {
        await tester.enterText(find.byKey(const ValueKey('ssh-hosts-field')), bad);
        await _tapFinder(tester, find.byKey(const ValueKey('ssh-hosts-add')));
        expect(find.text(str.sshAgentHostsInvalid), findsOneWidget, reason: bad);
      }
      expect(editedEntry(cubit).ssh.policy.hosts, isEmpty);
    });

    testWidgets('the config block button needs at least one host', (tester) async {
      final file = keyTestFile();
      final cubit = EntryCubit()..startEditing(_entry(file));
      await tester.pumpWidget(keySectionPage(cubit));
      await openKeySection(tester);
      final str = strings(tester);

      final button = find.widgetWithText(OutlinedButton, str.sshAgentHelperConfigButton);
      expect(tester.widget<OutlinedButton>(button).onPressed, isNull);
      expect(find.text(str.sshAgentHelperConfigNoHosts), findsOneWidget);
    });
  });

  group('config block dialog', () {
    testWidgets('shows the block for the hosts, copies it, and says there is no agent', (tester) async {
      final file = keyTestFile();
      final cubit = EntryCubit()..startEditing(_entry(file));
      cubit.setSshPolicy(const KeeVaultSshPolicy(hosts: ['github.com']));
      await tester.pumpWidget(keySectionPage(cubit));
      await openKeySection(tester);
      final str = strings(tester);

      await _tapFinder(tester, find.text(str.sshAgentHelperConfigButton));
      final expected = sshConfigBlockForKey(hosts: ['github.com'], publicKeyPath: '~/.ssh/$_keyName.pub');
      expect(expected, 'Host github.com\n  IdentityFile "~/.ssh/id_ed25519.pub"\n  IdentitiesOnly yes');
      expect(find.byKey(const ValueKey('ssh-config-block')), findsOneWidget);
      expect(tester.widget<SelectableText>(find.byKey(const ValueKey('ssh-config-block'))).data, expected);
      expect(find.text(str.sshAgentHelperConfigNoAgent), findsOneWidget);
      expect(find.text(str.sshAgentHelperConfigSaveFirst('~/.ssh/$_keyName.pub')), findsOneWidget);

      await _tapFinder(tester, find.byKey(const ValueKey('ssh-config-block-copy')));
      expect(clipboard.content, expected);
    });

    testWidgets('on web the block has no IdentityAgent and a note says the desktop app runs the agent', (tester) async {
      PlatformCapabilities.current = PlatformCapabilities.forPlatform(isWeb: true);
      final file = keyTestFile();
      final cubit = EntryCubit()..startEditing(_entry(file));
      cubit.setSshPolicy(const KeeVaultSshPolicy(hosts: ['github.com']));
      await tester.pumpWidget(keySectionPage(cubit));
      await openKeySection(tester);
      final str = strings(tester);

      await _tapFinder(tester, find.text(str.sshAgentHelperConfigButton));
      final block = tester.widget<SelectableText>(find.byKey(const ValueKey('ssh-config-block'))).data!;
      expect(block, isNot(contains('IdentityAgent')));
      expect(find.text(str.sshAgentHelperConfigWebNote), findsOneWidget);
    });
  });

  group('Git signing dialog', () {
    testWidgets('Linux: shows the allowed signers line and the commands, with no Windows programs', (tester) async {
      PlatformCapabilities.current = PlatformCapabilities.forPlatform(isLinux: true);
      await tester.pumpWidget(_gitPage(username: 'me@example.com'));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final str = strings(tester);

      expect(find.text(str.sshAgentGitTitle), findsOneWidget);
      expect(selectable('me@example.com ${_publicLine()}'), findsOneWidget);
      expect(selectable('git config --global gpg.format ssh'), findsOneWidget);
      expect(selectable('git config --global user.signingkey /home/tester/.ssh/$_keyName.pub'), findsOneWidget);
      expect(
        selectable('git config --global gpg.ssh.allowedSignersFile /home/tester/.ssh/allowed_signers'),
        findsOneWidget,
      );
      expect(find.textContaining('core.sshCommand'), findsNothing);
      expect(selectable('git config --global commit.gpgsign true'), findsNothing);
    });

    testWidgets('Windows: also points core.sshCommand and gpg.ssh.program at System32', (tester) async {
      PlatformCapabilities.current = PlatformCapabilities.forPlatform(isWindows: true);
      installHelpers(FakeSshHelpers(home: 'C:/Users/tester', windows: true));
      await tester.pumpWidget(_gitPage(username: ''));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(selectable('git config --global core.sshCommand C:/Windows/System32/OpenSSH/ssh.exe'), findsOneWidget);
      expect(
        selectable('git config --global gpg.ssh.program C:/Windows/System32/OpenSSH/ssh-keygen.exe'),
        findsOneWidget,
      );
    });

    testWidgets('an email that is not valid is flagged and the signers file cannot be saved', (tester) async {
      await tester.pumpWidget(_gitPage(username: 'not an email'));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final str = strings(tester);

      expect(find.text(str.sshAgentGitEmailInvalid), findsOneWidget);
      final save = find.widgetWithText(OutlinedButton, str.sshAgentGitSaveSigners);
      expect(tester.widget<OutlinedButton>(save).onPressed, isNull);
    });

    testWidgets('save allowed signers goes through the file saver with the line', (tester) async {
      await tester.pumpWidget(_gitPage(username: 'me@example.com'));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final str = strings(tester);

      await _tapFinder(tester, find.text(str.sshAgentGitSaveSigners));

      expect(exporter.saved, hasLength(1));
      expect(exporter.saved.single.fileName, 'allowed_signers');
      expect(utf8.decode(exporter.saved.single.data), 'me@example.com ${_publicLine()}\n');
    });

    testWidgets('Run shows the commands, then runs exactly those commands, and reports exit codes', (tester) async {
      PlatformCapabilities.current = PlatformCapabilities.forPlatform(isLinux: true);
      await tester.pumpWidget(_gitPage(username: 'me@example.com'));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final str = strings(tester);

      await _tapFinder(tester, find.text(str.sshAgentGitRun));
      // The confirmation lists the same commands the dialog shows
      expect(find.textContaining('git config --global gpg.format ssh'), findsWidgets);
      await _tapFinder(tester, find.text(str.sshAgentGitRunAction));

      expect(helpers.runs.map((r) => r.executable).toSet(), {'git'});
      expect(helpers.runs.map((r) => r.arguments).toList(), [
        ['config', '--global', 'gpg.format', 'ssh'],
        ['config', '--global', 'user.signingkey', '/home/tester/.ssh/$_keyName.pub'],
        ['config', '--global', 'gpg.ssh.allowedSignersFile', '/home/tester/.ssh/allowed_signers'],
      ]);
      expect(find.text(str.sshAgentGitResultCode(0)), findsNWidgets(3));
    });

    testWidgets('Run with commit signing adds commit.gpgsign only when the box is ticked', (tester) async {
      PlatformCapabilities.current = PlatformCapabilities.forPlatform(isLinux: true);
      await tester.pumpWidget(_gitPage(username: 'me@example.com'));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final str = strings(tester);

      await _tapFinder(tester, find.text(str.sshAgentGitAlsoSign));
      await _tapFinder(tester, find.text(str.sshAgentGitRun));
      await _tapFinder(tester, find.text(str.sshAgentGitRunAction));

      expect(helpers.runs.last.arguments, ['config', '--global', 'commit.gpgsign', 'true']);
    });

    testWidgets('Undo unsets the keys the run set, and only those that succeeded', (tester) async {
      PlatformCapabilities.current = PlatformCapabilities.forPlatform(isLinux: true);
      installHelpers(FakeSshHelpers(exitCodeFor: (arguments) => arguments[2] == 'user.signingkey' ? 1 : 0));
      await tester.pumpWidget(_gitPage(username: 'me@example.com'));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final str = strings(tester);

      await _tapFinder(tester, find.text(str.sshAgentGitRun));
      await _tapFinder(tester, find.text(str.sshAgentGitRunAction));
      expect(find.text(str.sshAgentGitResultCode(1)), findsOneWidget);

      helpers.runs.clear();
      await _tapFinder(tester, find.text(str.sshAgentGitUndo));

      expect(helpers.runs.map((r) => r.arguments).toList(), [
        ['config', '--global', '--unset', 'gpg.format'],
        ['config', '--global', '--unset', 'gpg.ssh.allowedSignersFile'],
      ]);
      expect(find.text(str.sshAgentGitUndo), findsNothing);
    });

    testWidgets('cancelling the confirmation runs nothing', (tester) async {
      PlatformCapabilities.current = PlatformCapabilities.forPlatform(isLinux: true);
      await tester.pumpWidget(_gitPage(username: 'me@example.com'));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      final str = strings(tester);

      await _tapFinder(tester, find.text(str.sshAgentGitRun));
      await _tapFinder(tester, find.text(str.alertCancel));

      expect(helpers.runs, isEmpty);
    });

    testWidgets('the Run button is absent where the platform has no agent', (tester) async {
      PlatformCapabilities.current = PlatformCapabilities.forPlatform(isWeb: true);
      await tester.pumpWidget(_gitPage(username: 'me@example.com'));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text(strings(tester).sshAgentGitRun), findsNothing);
    });
  });

  group('SSH_AUTH_SOCK helpers', () {
    Widget page(String path) => MaterialApp(
      localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
      supportedLocales: S.supportedLocales,
      home: Scaffold(body: SshAuthSockHelpers(path: path)),
    );

    testWidgets('systemd: setting writes the environment.d file for the socket, after confirmation', (tester) async {
      installHelpers(FakeSshHelpers(systemd: true));
      await tester.pumpWidget(page('/home/tester/.keevault/agent.sock'));
      await tester.pumpAndSettle();
      final str = strings(tester);

      await _tapFinder(tester, find.text(str.sshAgentHelperSystemdTitle));
      expect(find.textContaining('SSH_AUTH_SOCK=/home/tester/.keevault/agent.sock'), findsOneWidget);
      await _tapFinder(tester, find.text(str.sshAgentHelperWriteAction));

      expect(helpers.calls, ['writeEnvironmentD /home/tester /home/tester/.keevault/agent.sock']);
    });

    testWidgets('Windows: shows the setx command to copy and runs nothing', (tester) async {
      installHelpers(FakeSshHelpers(windows: true, home: 'C:/Users/tester'));
      await tester.pumpWidget(page(r'\\.\pipe\keevault.tester.ssh-agent'));
      await tester.pumpAndSettle();

      expect(selectableOrText(r'setx SSH_AUTH_SOCK \\.\pipe\keevault.tester.ssh-agent'), findsOneWidget);
      expect(helpers.runs, isEmpty);
      expect(helpers.calls, isEmpty);
    });
  });
}

/// A SelectableText or Text with exactly [text].
Finder selectableOrText(String text) =>
    find.byWidgetPredicate((w) => (w is SelectableText && w.data == text) || (w is Text && w.data == text));
