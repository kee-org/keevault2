import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/kprpc/app/kprpc_settings.dart';
import 'package:keevault/kprpc/kprpc_controller.dart';
import 'package:keevault/kprpc/transport/event_session.dart';
import 'package:keevault/widgets/kee/kee_settings.dart';
import 'package:keevault/widgets/kee/kee_status_icon.dart';
import 'package:material_ui/material_ui.dart';

import '../app/kprpc_app_test_support.dart';
import 'kee_ui_test_support.dart';

const _notDetectedBody =
    'Kee was not found in this browser, or it is an older version that cannot connect to Kee Vault. Install or update '
    'Kee from one of these links, then reload this page and keep it open.';
const _needsUpdateBody =
    'This version of Kee is too old to connect to Kee Vault. Update Kee from one of these links, then reload this page.';
const _advice =
    "Keep Kee Vault open in a pinned tab or as an installed app. In Chrome you can also add this site to 'Always keep these sites active'.";

Widget _page(Widget group) => Scaffold(
  body: SettingsScreen(title: 'Settings', children: [group]),
);

void main() {
  late PlatformCapabilities original;

  setUp(() async {
    await setUpKeeUi();
    original = PlatformCapabilities.current;
  });

  tearDown(() => PlatformCapabilities.current = original);

  group('the web settings', () {
    final cases = <KeeConnectionState, String>{
      KeeConnectionState.inactive:
          'Another Kee Vault tab is connected to Kee. Kee Vault uses Kee in one tab at a time.',
      KeeConnectionState.waiting: 'Looking for Kee in this browser.',
      KeeConnectionState.notDetected: _notDetectedBody,
      KeeConnectionState.needsUpdate: _needsUpdateBody,
      KeeConnectionState.enabled: 'Connecting to Kee.',
      KeeConnectionState.connected: 'Connected to Kee.',
    };

    for (final entry in cases.entries) {
      testWidgets('shows the status for ${entry.key.name}', (tester) async {
        final controller = FakeKeeController(connection: entry.key);
        await tester.pumpWidget(withKee(controller, _page(const KeeWebSettingsGroup())));
        await tester.pumpAndSettle();
        expect(find.text(entry.value), findsOneWidget);
        expect(find.text(_advice), findsOneWidget);
      });
    }

    testWidgets('the status follows the connection without reopening the screen', (tester) async {
      final controller = FakeKeeController(connection: KeeConnectionState.waiting);
      await tester.pumpWidget(withKee(controller, _page(const KeeWebSettingsGroup())));
      await tester.pumpAndSettle();
      expect(find.text('Looking for Kee in this browser.'), findsOneWidget);

      controller.connectionState.value = KeeConnectionState.connected;
      await tester.pumpAndSettle();
      expect(find.text('Connected to Kee.'), findsOneWidget);
      expect(find.text('Looking for Kee in this browser.'), findsNothing);
    });

    testWidgets('store links are offered when Kee needs updating', (tester) async {
      final controller = FakeKeeController(connection: KeeConnectionState.needsUpdate);
      await tester.pumpWidget(withKee(controller, _page(const KeeWebSettingsGroup())));
      await tester.pumpAndSettle();
      expect(find.text('Chrome, Edge, Brave and other Chromium browsers'), findsOneWidget);
      expect(find.text('Firefox'), findsOneWidget);
    });

    testWidgets('install links are offered only when Kee was not detected or needs updating', (tester) async {
      final controller = FakeKeeController(connection: KeeConnectionState.notDetected);
      await tester.pumpWidget(withKee(controller, _page(const KeeWebSettingsGroup())));
      await tester.pumpAndSettle();
      expect(find.text('Chrome, Edge, Brave and other Chromium browsers'), findsOneWidget);
      expect(find.text('Firefox'), findsOneWidget);
      expect(find.text('Tutorial'), findsOneWidget);

      controller.connectionState.value = KeeConnectionState.connected;
      await tester.pumpAndSettle();
      expect(find.text('Chrome, Edge, Brave and other Chromium browsers'), findsNothing);
      expect(find.text('Firefox'), findsNothing);
    });

    testWidgets('before the controller starts, the section says so', (tester) async {
      await tester.pumpWidget(withKee(null, _page(const KeeWebSettingsGroup())));
      await tester.pumpAndSettle();
      expect(find.text('Starting the connection to Kee.'), findsOneWidget);
    });
  });

  group('the desktop settings', () {
    testWidgets('the status of the server', (tester) async {
      final cases = <KprpcServerState, String>{
        const KprpcServerState(
          status: KprpcServerStatus.running,
          port: 12546,
          authorisedSessions: 2,
          keyStore: KprpcKeyStorePersistence.persistent,
        ): 'Listening on port 12546. Connected Kee clients: 2.',
        const KprpcServerState(
          status: KprpcServerStatus.portConflict,
          port: 12546,
          authorisedSessions: 0,
          keyStore: KprpcKeyStorePersistence.persistent,
        ): 'Port 12546 is used by another program, probably KeePass with KeePassRPC. Close that program, or choose another port.',
        const KprpcServerState(
          status: KprpcServerStatus.failed,
          port: 12546,
          authorisedSessions: 0,
          keyStore: KprpcKeyStorePersistence.persistent,
        ): 'Kee Vault could not start the connection for Kee.',
        FakeKeeController.stoppedServer: 'Off. Kee cannot connect to Kee Vault.',
      };
      for (final entry in cases.entries) {
        final controller = FakeKeeController(server: entry.key);
        await tester.pumpWidget(withKee(controller, _page(const KeeDesktopSettingsGroup())));
        await tester.pumpAndSettle();
        expect(find.text(entry.value), findsOneWidget, reason: entry.key.status.name);
      }
    });

    testWidgets('without a secure store the memory-only notice is shown while the server runs', (tester) async {
      const notice =
          "Your system has no secure storage for Kee's connection keys, so Kee must be connected again each time Kee Vault starts.";
      final memoryOnly = FakeKeeController(
        server: const KprpcServerState(
          status: KprpcServerStatus.running,
          port: 12546,
          authorisedSessions: 0,
          keyStore: KprpcKeyStorePersistence.memoryOnly,
        ),
      );
      await tester.pumpWidget(withKee(memoryOnly, _page(const KeeDesktopSettingsGroup())));
      await tester.pumpAndSettle();
      expect(find.text(notice), findsOneWidget);

      final persistent = FakeKeeController(
        server: const KprpcServerState(
          status: KprpcServerStatus.running,
          port: 12546,
          authorisedSessions: 0,
          keyStore: KprpcKeyStorePersistence.persistent,
        ),
      );
      await tester.pumpWidget(withKee(persistent, _page(const KeeDesktopSettingsGroup())));
      await tester.pumpAndSettle();
      expect(find.text(notice), findsNothing);
    });

    testWidgets('the switch restarts the server', (tester) async {
      final controller = FakeKeeController();
      await tester.pumpWidget(withKee(controller, _page(const KeeDesktopSettingsGroup())));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Connect Kee to Kee Vault'));
      await tester.pumpAndSettle();
      expect(controller.restarts, 1);
    });

    testWidgets('the port must be from 1024 to 65535, and a valid port restarts the server', (tester) async {
      final controller = FakeKeeController();
      await tester.pumpWidget(withKee(controller, _page(const KeeDesktopSettingsGroup())));
      await tester.pumpAndSettle();
      expect(find.text('Kee must use the same port. The default is 12546.'), findsOneWidget);

      // The tile opens its dialog from the middle of the row.
      await tester.tapAt(tester.getCenter(find.text('Port')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText).last, '80');
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a port number from 1024 to 65535.'), findsOneWidget);
      expect(controller.restarts, 0);

      await tester.enterText(find.byType(EditableText).last, '2000');
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(controller.restarts, 1);
      expect(Settings.getValue<String>(kprpcServerPortSettingKey), '2000');
    });

    testWidgets('the paired clients can be revoked after a confirmation', (tester) async {
      final controller = FakeKeeController(clients: [pairedClient()]);
      await tester.pumpWidget(withKee(controller, _page(const KeeDesktopSettingsGroup())));
      await tester.pumpAndSettle();
      expect(find.text('Kee in Chrome'), findsOneWidget);
      expect(find.textContaining('Expires'), findsOneWidget);

      // Cancel keeps the client. The passkey switch sits above the paired clients, so the Revoke button can be below the
      // test viewport: scroll it into view first.
      await tester.ensureVisible(find.widgetWithText(TextButton, 'Revoke'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Revoke'));
      await tester.pumpAndSettle();
      expect(
        find.text('Revoke ‘Kee in Chrome’? Kee will have to be connected again before it can use Kee Vault.'),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      expect(controller.revoked, isEmpty);

      // Confirm revokes and the list is read again.
      await tester.ensureVisible(find.widgetWithText(TextButton, 'Revoke'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Revoke'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Revoke').last);
      await tester.pumpAndSettle();
      expect(controller.revoked, ['user-1']);
      expect(find.text('Kee in Chrome'), findsNothing);
      expect(find.text('No Kee client is paired with Kee Vault.'), findsOneWidget);
    });
  });

  group('the settings source', () {
    testWidgets('the port saved by the settings screen as text is read', (tester) async {
      const source = FlutterKprpcSettingsSource();
      expect(source.serverPort, kprpcServerPortDefault);
      await Settings.setValue<String>(kprpcServerPortSettingKey, '2000');
      expect(source.serverPort, 2000);
      await Settings.setValue<String>(kprpcServerPortSettingKey, 'nonsense');
      expect(source.serverPort, kprpcServerPortDefault);
      await Settings.setValue<String>(kprpcServerPortSettingKey, '70000');
      expect(source.serverPort, kprpcServerPortDefault);
    });
  });

  group('the status menu item', () {
    late AppTestHarness h;

    setUp(() async {
      h = await AppTestHarness.create();
      h.vault.setState(VaultLoaded(h.vaultFor(h.newFile())));
    });

    tearDown(() => h.dispose());

    // The item opens the settings, which need the vault
    Widget menuItem() => BlocProvider<VaultCubit>.value(
      value: h.vault,
      child: const Scaffold(body: KeeStatusMenuItem()),
    );

    testWidgets('it shows nothing until the controller has started', (tester) async {
      await tester.pumpWidget(withKee(null, menuItem()));
      await tester.pumpAndSettle();
      expect(find.byType(ListTile), findsNothing);
    });

    testWidgets('web: each state has a labelled icon, and inactive shows none', (tester) async {
      PlatformCapabilities.current = PlatformCapabilities.forPlatform(isWeb: true);
      final controller = FakeKeeController(connection: KeeConnectionState.connected);
      await tester.pumpWidget(withKee(controller, menuItem()));
      await tester.pumpAndSettle();
      expect(find.text('Connected to Kee'), findsOneWidget);

      controller.connectionState.value = KeeConnectionState.notDetected;
      await tester.pumpAndSettle();
      expect(find.text('Kee was not found in this browser, or needs to be updated'), findsOneWidget);

      controller.connectionState.value = KeeConnectionState.needsUpdate;
      await tester.pumpAndSettle();
      expect(find.text('Kee needs to be updated'), findsOneWidget);

      controller.connectionState.value = KeeConnectionState.waiting;
      await tester.pumpAndSettle();
      expect(find.text('Waiting for Kee'), findsOneWidget);

      controller.connectionState.value = KeeConnectionState.inactive;
      await tester.pumpAndSettle();
      expect(find.byType(ListTile), findsNothing);
    });

    testWidgets('desktop: the server state drives the icon', (tester) async {
      PlatformCapabilities.current = PlatformCapabilities.forPlatform(isWindows: true);
      final controller = FakeKeeController(
        server: const KprpcServerState(
          status: KprpcServerStatus.running,
          port: 12546,
          authorisedSessions: 0,
          keyStore: KprpcKeyStorePersistence.persistent,
        ),
      );
      await tester.pumpWidget(withKee(controller, menuItem()));
      await tester.pumpAndSettle();
      expect(find.text('Waiting for Kee'), findsOneWidget);

      controller.serverState.value = const KprpcServerState(
        status: KprpcServerStatus.running,
        port: 12546,
        authorisedSessions: 1,
        keyStore: KprpcKeyStorePersistence.persistent,
      );
      await tester.pumpAndSettle();
      expect(find.text('Connected to Kee'), findsOneWidget);

      controller.serverState.value = const KprpcServerState(
        status: KprpcServerStatus.portConflict,
        port: 12546,
        authorisedSessions: 0,
        keyStore: KprpcKeyStorePersistence.persistent,
      );
      await tester.pumpAndSettle();
      expect(find.text('Kee cannot connect to Kee Vault. Open Settings for details.'), findsOneWidget);
    });

    testWidgets('it can be tapped only while the vault is open', (tester) async {
      PlatformCapabilities.current = PlatformCapabilities.forPlatform(isWeb: true);
      final controller = FakeKeeController(connection: KeeConnectionState.connected);
      await tester.pumpWidget(withKee(controller, menuItem()));
      await tester.pumpAndSettle();
      expect(tester.widget<ListTile>(find.byType(ListTile)).onTap, isNotNull);

      h.vault.lock();
      await tester.pumpAndSettle();
      expect(find.text('Connected to Kee'), findsOneWidget);
      expect(tester.widget<ListTile>(find.byType(ListTile)).onTap, isNull);
    });
  });
}
