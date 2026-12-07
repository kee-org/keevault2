import 'dart:convert';
import 'dart:typed_data';

import 'package:convert/convert.dart' show hex;
import 'package:keevault/kprpc/kprpc_features.dart';
import 'package:keevault/kprpc/session/paired_key_store.dart';
import 'package:keevault/kprpc/session/pairing_throttle.dart';
import 'package:keevault/kprpc/session/secure_session.dart';
import 'package:keevault/kprpc/session/srp_server.dart';

import '../kprpc_vectors.g.dart';

/// The parsed `srp_vectors.json` (the same JSON as `kprpcVectorsJson`).
final Map<String, dynamic> vectors = jsonDecode(kprpcVectorsJson) as Map<String, dynamic>;

List<Map<String, dynamic>> _list(String key) => (vectors[key] as List).cast<Map<String, dynamic>>();

Map<String, dynamic> srpCase(String id) => _list('srpPairing').singleWhere((c) => c['id'] == id);

Map<String, dynamic> keyCase(String id) => _list('keyChallengeResponse').singleWhere((c) => c['id'] == id);

Map<String, dynamic> encCase(String id) => _list('messageEncryption').singleWhere((c) => c['id'] == id);

Map<String, dynamic> errorCase(String id) => _list('errorEnvelopes').singleWhere((c) => c['id'] == id);

/// Decodes a vector's `wire` string, which is JSON, into a map for comparison.
Map<String, dynamic> wireJson(String wire) => jsonDecode(wire) as Map<String, dynamic>;

/// Decodes a vector's server message as the Kee Vault 2 session sends it. The vectors hold KeePassRPC's own feature
/// list, and the session sends that list plus BROWSER_SETTINGS_SYNC (`websocketFeaturesOffered`), so a `features` list
/// equal to KeePassRPC's is replaced. Every other field is compared as recorded.
Map<String, dynamic> serverWireJson(String wire) {
  final json = wireJson(wire);
  if (jsonEncode(json['features']) == jsonEncode(keePassRpcFeaturesOffered)) {
    json['features'] = websocketFeaturesOffered;
  }
  return json;
}

Uint8List bytesOf(String hexText) => Uint8List.fromList(hex.decode(hexText));

/// A random source that returns the scripted draws in order. Each draw must be asked for with the length it was
/// recorded with, so a change in the number or size of random draws fails the test.
final class ScriptedRandom {
  ScriptedRandom(List<String> hexDraws) : _draws = List.of(hexDraws);

  final List<String> _draws;
  int _next = 0;

  /// Matches [RandomBytes].
  Uint8List draw(int length) {
    if (_next >= _draws.length) throw StateError('no scripted draw left (asked for $length bytes)');
    final bytes = bytesOf(_draws[_next++]);
    if (bytes.length != length) {
      throw StateError('draw ${_next - 1} is ${bytes.length} bytes, asked for $length');
    }
    return bytes;
  }

  int get unused => _draws.length - _next;
}

/// A session wired to recording fakes: frames sent, close reasons, pairing requests and JSON-RPC calls.
final class SessionHarness {
  SessionHarness({
    required ScriptedRandom random,
    PairedKeyStore? store,
    this.securityLevel = 2,
    Duration pairingTimeout = const Duration(minutes: 10),
    Duration? authorisationExpiry,
    DateTime Function()? now,
    this.handler,
    this.pairingUi,
    KprpcPairingThrottle? pairingThrottle,
    List<String> Function()? featuresOffered,
  }) : keyStore = store ?? InMemoryPairedKeyStore() {
    session = KprpcSecureSession(
      send: (frame) {
        sent.add(frame);
        events.add('send');
      },
      close: (reason) {
        closes.add(reason);
        events.add('close');
      },
      keyStore: keyStore,
      onPairingRequested: (request) {
        pairings.add(request);
        return pairingUi?.call(request) ?? Future<void>.value();
      },
      handleJsonRpc: (request, features) async {
        jsonRpcRequests.add(request);
        clientFeaturesSeen = features;
        final reply = handler;
        if (reply == null) throw StateError('no JSON-RPC handler configured');
        return reply(request);
      },
      securityLevel: securityLevel,
      pairingTimeout: pairingTimeout,
      authorisationExpiry: authorisationExpiry ?? const Duration(seconds: 31536000),
      now: now,
      random: random.draw,
      pairingThrottle: pairingThrottle,
      featuresOffered: featuresOffered,
    );
  }

  final PairedKeyStore keyStore;
  final int securityLevel;
  final String? Function(String request)? handler;
  final Future<void> Function(KprpcPairingRequest request)? pairingUi;

  /// Every text frame the session sent, in order.
  final List<String> sent = [];
  final List<KprpcCloseReason> closes = [];

  /// `send` and `close` in the order the session called them, so a test can check that a reply goes out before the
  /// close.
  final List<String> events = [];
  final List<KprpcPairingRequest> pairings = [];
  final List<String> jsonRpcRequests = [];
  List<String> clientFeaturesSeen = const [];
  late final KprpcSecureSession session;

  /// The frames sent so far, decoded as JSON maps.
  List<Map<String, dynamic>> get sentJson => sent.map((frame) => jsonDecode(frame) as Map<String, dynamic>).toList();

  Future<void> receive(String text) => session.receiveText(text);
}

/// Client frames of the TypeScript extension that are not in the vectors as exact strings. Its features and
/// client-type fields come from the `identifyToServer` vector.
Map<String, Object?> tsStep1Message(String username) => {
  'protocol': 'setup',
  'key': {'username': username, 'securityLevel': 2},
  'version': 131072,
  'features': wireJson(srpCase('srp-1')['wire']['identifyToServer'] as String)['features'],
};
