import 'package:flutter/services.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/ssh_agent/app/key_registry.dart';
import 'package:keevault/ssh_agent/app/ssh_agent_settings.dart';
import 'package:keevault/ssh_agent/crypto/dart_ssh_signer.dart';
import 'package:keevault/ssh_agent/agent/request_handler.dart';
import 'package:keevault/ssh_agent/ssh_agent_controller.dart';
import 'package:keevault/ssh_agent/ssh_agent_ui_delegate.dart';
import 'package:keevault/ssh_agent/transport/agent_listener.dart';
import 'package:keevault/ssh_agent/transport/socket_paths.dart';
import 'package:keevault/widgets/ssh_agent/snippets.dart';
import 'package:keevault/widgets/ssh_agent/ssh_agent_scope.dart';
import 'package:keevault/widgets/ssh_agent/ssh_agent_settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app/ssh_agent_app_test_support.dart';

const _location = SshAgentSocketLocation(
  path: '/home/user/.keevault/agent.sock',
  displayPath: '~/.keevault/agent.sock',
  flatpak: false,
);

/// A listener that starts (or reports the result it is given) and counts how often it was made.
final class _Listener implements SshAgentListener {
  _Listener(this.result, this.path);

  final SshAgentListenerStartResult result;
  @override
  final String path;
  bool _running = false;

  @override
  Future<SshAgentListenerStartResult> start() async {
    _running = result.isStarted;
    return result;
  }

  @override
  Future<void> stop() async => _running = false;

  @override
  bool get running => _running;
}

Widget _page(Widget group) => MaterialApp(
  localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
  supportedLocales: S.supportedLocales,
  home: Scaffold(
    body: SettingsScreen(title: 'Settings', children: [group]),
  ),
);

/// Puts [controller] into the scope, as the app does once the controller has started.
Widget _withAgent(SshAgentController? controller, Widget child) {
  final holder = ValueNotifier<SshAgentController?>(controller);
  return SshAgentScope(holder: holder, child: _page(child));
}

/// The settings screen is a long list: the test view is tall enough that taps land on the rows.
void _tall(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

void main() {
  late PlatformCapabilities original;
  late FakeSshAgentVaultPort port;
  late SshKeyRegistry registry;
  late int listenersMade;
  late SshAgentController? controller;
  String? copied;

  setUp(() async {
    original = PlatformCapabilities.current;
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isLinux: true);
    await CurrentStrings.load(const Locale('en'));
    SharedPreferences.setMockInitialValues({});
    await Settings.init(cacheProvider: SharePreferenceCache());
    port = FakeSshAgentVaultPort(memoryVault());
    registry = SshKeyRegistry(port: port, signer: DartSshSigner());
    listenersMade = 0;
    controller = null;
    copied = null;
    SystemChannels.platform.setMockMethodCallHandler((call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
      return null;
    });
  });

  tearDown(() {
    controller?.dispose();
    registry.dispose();
    port.dispose();
    SystemChannels.platform.setMockMethodCallHandler(null);
    PlatformCapabilities.current = original;
  });

  /// A controller whose listener starts (or not), with the device settings read from [Settings] as in the app.
  SshAgentController makeController({SshAgentListenerStartStatus status = SshAgentListenerStartStatus.started}) {
    return controller = SshAgentController(
      port: port,
      registry: registry,
      delegate: const SshAgentNoopUiDelegate(),
      settings: const FlutterSshAgentSettingsSource(),
      listenerFactory:
          ({
            required String path,
            required SshAgentRequestHandler handler,
            int maxConnections = 32,
            void Function(String)? log,
            bool pageantPipe = false,
            bool pageantWindow = false,
          }) {
            listenersMade++;
            final result = status == SshAgentListenerStartStatus.started
                ? SshAgentListenerStartResult.started
                : SshAgentListenerStartResult(status);
            return _Listener(result, path);
          },
      locateSocket: () => _location,
    );
  }

  testWidgets('the group is not shown where the platform has no agent', (tester) async {
    _tall(tester);
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isWeb: true);
    await tester.pumpWidget(_withAgent(null, const SshAgentSettingsGroup()));
    await tester.pumpAndSettle();
    expect(find.text('SSH agent'), findsNothing);
    expect(find.text('Serve SSH keys from Kee Vault'), findsNothing);
  });

  testWidgets('before the controller starts, the status says so', (tester) async {
    _tall(tester);
    await tester.pumpWidget(_withAgent(null, const SshAgentSettingsGroup()));
    await tester.pumpAndSettle();
    expect(find.text('SSH agent'), findsOneWidget);
    expect(find.text('Starting the SSH agent.'), findsOneWidget);
    expect(find.byKey(const ValueKey('ssh-agent-socket-path')), findsNothing);
  });

  testWidgets('a running agent shows its socket path, and the snippets use it', (tester) async {
    _tall(tester);
    await tester.runAsync(() async {
      await Settings.setValue<bool>(sshAgentEnabledSettingKey, true);
    });
    final agent = makeController();
    await tester.runAsync(agent.start);
    await tester.pumpWidget(_withAgent(agent, const SshAgentSettingsGroup()));
    await tester.pumpAndSettle();

    expect(find.text('Listening on ~/.keevault/agent.sock.'), findsOneWidget);
    expect(find.byKey(const ValueKey('ssh-agent-socket-path')), findsOneWidget);
    expect(find.text(sshAllHostsSnippet('~/.keevault/agent.sock')), findsOneWidget);
    expect(find.text(sshHostSnippet('~/.keevault/agent.sock')), findsOneWidget);
    // The shell line uses the real absolute path
    expect(find.text('export SSH_AUTH_SOCK="/home/user/.keevault/agent.sock"'), findsOneWidget);
  });

  testWidgets('the copy button for the path puts the display path on the clipboard', (tester) async {
    _tall(tester);
    await tester.runAsync(() async {
      await Settings.setValue<bool>(sshAgentEnabledSettingKey, true);
    });
    final agent = makeController();
    await tester.runAsync(agent.start);
    await tester.pumpWidget(_withAgent(agent, const SshAgentSettingsGroup()));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('ssh-agent-copy-path')));
    await tester.pumpAndSettle();
    expect(copied, '~/.keevault/agent.sock');
    expect(find.text('Copied.'), findsOneWidget);
  });

  testWidgets('each snippet copies exactly its text', (tester) async {
    _tall(tester);
    await tester.runAsync(() async {
      await Settings.setValue<bool>(sshAgentEnabledSettingKey, true);
    });
    final agent = makeController();
    await tester.runAsync(agent.start);
    await tester.pumpWidget(_withAgent(agent, const SshAgentSettingsGroup()));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('ssh-agent-copy-snippet-all-hosts')));
    await tester.pumpAndSettle();
    expect(copied, sshAllHostsSnippet('~/.keevault/agent.sock'));

    await tester.tap(find.byKey(const ValueKey('ssh-agent-copy-snippet-one-host')));
    await tester.pumpAndSettle();
    expect(copied, sshHostSnippet('~/.keevault/agent.sock'));

    await tester.tap(find.byKey(const ValueKey('ssh-agent-copy-snippet-shell')));
    await tester.pumpAndSettle();
    expect(copied, 'export SSH_AUTH_SOCK="/home/user/.keevault/agent.sock"');
  });

  testWidgets('a conflict is shown as a problem with the path, and no snippets', (tester) async {
    _tall(tester);
    await tester.runAsync(() => Settings.setValue<bool>(sshAgentEnabledSettingKey, true));
    final agent = makeController(status: SshAgentListenerStartStatus.conflict);
    await tester.runAsync(agent.start);
    await tester.pumpWidget(_withAgent(agent, const SshAgentSettingsGroup()));
    await tester.pumpAndSettle();
    expect(find.textContaining('Another SSH agent is already using /home/user/.keevault/agent.sock.'), findsOneWidget);
    expect(find.byKey(const ValueKey('ssh-agent-copy-path')), findsNothing);
  });

  testWidgets('the enable switch saves the setting and restarts the agent', (tester) async {
    _tall(tester);
    final agent = makeController();
    await tester.runAsync(agent.start);
    await tester.pumpWidget(_withAgent(agent, const SshAgentSettingsGroup()));
    await tester.pumpAndSettle();
    expect(find.text('The SSH agent is off.'), findsOneWidget);
    expect(listenersMade, 0);

    await tester.runAsync(() async {
      await tester.tap(find.text('Serve SSH keys from Kee Vault'));
      await Future<void>.delayed(const Duration(milliseconds: 10));
    });
    await tester.pumpAndSettle();

    expect(Settings.getValue<bool>(sshAgentEnabledSettingKey), isTrue);
    expect(listenersMade, 1, reason: 'the restart started a listener');
    expect(agent.status.value, isA<SshAgentStatusRunning>());
    expect(find.text('Listening on ~/.keevault/agent.sock.'), findsOneWidget);
  });

  test('a socket path is empty (the default) or absolute, and nothing else', () {
    expect(SshAgentSettingsGroup.isValidSocketPath(null), isTrue);
    expect(SshAgentSettingsGroup.isValidSocketPath('  '), isTrue);
    expect(SshAgentSettingsGroup.isValidSocketPath('/tmp/agent.sock'), isTrue);
    expect(SshAgentSettingsGroup.isValidSocketPath(' /tmp/agent.sock '), isTrue);
    expect(SshAgentSettingsGroup.isValidSocketPath('relative/agent.sock'), isFalse);
    expect(SshAgentSettingsGroup.isValidSocketPath('~/agent.sock'), isFalse);
  });

  testWidgets('never ask shows its warning, and the warning goes when another mode is chosen', (tester) async {
    _tall(tester);
    await tester.pumpWidget(_withAgent(null, const SshAgentSettingsGroup()));
    await tester.pumpAndSettle();
    final warning =
        'Never ask lets every program that can reach the socket use your keys without a prompt. '
        'Access is then only restricted by file permissions. Forwarded and unrecognised requests still ask.';
    expect(find.text(warning), findsNothing);

    await tester.runAsync(() async {
      await tester.tap(find.text('Never ask'));
      await Future<void>.delayed(const Duration(milliseconds: 10));
    });
    await tester.pumpAndSettle();
    expect(find.text(warning), findsOneWidget);
    expect(Settings.getValue<String>(sshAgentApprovalModeSettingKey), 'never-ask');

    await tester.runAsync(() async {
      await tester.tap(find.text('Ask every time'));
      await Future<void>.delayed(const Duration(milliseconds: 10));
    });
    await tester.pumpAndSettle();
    expect(find.text(warning), findsNothing);
  });

  testWidgets('the close-hides and list-while-locked settings are offered', (tester) async {
    _tall(tester);
    await tester.pumpWidget(_withAgent(null, const SshAgentSettingsGroup()));
    await tester.pumpAndSettle();
    expect(find.text('Closing the window keeps the agent running'), findsOneWidget);
    expect(find.text('Answer with no keys'), findsWidgets);
    expect(find.text('Ask to unlock first'), findsWidgets);
  });

  testWidgets('the use-notification switch is on by default and turning it off saves the setting', (tester) async {
    _tall(tester);
    await tester.pumpWidget(_withAgent(null, const SshAgentSettingsGroup()));
    await tester.pumpAndSettle();
    expect(const FlutterSshAgentSettingsSource().notifyUse, isTrue);
    expect(find.text('Notify when a vault key is used'), findsOneWidget);

    await tester.tap(find.text('Notify when a vault key is used'));
    await tester.pumpAndSettle();

    expect(Settings.getValue<bool>(sshAgentNotifyUseSettingKey), isFalse);
    expect(const FlutterSshAgentSettingsSource().notifyUse, isFalse);
  });

  testWidgets('the Pageant switches are offered on Windows, off by default, and saved when changed', (tester) async {
    _tall(tester);
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isWindows: true);
    await tester.pumpWidget(_withAgent(null, const SshAgentSettingsGroup()));
    await tester.pumpAndSettle();
    const pipe = 'Serve PuTTY\'s Pageant pipe';
    const window = 'Serve the Pageant window (older PuTTY, WinSCP)';
    expect(find.text(pipe), findsOneWidget);
    expect(find.text(window), findsOneWidget);
    expect(const FlutterSshAgentSettingsSource().pageantPipe, isFalse);
    expect(const FlutterSshAgentSettingsSource().pageantWindow, isFalse);

    await tester.runAsync(() async {
      await tester.tap(find.text(pipe));
      await Future<void>.delayed(const Duration(milliseconds: 10));
    });
    await tester.pumpAndSettle();

    expect(Settings.getValue<bool>(sshAgentPageantPipeSettingKey), isTrue);
    expect(const FlutterSshAgentSettingsSource().pageantPipe, isTrue);
    expect(const FlutterSshAgentSettingsSource().pageantWindow, isFalse, reason: 'the other switch is unchanged');
  });

  testWidgets('the Pageant switches are not offered where the platform has no Pageant', (tester) async {
    _tall(tester);
    await tester.pumpWidget(_withAgent(null, const SshAgentSettingsGroup()));
    await tester.pumpAndSettle();
    expect(find.text('Serve PuTTY\'s Pageant pipe'), findsNothing);
    expect(find.text('Serve the Pageant window (older PuTTY, WinSCP)'), findsNothing);
  });

  testWidgets('on the web the agent group is one line that says where the agent is', (tester) async {
    _tall(tester);
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isWeb: true);
    await tester.pumpWidget(_page(const SshAgentWebNoteGroup()));
    await tester.pumpAndSettle();
    expect(find.text('SSH agent'), findsOneWidget);
    expect(find.text('The SSH agent needs the Kee Vault desktop app'), findsOneWidget);
    expect(find.text('Serve SSH keys from Kee Vault'), findsNothing);
  });
}
