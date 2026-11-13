import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/kprpc/kprpc_controller.dart';
import 'package:public_suffix/public_suffix.dart';

import 'kprpc_app_test_support.dart';

// Requests from the extension, through the web event session and the controller, to the service and the vault. A
// FindEntries reads the in-memory vault; an AddEntry goes through VaultCubit.applyExternalChange and is saved.

void main() {
  late PlatformCapabilities original;
  late AppTestHarness h;
  late RecordingUiDelegate ui;
  late FakeKeeAddonBridge bridge;
  late KprpcController controller;

  setUp(() async {
    h = await AppTestHarness.create();
    original = PlatformCapabilities.current;
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isWeb: true);
    ui = RecordingUiDelegate();
    bridge = FakeKeeAddonBridge();
    controller = KprpcController(
      vaultCubit: h.vault,
      accountCubit: h.account,
      entryCubit: h.entry,
      generatorProfilesCubit: h.generator,
      delegate: ui,
      settings: FakeKprpcSettings(),
      // The app loads the public suffix list at start-up (main.dart). The tests use an empty list.
      suffixRules: SuffixRules.fromString(''),
      loadStandardIcons: fakeIcons,
      loadPackageInfo: () async => fakePackageInfo(),
      bridgeFactory: () => bridge,
      heartbeatFactory: () => Stream<void>.empty(),
    );
    await controller.start();
    bridge.connect();
    await settle();
  });

  tearDown(() {
    controller.dispose();
    h.dispose();
    PlatformCapabilities.current = original;
  });

  /// The reply the extension got for the request with [id], as JSON.
  Map<String, dynamic>? replyTo(int id) {
    for (final message in bridge.messages) {
      final decoded = jsonDecode(message) as Map<String, dynamic>;
      if (decoded['id'] == id) return decoded;
    }
    return null;
  }

  test('FindEntries through the event session returns the matching entry of the open vault', () async {
    final file = h.newFile();
    h.load(file);
    await settle();

    bridge.fromExtension(
      jsonEncode({
        'jsonrpc': '2.0',
        'id': 11,
        'method': 'FindEntries',
        'params': [
          ['https://example.com/login'],
          false,
          '',
          'keevault:${file.body.meta.keeVaultSettings.randomId}',
          '',
          '',
        ],
      }),
    );
    await waitUntil(() => replyTo(11) != null, what: 'the FindEntries reply');

    final reply = replyTo(11)!;
    expect(reply['error'], isNull);
    final entries = reply['result'] as List;
    expect(entries, hasLength(1));
    expect((entries.single as Map)['title'], 'Example login');
    expect(ui.unlockRequests, 0);
    // The first read of the identity stores it in the vault (the extension is connected); let that finish.
    await waitUntil(() => h.storage.writes > 0, what: 'the stored identity');
  });

  test('AddEntry through the event session goes through the vault and is saved', () async {
    final file = h.newFile();
    h.load(file);
    await settle();
    final writesBefore = h.storage.writes;

    bridge.fromExtension(
      jsonEncode({
        'jsonrpc': '2.0',
        'id': 12,
        'method': 'AddEntry',
        'params': [
          {
            'title': 'Added by Kee',
            'urls': ['https://added.example.com/login'],
            'realm': null,
          },
          null,
          '',
        ],
      }),
    );
    await waitUntil(() => replyTo(12) != null, what: 'the AddEntry reply');

    expect(replyTo(12)!['error'], isNull);
    expect(h.storage.writes, greaterThan(writesBefore), reason: 'the change was saved');
    final saved = await h.savedFile();
    final titles = saved.body.rootGroup.entries.values.map((e) => e.getString(KdbxKeyCommon.TITLE)!.getText());
    expect(titles, contains('Added by Kee'));
    expect(h.vault.state, isA<VaultLoaded>());
    expect(h.vault.state, isNot(isA<VaultSaving>()));
  });

  test('a request to a locked vault asks for an unlock and gets no entries', () async {
    h.vault.setState(VaultInitial());
    await settle();
    bridge.fromExtension(
      jsonEncode({
        'jsonrpc': '2.0',
        'id': 13,
        'method': 'FindEntries',
        'params': [
          ['https://example.com/login'],
          false,
          '',
          'keevault:whatever',
          '',
          '',
        ],
      }),
    );
    await waitUntil(() => replyTo(13) != null, what: 'the FindEntries reply');

    expect(replyTo(13)!['result'], isNull);
    expect(ui.unlockRequests, 1);
    expect(bridge.sent.any((m) => m['focusRequired'] == true), isTrue);
  });
}
