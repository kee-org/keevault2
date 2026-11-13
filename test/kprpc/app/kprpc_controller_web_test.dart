import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/kprpc/kprpc_controller.dart';
import 'package:keevault/kprpc/kprpc_features.dart';
import 'package:keevault/kprpc/transport/event_session.dart';
import 'package:keevault/vault_backend/user.dart';
import 'package:keevault/web/tab_coordinator.dart';

import 'kprpc_app_test_support.dart';

// The web controller: the event session, its activation by the tab role, tokens, signals and the requests the extension
// sends to the app.

void main() {
  late PlatformCapabilities original;
  late AppTestHarness h;
  late RecordingUiDelegate ui;
  late FakeKeeAddonBridge bridge;
  late KprpcController controller;
  late FakeTicker ticker;
  late int packageReads;
  late bool packageFails;

  setUp(() async {
    ticker = FakeTicker();
    packageReads = 0;
    packageFails = false;
    h = await AppTestHarness.create();
    original = PlatformCapabilities.current;
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isWeb: true);
    ui = RecordingUiDelegate();
    bridge = FakeKeeAddonBridge();
  });

  tearDown(() {
    controller.dispose();
    h.dispose();
    PlatformCapabilities.current = original;
  });

  KprpcController build({TabCoordinator? tabs, Future<void>? tabsStarted}) => controller = KprpcController(
    vaultCubit: h.vault,
    accountCubit: h.account,
    entryCubit: h.entry,
    generatorProfilesCubit: h.generator,
    delegate: ui,
    settings: FakeKprpcSettings(),
    tabCoordinator: tabs,
    tabCoordinatorStarted: tabsStarted,
    loadStandardIcons: fakeIcons,
    loadPackageInfo: () async {
      packageReads++;
      if (packageFails) throw StateError('no package information');
      return fakePackageInfo();
    },
    bridgeFactory: () => bridge,
    heartbeatFactory: () => Stream<void>.empty(),
    ticker: ticker.call,
  );

  /// Starts the controller with no tab coordinator, so the session is active at once.
  Future<void> startWeb() async {
    build();
    await controller.start();
    await settle();
  }

  group('activation by the active-tab lock', () {
    test('the session is not activated until the tab coordinator has started and the role is active', () async {
      final platform = FakeTabLockPlatform();
      final tabs = TabCoordinator(platform, yieldToOtherTab: () async => true);
      final started = tabs.start();
      build(tabs: tabs, tabsStarted: started);

      final starting = controller.start();
      await settle();
      expect(bridge.insertCount, 0, reason: 'the tab has not got the lock yet');

      platform.gate.complete();
      await starting;
      expect(bridge.insertCount, 1);
      expect(bridge.magicSpanPresent, isTrue);
    });

    test('a tab that does not hold the lock never activates the session', () async {
      final platform = FakeTabLockPlatform(granted: false);
      final tabs = TabCoordinator(platform, yieldToOtherTab: () async => true);
      final started = tabs.start();
      build(tabs: tabs, tabsStarted: started);

      final starting = controller.start();
      platform.gate.complete();
      await starting;
      await settle();
      expect(tabs.role.value, TabRole.inactive);
      expect(bridge.insertCount, 0);
      expect(controller.connectionState.value, KeeConnectionState.inactive);
    });

    test('the session deactivates when another tab takes the lock', () async {
      final platform = FakeTabLockPlatform();
      final tabs = TabCoordinator(platform, yieldToOtherTab: () async => true);
      final started = tabs.start();
      build(tabs: tabs, tabsStarted: started);

      final starting = controller.start();
      platform.gate.complete();
      await starting;
      expect(bridge.insertCount, 1);

      platform.handles.single.takeAway();
      await settle();
      expect(tabs.role.value, TabRole.inactive);
      expect(bridge.removeCount, 1);
      expect(bridge.magicSpanPresent, isFalse);
    });
  });

  group('the handshake and the connection state', () {
    test('the extension announces itself and the session reaches connected', () async {
      await startWeb();
      bridge.connect();
      await settle();
      expect(controller.connectionState.value, KeeConnectionState.connected);
      expect(bridge.sent.any((m) => m.containsKey('features')), isTrue);
    });
  });

  group('tokens', () {
    test('a signed-out user sends empty tokens on connection', () async {
      await startWeb();
      bridge.connect();
      await settle();
      expect(bridge.sent.where((m) => m.containsKey('tokens')).last, {'tokens': <String, Object?>{}});
    });

    test('a signed-in user sends the client token on connection, on refresh, and empty tokens on sign-out', () async {
      final user = signedInUser('jwt-1');
      h.account.setStateForTest(AccountAuthenticated(user));
      await startWeb();
      bridge.connect();
      await settle();
      expect(bridge.sent.where((m) => m.containsKey('tokens')).last, {
        'tokens': {'client': 'jwt-1'},
      });

      user.tokens!.client = 'jwt-2';
      h.account.setStateForTest(AccountAuthenticated(user));
      await settle();
      expect(bridge.sent.where((m) => m.containsKey('tokens')).last, {
        'tokens': {'client': 'jwt-2'},
      });

      h.account.setStateForTest(AccountChosen(User()));
      await settle();
      expect(bridge.sent.where((m) => m.containsKey('tokens')).last, {'tokens': <String, Object?>{}});
    });

    test('an unchanged token is not sent again', () async {
      final user = signedInUser('jwt-same');
      h.account.setStateForTest(AccountAuthenticated(user));
      await startWeb();
      bridge.connect();
      await settle();
      final before = bridge.sent.where((m) => m.containsKey('tokens')).length;

      h.account.setStateForTest(AccountAuthenticated(user));
      await settle();
      expect(bridge.sent.where((m) => m.containsKey('tokens')).length, before);
    });
  });

  group('the app version (GetApplicationMetadata)', () {
    /// The `keePassVersion` the extension got for the request with [id], or null when there was no reply.
    String? keePassVersionFor(int id) {
      for (final message in bridge.messages) {
        final decoded = jsonDecode(message) as Map<String, dynamic>;
        if (decoded['id'] == id) return (decoded['result'] as Map<String, dynamic>)['keePassVersion'] as String;
      }
      return null;
    }

    void requestMetadata(int id) => bridge.fromExtension(
      jsonEncode({'jsonrpc': '2.0', 'id': id, 'method': 'GetApplicationMetadata', 'params': <Object?>[]}),
    );

    test('the package information is not read at start-up', () async {
      await startWeb();
      bridge.connect();
      await settle();
      expect(packageReads, 0);
    });

    test('it is read once, on the first GetApplicationMetadata, and kept', () async {
      await startWeb();
      bridge.connect();
      requestMetadata(21);
      await waitUntil(() => keePassVersionFor(21) != null, what: 'the first metadata reply');
      requestMetadata(22);
      await waitUntil(() => keePassVersionFor(22) != null, what: 'the second metadata reply');

      expect(keePassVersionFor(21), startsWith('Kee Vault 9.9.9-test ('));
      expect(keePassVersionFor(22), keePassVersionFor(21));
      expect(packageReads, 1);
    }, skip: kIsWeb ? 'the browser never reads package information' : false);

    test('a failed read gives unknown, and the next request tries again', () async {
      packageFails = true;
      await startWeb();
      bridge.connect();
      requestMetadata(23);
      await waitUntil(() => keePassVersionFor(23) != null, what: 'the metadata reply');
      expect(keePassVersionFor(23), startsWith('Kee Vault unknown ('));

      packageFails = false;
      requestMetadata(24);
      await waitUntil(() => keePassVersionFor(24) != null, what: 'the retried metadata reply');
      expect(keePassVersionFor(24), startsWith('Kee Vault 9.9.9-test ('));
      expect(packageReads, 2);
    }, skip: kIsWeb ? 'the browser never reads package information' : false);

    test('in the browser the version is unknown and package information is never read', () async {
      await startWeb();
      bridge.connect();
      requestMetadata(25);
      await waitUntil(() => keePassVersionFor(25) != null, what: 'the metadata reply');
      expect(keePassVersionFor(25), startsWith('Kee Vault unknown ('));
      expect(packageReads, 0);
    }, skip: kIsWeb ? false : 'runs in the browser only');
  });

  group('token re-check while connected', () {
    List<Map<String, Object?>> tokenMessages() => bridge.sent.where((m) => m.containsKey('tokens')).toList();

    test('the re-check runs every 60 seconds while the extension is connected', () async {
      await startWeb();
      expect(ticker.active, isFalse, reason: 'nothing to re-check before the extension connects');
      bridge.connect();
      await settle();
      expect(ticker.interval, const Duration(seconds: 60));
      expect(ticker.active, isTrue);
    });

    test('a token refreshed without an account emit is sent on the next re-check', () async {
      final user = signedInUser('jwt-1');
      h.account.setStateForTest(AccountAuthenticated(user));
      await startWeb();
      bridge.connect();
      await settle();
      expect(tokenMessages().last, {
        'tokens': {'client': 'jwt-1'},
      });

      // A refresh changes the user object in place, as UserService does, and emits nothing.
      user.tokens!.client = 'jwt-2';
      await settle();
      expect(tokenMessages().last, {
        'tokens': {'client': 'jwt-1'},
      }, reason: 'nothing is sent until the re-check');

      ticker.tick();
      await settle();
      expect(tokenMessages().last, {
        'tokens': {'client': 'jwt-2'},
      });
    });

    test('a re-check with an unchanged token sends nothing', () async {
      h.account.setStateForTest(AccountAuthenticated(signedInUser('jwt-same')));
      await startWeb();
      bridge.connect();
      await settle();
      final before = tokenMessages().length;

      ticker.tick();
      ticker.tick();
      await settle();
      expect(tokenMessages().length, before);
    });

    test('the re-check stops when the extension is no longer connected', () async {
      await startWeb();
      bridge.connect();
      await settle();
      expect(ticker.active, isTrue);

      bridge.features = null;
      bridge.announce();
      await settle();
      expect(controller.connectionState.value, KeeConnectionState.needsUpdate);
      expect(ticker.active, isFalse);
      expect(ticker.cancelled, 1);
    });
  });

  group('signals to the event session', () {
    test('unlock, lock, save and reopen send 4, 6, 8 and 4, each once', () async {
      await startWeb();
      bridge.connect();
      await settle();

      final file = h.newFile();
      h.load(file);
      await settle();
      h.vault.setState(VaultLocalFileCredentialsRequired('locked', false));
      await settle();
      h.load(file);
      await settle();

      final signals = bridge.messages.map(signalOf).whereType<int>().toList();
      expect(signals, [kprpcSignalDatabaseOpen, kprpcSignalDatabaseClosed, kprpcSignalDatabaseOpen]);
    });

    test('a save sends one DATABASE_SAVED', () async {
      await startWeb();
      bridge.connect();
      await settle();
      final file = h.newFile();
      h.load(file);
      await settle();
      final vault = h.vault.currentVaultFile!;
      h.vault.setState(VaultSaving(vault, true, false));
      h.vault.setState(VaultLoaded(vault));
      await settle();

      final signals = bridge.messages.map(signalOf).whereType<int>().toList();
      expect(signals, [kprpcSignalDatabaseOpen, kprpcSignalDatabaseSaved]);
    });

    test('no signal is sent before the extension has connected', () async {
      await startWeb();
      h.load(h.newFile());
      await settle();
      expect(bridge.sent, isEmpty);
    });

    test('notifyExiting sends EXITING (12) to a connected extension', () async {
      await startWeb();
      bridge.connect();
      await settle();
      controller.notifyExiting();
      await settle();
      expect(bridge.messages.map(signalOf), contains(kprpcSignalExiting));
    });
  });

  group('requests from the extension', () {
    test('showgenerator opens the generator', () async {
      await startWeb();
      bridge.connect();
      bridge.fromExtension('{"protocol":"showgenerator"}');
      await settle();
      expect(ui.generatorRequests, 1);
    });

    test('FindEntries while locked asks for an unlock, and the web tab is asked to come forward', () async {
      await startWeb();
      bridge.connect();
      await settle();
      bridge.fromExtension(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': 3,
          'method': 'FindEntries',
          'params': [
            ['https://example.com/login'],
            false,
            '',
            '',
            '',
            '',
          ],
        }),
      );
      await settle();

      expect(ui.unlockRequests, 1);
      expect(bridge.sent.any((m) => m['focusRequired'] == true), isTrue);
      expect(bridge.messages.any((m) => jsonDecode(m)['id'] == 3), isTrue);
    });
  });
}
