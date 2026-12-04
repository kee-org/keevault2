import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kprpc/kprpc_features.dart';
import 'package:keevault/kprpc/session/paired_key_store.dart';

import 'session_support.dart';

const _key = 'ad1020cf087afce0be9fc0e8d638deed54529f0b1dab1ec7581ef9f987ed30c2';

PairedKey _key1({String username = 'user-1', DateTime? expiry}) => PairedKey(
  username: username,
  keyHex: _key,
  expiry: expiry ?? DateTime.utc(2100),
  clientName: 'Kee',
  clientDescription: 'description',
  securityLevel: 2,
);

void main() {
  group('feature flags', () {
    final clientFeatures = (wireJson(srpCase('srp-1')['wire']['identifyToServer'] as String)['features'] as List)
        .cast<String>();
    final serverFeatures = (wireJson(srpCase('srp-1')['wire']['identifyToClient'] as String)['features'] as List)
        .cast<String>();

    test('the KeePassRPC features are exactly the list the real KeePassRPC class holds, in the same order', () {
      final csharpFeatures = (vectors['csharpFeaturesOffered'] as List).cast<String>();
      expect(keePassRpcFeaturesOffered, csharpFeatures);
      expect(keePassRpcFeaturesOffered, serverFeatures, reason: 'and the list its identifyToClient reply carries');
      expect(keePassRpcFeaturesOffered.toSet(), hasLength(keePassRpcFeaturesOffered.length), reason: 'no duplicates');
    });

    test('the WebSocket features offered are the KeePassRPC list plus BROWSER_SETTINGS_SYNC', () {
      final csharpFeatures = (vectors['csharpFeaturesOffered'] as List).cast<String>();
      expect(websocketFeaturesOffered, [...csharpFeatures, 'BROWSER_SETTINGS_SYNC']);
      expect(websocketFeaturesOffered.toSet(), hasLength(websocketFeaturesOffered.length), reason: 'no duplicates');
    });

    test('the three features added since KeePassRPC 2.0.2 follow DTO_V2_R2, in the order of the C# array', () {
      expect(keePassRpcFeaturesOffered.skipWhile((f) => f != 'KPRPC_FEATURE_DTO_V2_R2').toList(), [
        'KPRPC_FEATURE_DTO_V2_R2',
        'KPRPC_FEATURE_CUSTOM_PASSWORD_PROFILE',
        'KPRPC_FEATURE_ENTRY_EXPIRY_WRITE',
        'KPRPC_FEATURE_PASSWORD_LEAK_STATUS',
      ]);
    });

    test('the event features are the KeePassRPC list plus the two browser-only flags, in that order', () {
      final csharpFeatures = (vectors['csharpFeaturesOffered'] as List).cast<String>();
      expect(eventFeaturesOffered, [...csharpFeatures, 'KPRPC_FEATURE_BROWSER_HOSTED', 'BROWSER_SETTINGS_SYNC']);
    });

    test(
      'the server requires VERSION_1_6, WARN_USER_WHEN_FEATURE_MISSING and DTO_V2, and the extension sends them',
      () {
        expect(clientFeaturesRequired, [
          'KPRPC_FEATURE_VERSION_1_6',
          'KPRPC_FEATURE_WARN_USER_WHEN_FEATURE_MISSING',
          'KPRPC_FEATURE_DTO_V2',
        ]);
        for (final feature in clientFeaturesRequired) {
          expect(clientFeatures, contains(feature));
        }
      },
    );

    test('the web page requires BROWSER_HOSTED, VERSION_1_6 and DTO_V2, all offered on the event session', () {
      expect(keeAddonRequiredFeatures, [
        'KPRPC_FEATURE_BROWSER_HOSTED',
        'KPRPC_FEATURE_VERSION_1_6',
        'KPRPC_FEATURE_DTO_V2',
      ]);
      for (final feature in keeAddonRequiredFeatures) {
        expect(eventFeaturesOffered, contains(feature));
      }
    });

    test('the features Kee Vault 2 reacts to have the names the extension uses', () {
      expect(kprpcFeatureIconReferences, 'KPRPC_FEATURE_ICON_REFERENCES');
      expect(kprpcFeatureEntryClientMatchers, 'KPRPC_FEATURE_ENTRY_CLIENT_MATCHERS');
      expect(kprpcFeatureIconSet1, 'KPRPC_FEATURE_ICON_SET_1');
      expect(clientFeatures, contains(kprpcFeatureIconReferences));
    });

    test('the protocol version is KeePassRPC 2.1.0 packed as [build, minor, major, 0] little-endian', () {
      expect(kprpcProtocolVersion, 131328);
      final bytes = [0, 1, 2, 0];
      final packed = bytes[0] | (bytes[1] << 8) | (bytes[2] << 16) | (bytes[3] << 24);
      expect(kprpcProtocolVersion, packed);
      expect(kprpcProtocolVersion, isNot(131072), reason: 'the extension uses 131072 (2.0.0)');
    });

    test('the protocol version is the one the real KeePassRPC class puts on the wire', () {
      final version = vectors['version'] as Map<String, dynamic>;
      expect(version['csharpPluginVersion'], '2.1.0');
      expect(kprpcProtocolVersion, version['csharp']);
      expect((vectors['constants'] as Map)['protocolVersion']['csharp'], kprpcProtocolVersion);
      expect(wireJson(srpCase('srp-1')['wire']['identifyToClient'] as String)['version'], kprpcProtocolVersion);
      expect(wireJson(srpCase('srp-1')['wire']['proofToClient'] as String)['version'], kprpcProtocolVersion);
    });
  });

  group('PairedKey', () {
    test('toString never shows the key', () {
      final text = _key1().toString();
      expect(text, isNot(contains(_key)));
      expect(text, contains('<redacted>'));
    });

    test('a key that is still valid at the instant of its expiry, and expired one millisecond later', () {
      final expiry = DateTime.utc(2030, 1, 1);
      final key = _key1(expiry: expiry);
      expect(key.isExpiredAt(expiry), isFalse);
      expect(key.isExpiredAt(expiry.add(const Duration(milliseconds: 1))), isTrue);
      expect(key.isExpiredAt(expiry.subtract(const Duration(milliseconds: 1))), isFalse);
    });

    test('the expiry must be UTC', () {
      expect(() => _key1(expiry: DateTime(2030)), throwsArgumentError);
    });

    test('the key must be 64 lowercase hex characters', () {
      expect(
        () => PairedKey(
          username: 'u',
          keyHex: 'AD10',
          expiry: DateTime.utc(2100),
          clientName: '',
          clientDescription: '',
          securityLevel: 2,
        ),
        throwsA(isA<AssertionError>()),
      );
    });
  });

  group('InMemoryPairedKeyStore', () {
    test('write, read, list and delete, keyed by username', () async {
      final store = InMemoryPairedKeyStore();
      expect(await store.read('user-1'), isNull);
      expect(await store.list(), isEmpty);

      await store.write(_key1());
      await store.write(_key1(username: 'user-2'));
      expect((await store.read('user-1'))!.username, 'user-1');
      expect(await store.list(), hasLength(2));

      await store.write(_key1(expiry: DateTime.utc(2200)));
      expect(await store.list(), hasLength(2), reason: 'a second write replaces the first for the same username');

      await store.delete('user-1');
      expect(await store.read('user-1'), isNull);
      expect(await store.list(), hasLength(1));
    });

    test('list is unmodifiable', () async {
      final store = InMemoryPairedKeyStore();
      await store.write(_key1());
      final listed = await store.list();
      expect(() => listed.clear(), throwsUnsupportedError);
    });
  });
}
