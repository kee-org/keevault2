import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/kprpc/kprpc_controller.dart';
import 'package:keevault/kprpc/session/paired_key_store_secure.dart';
import 'package:keevault/kprpc/session/pairing_throttle.dart';
import 'package:keevault/kprpc/transport/websocket_server.dart';

import '../session/session_support.dart' show srpCase, tsStep1Message;
import 'kprpc_app_test_support.dart';

// The desktop controller: when the WebSocket server runs, the port conflict, restarts, the sessions, signals to the
// authorised sessions, and revoking a paired client.

void main() {
  late PlatformCapabilities original;
  late AppTestHarness h;
  late RecordingUiDelegate ui;
  late FakeKprpcSettings settings;
  late FakeServerFactory servers;
  late SecurePairedKeyStore store;
  late int keyStoreOpens;
  late KprpcController controller;
  Future<SecurePairedKeyStore> Function()? openOverride;
  late Duration keyStoreTimeout;
  KprpcPairingThrottle? pairingThrottle;

  setUp(() async {
    h = await AppTestHarness.create();
    original = PlatformCapabilities.current;
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isWindows: true);
    ui = RecordingUiDelegate();
    settings = FakeKprpcSettings();
    servers = FakeServerFactory();
    store = await memoryKeyStore();
    keyStoreOpens = 0;
    openOverride = null;
    keyStoreTimeout = kprpcKeyStoreOpenTimeout;
    pairingThrottle = null;
  });

  tearDown(() {
    controller.dispose();
    h.dispose();
    PlatformCapabilities.current = original;
  });

  KprpcController build() => controller = KprpcController(
    vaultCubit: h.vault,
    accountCubit: h.account,
    entryCubit: h.entry,
    generatorProfilesCubit: h.generator,
    delegate: ui,
    settings: settings,
    suffixRules: null,
    loadStandardIcons: fakeIcons,
    loadPackageInfo: () async => fakePackageInfo(),
    serverFactory: servers.call,
    keyStoreFactory: () {
      keyStoreOpens++;
      return openOverride?.call() ?? Future.value(store);
    },
    keyStoreTimeout: keyStoreTimeout,
    pairingThrottle: pairingThrottle,
  );

  group('whether the server runs', () {
    test('it does not start on a platform without the WebSocket server', () async {
      PlatformCapabilities.current = PlatformCapabilities.forPlatform();
      build();
      await controller.start();
      expect(servers.servers, isEmpty);
      expect(keyStoreOpens, 0);
    });

    test('it does not start when disabled in the settings', () async {
      settings.serverEnabled = false;
      build();
      await controller.start();
      expect(servers.servers, isEmpty);
      expect(controller.serverState.value.status, KprpcServerStatus.stopped);
    });

    test('it starts on the default port, and the key store is opened once', () async {
      build();
      await controller.start();
      expect(servers.ports, [kprpcDefaultWebSocketPort]);
      expect(controller.serverState.value.status, KprpcServerStatus.running);
      expect(controller.serverState.value.port, kprpcDefaultWebSocketPort);
      expect(keyStoreOpens, 1);
    });

    test('a port already in use is reported to the delegate, and the status says so', () async {
      servers.nextResult = KprpcServerStartResult.addressInUse(kprpcDefaultWebSocketPort);
      build();
      await controller.start();
      expect(ui.portConflicts, [kprpcDefaultWebSocketPort]);
      expect(controller.serverState.value.status, KprpcServerStatus.portConflict);
    });

    test('another start failure is reported to the delegate', () async {
      servers.nextResult = KprpcServerStartResult.failed(osErrorCode: 13);
      build();
      await controller.start();
      expect(ui.failures, 1);
      expect(controller.serverState.value.status, KprpcServerStatus.failed);
    });

    test('a changed port restarts the server on the new port and stops the old one', () async {
      build();
      await controller.start();
      settings.serverPort = 12547;
      await controller.restartServer();
      expect(servers.ports, [kprpcDefaultWebSocketPort, 12547]);
      expect(servers.servers.first.stopCalls, 1);
      expect(controller.serverState.value.port, 12547);
      expect(controller.serverState.value.status, KprpcServerStatus.running);
    });

    test('disabling the server in the settings stops it', () async {
      build();
      await controller.start();
      settings.serverEnabled = false;
      await controller.restartServer();
      expect(servers.servers.first.stopCalls, 1);
      expect(controller.serverState.value.status, KprpcServerStatus.stopped);
    });
  });

  group('sessions', () {
    test('a client that is not paired gets no signals', () async {
      build();
      await controller.start();
      final connection = FakeConnection();
      servers.handler!(connection);
      await settle();

      h.load(h.newFile());
      controller.notifyExiting();
      await settle();
      expect(connection.frames, isEmpty);
      expect(controller.serverState.value.authorisedSessions, 0);
    });

    test('signals reach only the authorised clients', () async {
      await store.write(pairedKeyFor('user-a'));
      build();
      await controller.start();

      final authorised = FakeConnection();
      final other = FakeConnection();
      servers.handler!(authorised);
      servers.handler!(other);
      await settle();
      await authoriseWithStoredKey(authorised, username: 'user-a');
      expect(controller.serverState.value.authorisedSessions, 1);

      h.load(h.newFile());
      await settle();
      controller.notifyExiting();
      await settle();

      expect(other.frames, isEmpty);
      final signals = authorised.frames.where((f) => f.contains('"protocol":"jsonrpc"')).map(decryptFrame).toList();
      expect(signals.any((s) => s.contains('"params":[4]')), isTrue);
      expect(signals.any((s) => s.contains('"params":[12]')), isTrue);
    });

    test('a closed connection is forgotten', () async {
      await store.write(pairedKeyFor('user-a'));
      build();
      await controller.start();
      final connection = FakeConnection();
      servers.handler!(connection);
      await settle();
      await authoriseWithStoredKey(connection, username: 'user-a');
      expect(controller.serverState.value.authorisedSessions, 1);

      connection.drop();
      await settle();
      expect(controller.serverState.value.authorisedSessions, 0);
    });

    test('a pairing request is passed to the delegate for the dialog', () async {
      build();
      await controller.start();
      final connection = FakeConnection();
      servers.handler!(connection);
      await settle();

      connection.receive(srpCase('srp-1')['wire']['identifyToServer'] as String);
      await settle();
      expect(ui.pairings, hasLength(1));
    });

    test('the status reports memory-only keys once the store has opened without a secret store', () async {
      build();
      await controller.start();
      await waitUntil(
        () => controller.serverState.value.keyStore == KprpcKeyStorePersistence.memoryOnly,
        what: 'the key store to open',
      );
    });

    test('a persistent key store is reported as persistent', () async {
      store = await persistentKeyStore(MemorySecretFile());
      build();
      await controller.start();
      await waitUntil(
        () => controller.serverState.value.keyStore == KprpcKeyStorePersistence.persistent,
        what: 'the key store to open',
      );
    });
  });

  group('the key store opens in the background', () {
    test('the server binds before the key store has opened, and the persistence is unknown until it has', () async {
      final pending = Completer<SecurePairedKeyStore>();
      openOverride = () => pending.future;
      build();
      await controller.start();

      expect(servers.servers.single.startCalls, 1);
      expect(controller.serverState.value.status, KprpcServerStatus.running);
      expect(controller.serverState.value.keyStore, KprpcKeyStorePersistence.unknown);

      pending.complete(store);
      await waitUntil(
        () => controller.serverState.value.keyStore == KprpcKeyStorePersistence.memoryOnly,
        what: 'the key store to open',
      );
    });

    test('a key challenge that arrives before the store has opened waits for it, then succeeds', () async {
      final pending = Completer<SecurePairedKeyStore>();
      openOverride = () => pending.future;
      await store.write(pairedKeyFor('user-a'));
      build();
      await controller.start();
      final connection = FakeConnection();
      servers.handler!(connection);
      await settle();

      connection.receive(jsonEncode(tsStep1Message('user-a')));
      await settle();
      expect(connection.frames, isEmpty, reason: 'the lookup waits for the store and sends nothing yet');

      pending.complete(store);
      await waitUntil(() => connection.frames.isNotEmpty, what: 'the challenge after the store opened');
      final sc = connection.framesJson.single['key']['sc'] as String;
      await answerKeyChallenge(connection, username: 'user-a', sc: sc);
      expect(connection.framesJson.last.containsKey('key'), isTrue);
      expect(controller.serverState.value.authorisedSessions, 1);
    });

    test('a store that does not open in time gives memory-only keys, and the server still runs', () async {
      openOverride = () => Completer<SecurePairedKeyStore>().future;
      keyStoreTimeout = const Duration(milliseconds: 20);
      build();
      await controller.start();

      await waitUntil(
        () => controller.serverState.value.keyStore == KprpcKeyStorePersistence.memoryOnly,
        what: 'the timeout',
      );
      expect(controller.serverState.value.status, KprpcServerStatus.running);
      expect(await controller.pairedClients(), isEmpty);
    });

    test('a late answer from the platform store after the timeout is ignored', () async {
      final late = Completer<SecurePairedKeyStore>();
      openOverride = () => late.future;
      keyStoreTimeout = const Duration(milliseconds: 20);
      build();
      await controller.start();
      await waitUntil(
        () => controller.serverState.value.keyStore == KprpcKeyStorePersistence.memoryOnly,
        what: 'the timeout',
      );

      final persistent = await persistentKeyStore(MemorySecretFile());
      await persistent.write(pairedKeyFor('late-user'));
      late.complete(persistent);
      await settle();

      expect(controller.serverState.value.keyStore, KprpcKeyStorePersistence.memoryOnly);
      expect(await controller.pairedClients(), isEmpty, reason: 'the late store is never swapped in');
    });
  });

  group('the pairing throttle', () {
    final identify = srpCase('srp-1')['wire']['identifyToServer'] as String;

    Future<FakeConnection> connect() async {
      final connection = FakeConnection();
      servers.handler!(connection);
      await settle();
      return connection;
    }

    bool isThrottled(FakeConnection connection) =>
        connection.frames.isNotEmpty &&
        (connection.framesJson.last['error']?['messageParams'] as List?)?.single.toString().startsWith(
              'Too many unsuccessful pairing attempts.',
            ) ==
            true;

    test('attempts on different connections count together', () async {
      pairingThrottle = KprpcPairingThrottle(freeAttempts: 2);
      build();
      await controller.start();

      final first = await connect();
      final second = await connect();
      final third = await connect();
      first.receive(identify);
      await settle();
      second.receive(identify);
      await settle();
      expect(ui.pairings, hasLength(2));
      expect(first.closeCalls, 0);
      expect(second.closeCalls, 0);

      third.receive(identify);
      await settle();
      expect(ui.pairings, hasLength(2), reason: 'no dialog for the refused attempt');
      expect(isThrottled(third), isTrue);
      expect(third.closeCalls, 1);
      expect(first.closeCalls, 0);
    });

    test('the default throttle is in place: the sixth attempt across connections is refused', () async {
      build();
      await controller.start();

      for (var i = 0; i < KprpcPairingThrottle.defaultFreeAttempts; i++) {
        final connection = await connect();
        connection.receive(identify);
        await settle();
        expect(isThrottled(connection), isFalse, reason: 'attempt $i');
      }
      final sixth = await connect();
      sixth.receive(identify);
      await settle();
      expect(isThrottled(sixth), isTrue);
      expect(sixth.closeCalls, 1);
    });

    test('the throttle survives restartServer', () async {
      pairingThrottle = KprpcPairingThrottle(freeAttempts: 1);
      build();
      await controller.start();
      final first = await connect();
      first.receive(identify);
      await settle();
      expect(ui.pairings, hasLength(1));

      await controller.restartServer();
      expect(servers.servers, hasLength(2));

      final afterRestart = await connect();
      afterRestart.receive(identify);
      await settle();
      expect(isThrottled(afterRestart), isTrue);
      expect(afterRestart.closeCalls, 1);
      expect(ui.pairings, hasLength(1));
    });

    test('a successful pairing resets the count for every connection', () async {
      final throttle = pairingThrottle = KprpcPairingThrottle(freeAttempts: 1);
      build();
      await controller.start();
      final first = await connect();
      first.receive(identify);
      await settle();
      expect(throttle.tryBeginAttempt(), isNotNull, reason: 'the only free attempt is used up');

      throttle.recordSuccess();
      final second = await connect();
      second.receive(identify);
      await settle();
      expect(isThrottled(second), isFalse);
      expect(ui.pairings, hasLength(2));
    });
  });

  group('paired clients', () {
    test('the list shows the clients without their keys', () async {
      await store.write(pairedKeyFor('user-a', clientName: 'Kee for Firefox'));
      build();
      await controller.start();

      final clients = await controller.pairedClients();
      expect(clients.single.username, 'user-a');
      expect(clients.single.clientName, 'Kee for Firefox');
      expect(clients.single.securityLevel, 2);
    });

    test('revoking a client deletes its key and closes its live session', () async {
      await store.write(pairedKeyFor('user-a'));
      build();
      await controller.start();
      final connection = FakeConnection();
      servers.handler!(connection);
      await settle();
      await authoriseWithStoredKey(connection, username: 'user-a');
      expect(controller.serverState.value.authorisedSessions, 1);

      await controller.revokePairedClient('user-a');
      await settle();
      expect(await store.read('user-a'), isNull);
      expect(connection.closeCalls, greaterThanOrEqualTo(1));
      expect(controller.serverState.value.authorisedSessions, 0);
    });

    test('revoking a client that is not connected only deletes its key', () async {
      await store.write(pairedKeyFor('user-a'));
      await store.write(pairedKeyFor('user-b'));
      build();
      await controller.start();

      await controller.revokePairedClient('user-a');
      expect(await store.read('user-a'), isNull);
      expect(await store.read('user-b'), isNotNull);
    });
  });
}
