// The passkey half of the golden replay (tool/kprpc_golden, the passkeys case set). Every passkey case of
// test/kprpc/golden/index.json is sent through a real KprpcDispatcher with KprpcService registered, with the case's client
// features and a fresh copy of the passkeys fixture vault. The reply must equal the KeePassRPC golden reply after the
// normalisation below, and after a write the vault must hold the entries that the golden state describes.
//
// What the comparison allows, and nothing else:
// * Random values. KeePassRPC's are `<random-N>` in the goldens: a new credential id, a new entry's uuid, a new private
//   key PEM. Each placeholder must match one value and different placeholders different values (the numbering of the
//   golden need not match the port's). The port's random values are never compared with the golden's text.
// * The attestation object. Its credential id and its 77-byte COSE public key are random, so both sides zero them (the
//   same bytes, found the same way: see _normaliseAttestation and NormaliseAttestation in Harness.cs). The rest of the
//   object is compared byte for byte. The COSE key the port wrote must be the key of the entry's stored PEM.
// * KEE_PASSKEY_SITE_UNKNOWN in a state is `<time>`: any ISO 8601 UTC time (the time of the write).
// * The KPRPC JSON custom data is compared by meaning (its fields' random uuids are placeholders), as the write test does.
//   kdbx.dart also writes the v1 `KPRPC JSON` string, which is checked for presence and then dropped from the strings.
// * The signature of GetPasskeyAssertion is compared byte for byte (RFC 6979 on both sides), and is also verified with the
//   shared vector key, so the test does not depend on the golden's signature alone.
//
// Documented differences from KeePassRPC (CLAUDE.md, "Passkeys (server side)"), each skipped where it applies:
// * A new entry with no parentGroupUuid. KeePassRPC puts it in the root group; Kee Vault 2 puts it in the Kee home group.
//   passkey-07 skips the parentGroupUuid of the stored state for that reason, and nothing else.
// * The database identity. The fixture is served under the golden's logical name (`keevault://...`, the file name the
//   golden replies echo). In the app the identity is `keevault:<randomId>`; the replay tests the logical name only.
// * A history backup is taken on the first change after a load. Every write case here is that first change, so the
//   golden history is compared as it is (no skip).
// * A locked vault (PASSKEY_DB_LOCKED) is in no golden and is not replayed.
//
// Run with: flutter test test/kprpc/service/golden_passkey_test.dart

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as digest;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/kprpc/jsonrpc/dispatcher.dart';
import 'package:keevault/kprpc/passkeys/base64url.dart';
import 'package:keevault/kprpc/passkeys/kpex_fields.dart';
import 'package:keevault/kprpc/passkeys/passkey_crypto.dart';
import 'package:keevault/kprpc/passkeys/passkey_removal.dart';
import 'package:keevault/kprpc/passkeys/pkcs8_ec.dart';
import 'package:keevault/kprpc/service/kdbx_to_dto.dart';
import 'package:keevault/kprpc/service/kprpc_service.dart';
import 'package:keevault/kprpc/service/vault_port.dart';
import 'package:pointycastle/ecc/api.dart';
import 'package:pointycastle/signers/ecdsa_signer.dart';
import 'package:pointycastle/api.dart' show PublicKeyParameter;

import '../kprpc_fixtures.g.dart';
import '../matching/test_suffix_rules.dart';
import 'fake_vault_port.dart';
import 'golden_cases.g.dart';

const _identity = KprpcDatabaseIdentity(
  fileName: 'keevault://kprpc-fixtures/kprpc-passkeys.kdbx',
  name: 'KeePassRPC fixture: passkeys',
);

const _vaultFile = 'kprpc-passkeys.kdbx';

/// The public point of the shared vector key (test/kprpc/passkeys/passkey-vectors.json, key.x and key.y).
const _vectorX = 'f5de465f03a75286f5d01c97c0fc66a45cf4a30ad3aa8a5452a0b92a7df9721c';
const _vectorY = '58057d65d9ca299a7739440de01b9106537070676856a4b20285cd559d4742a4';

/// The COSE_Key of the vector key (key.coseKey): the value the golden's GetPasskeyAssertion must carry.
const _vectorCoseKey =
    'a5010203262001215820f5de465f03a75286f5d01c97c0fc66a45cf4a30ad3aa8a5452a0b92a7df9721c225820'
    '58057d65d9ca299a7739440de01b9106537070676856a4b20285cd559d4742a4';

/// The ES256 COSE_Key prefix (`{1: 2, 3: -7, -1: 1, -2: x, -3: y}`) and its length: the bytes KeePassRPC zeroes.
final Uint8List _coseEs256Prefix = _hex('a5010203262001215820');
const int _coseEs256Length = 77;

final List<String> _standardIconPlaceholders = [for (var i = 0; i < 69; i++) 'STD$i'];

final RegExp _randomPlaceholder = RegExp(r'^<random-\d+>$');
final RegExp _isoUtc = RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$');

Uint8List _hex(String text) {
  return Uint8List.fromList([for (var i = 0; i < text.length; i += 2) int.parse(text.substring(i, i + 2), radix: 16)]);
}

int _indexOf(Uint8List haystack, Uint8List needle) {
  for (var i = 0; i + needle.length <= haystack.length; i++) {
    var same = true;
    for (var k = 0; k < needle.length && same; k++) {
      same = haystack[i + k] == needle[k];
    }
    if (same) return i;
  }
  return -1;
}

/// The attestation object as the harness normalises it: the credential id and the COSE key are zeroed, found by their
/// bytes (the credential id is the one the reply names, the COSE key is found by its fixed prefix).
String _normaliseAttestation(String attestationB64, String credentialIdB64) {
  final bytes = Uint8List.fromList(Base64Url.decodeStrict(attestationB64)!);
  final credentialId = Base64Url.decodeStrict(credentialIdB64)!;
  final at = _indexOf(bytes, credentialId);
  expect(at, isNonNegative, reason: 'the credential id is in the attestation object');
  bytes.fillRange(at, at + credentialId.length, 0);
  final key = _indexOf(bytes, _coseEs256Prefix);
  expect(key, isNonNegative, reason: 'the COSE key is in the attestation object');
  bytes.fillRange(key, key + _coseEs256Length, 0);
  return Base64Url.encode(bytes);
}

/// The COSE key the attestation object carries (the bytes the normalisation zeroes).
Uint8List _attestedCoseKey(String attestationB64) {
  final bytes = Base64Url.decodeStrict(attestationB64)!;
  final key = _indexOf(bytes, _coseEs256Prefix);
  return Uint8List.fromList(bytes.sublist(key, key + _coseEs256Length));
}

/// Null fields are not compared, empty arrays are dropped, and a custom matcher without a matcherType is "Custom" (kdbx.dart
/// writes no matcherType for its default), so KPRPC JSON compares by meaning.
Object? _semantic(Object? json) {
  if (json is Map) {
    final out = <String, Object?>{};
    for (final entry in json.entries) {
      final value = _semantic(entry.value);
      if (value == null) continue;
      if (value is List && value.isEmpty) continue;
      out[entry.key as String] = value;
    }
    if (out.containsKey('customMatcher') && !out.containsKey('matcherType')) out['matcherType'] = 'Custom';
    return out;
  }
  if (json is List) return [for (final item in json) _semantic(item)];
  return json;
}

/// Every place where [expected] (a golden value) and [actual] differ, each as `path: detail`, in the golden's order. The
/// path is the JSON path of the value, which never contains `: `. `<random-N>` matches any one value, the same value
/// everywhere it appears; `<time>` matches an ISO 8601 UTC time.
void _collectDiffs(Object? expected, Object? actual, Map<String, String> bound, String path, List<String> out) {
  if (expected is String && _randomPlaceholder.hasMatch(expected)) {
    if (actual is! String || actual.isEmpty) {
      out.add('$path: expected a random value, got ${_show(actual)}');
      return;
    }
    final previous = bound[expected];
    if (previous != null) {
      if (previous != actual) out.add('$path: $expected already matches another value');
      return;
    }
    if (bound.containsValue(actual)) {
      out.add('$path: $actual is already the value of another placeholder');
      return;
    }
    bound[expected] = actual;
    return;
  }
  if (expected == '<time>') {
    if (actual is! String || !_isoUtc.hasMatch(actual)) {
      out.add('$path: expected an ISO 8601 UTC time, got ${_show(actual)}');
    }
    return;
  }
  if (expected is Map) {
    if (actual is! Map) {
      out.add('$path: expected an object, got ${_show(actual)}');
      return;
    }
    for (final key in expected.keys) {
      if (!actual.containsKey(key)) {
        out.add('$path.$key: is missing');
        continue;
      }
      _collectDiffs(expected[key], actual[key], bound, '$path.$key', out);
    }
    for (final key in actual.keys) {
      if (!expected.containsKey(key)) out.add('$path.$key: is not in the golden');
    }
    return;
  }
  if (expected is List) {
    if (actual is! List) {
      out.add('$path: expected an array, got ${_show(actual)}');
      return;
    }
    if (expected.length != actual.length) {
      out.add('$path: has ${actual.length} items, the golden has ${expected.length}');
      return;
    }
    for (var i = 0; i < expected.length; i++) {
      _collectDiffs(expected[i], actual[i], bound, '$path[$i]', out);
    }
    return;
  }
  if (expected == actual) return;
  out.add('$path: ${_show(actual)} != ${_show(expected)}');
}

/// The JSON path of each difference: the text before `: `, which no path contains.
List<String> _pathsOf(List<String> differences) => [for (final d in differences) d.split(': ').first];

String _show(Object? value) {
  final text = jsonEncode(value);
  return text.length > 160 ? '${text.substring(0, 160)}...' : text;
}

/// A fresh copy of the passkeys fixture vault. Writes change the vault, so every case opens its own.
Future<KdbxFile> _freshVault() async {
  final bytes = base64.decode(kprpcFixtureVaultsBase64[_vaultFile]!);
  return KdbxFormat(null, null).read(bytes, Credentials(ProtectedValue.fromString(kprpcFixturePassword)));
}

/// Every entry of the vault, in the tree's order.
List<KdbxEntry> _allEntries(KdbxGroup group) {
  return [...group.entries.values, for (final sub in group.groups.values) ..._allEntries(sub)];
}

/// The stored state of one entry, in the shape of the golden `.state.json` files. The v1 `KPRPC JSON` string that kdbx.dart
/// writes next to the v2 configuration is dropped here (its presence is checked by the caller).
Map<String, Object?> _stateOf(KdbxEntry entry) {
  final strings = <String, Object?>{};
  for (final s in entry.stringEntries) {
    if (s.key.key == 'KPRPC JSON') continue;
    strings[s.key.key] = {'value': s.value?.getText() ?? '', 'protected': s.value is ProtectedValue};
  }
  final customIcon = entry.customIconUuid.get();
  // The custom data this port writes for a passkey: the configuration and the removal marker. (kdbx.dart does not let a
  // caller list every custom data key; a key the port wrote that the golden does not have is still reported, as missing
  // from the golden.)
  final customData = <String, Object?>{};
  for (final key in const ['KPRPC JSON', kPasskeyRemovedMarkerKey]) {
    final value = entry.getCustomData(key);
    if (value != null) customData[key] = key == 'KPRPC JSON' ? _semantic(jsonDecode(value)) : value;
  }
  return {
    'uuid': kprpcUuidHex(entry.uuid),
    'expires': entry.times.expires.get() ?? false,
    'expiryTime': _expiryText(entry),
    'iconId': entry.icon.get()?.index ?? 0,
    'customIconUuid': customIcon == null ? null : kprpcUuidHex(customIcon),
    'historyCount': entry.history.length,
    'history': [
      for (final old in entry.history) {'expires': old.times.expires.get() ?? false, 'expiryTime': _expiryText(old)},
    ],
    'strings': strings,
    'customData': customData,
    'parentGroupUuid': kprpcUuidHex(entry.parent.uuid),
  };
}

/// An expiry time in the golden's form, to the whole second, or null when the entry does not expire.
String? _expiryText(KdbxEntry entry) {
  if (!(entry.times.expires.get() ?? false)) return null;
  final time = entry.times.expiryTime.get()!.toUtc();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${time.year.toString().padLeft(4, '0')}-${two(time.month)}-${two(time.day)}T'
      '${two(time.hour)}:${two(time.minute)}:${two(time.second)}Z';
}

/// Sends one request and returns the parsed reply.
Future<Map<String, dynamic>> _send(
  KprpcDispatcher dispatcher,
  String method,
  String params,
  List<String> features,
) async {
  final text = await dispatcher.handle(
    '{"id":1,"method":"$method","params":$params}',
    KprpcCallContext(features: features, sessionKind: KprpcSessionKind.websocket),
  );
  expect(text, isNotNull);
  return jsonDecode(text!) as Map<String, dynamic>;
}

/// Differences from KeePassRPC that are NOT documented (CLAUDE.md) and are not normalised. Each case's test asserts that
/// its differences are exactly these JSON paths, so a change on either side fails the test until this list is revised.
/// Each one is reported in the change notes as an open question, with its effect.
const Map<String, ({List<String> reply, List<String> state})> _undocumentedDifferences = {
  // A new passkey entry: KeePassRPC gives its KPRPC JSON the default fields (username and password matchers), the port
  // writes none. The entry is never filled either way (behaviour NeverAutoFillNeverAutoSubmit).
  'passkey-05-create-new-entry.json': (reply: [], state: [r'$.state[5].customData.KPRPC JSON.fields']),
  'passkey-07-create-no-group.json': (reply: [], state: [r'$.state[5].customData.KPRPC JSON.fields']),
  // An existing entry with no Kee configuration: its url matcher is written with an explicit urlMatchMethod (the
  // database default) where KeePassRPC leaves it out (its meaning is the default), and it has no fields (as for the new
  // entries above). Its authenticationMethods now match KeePassRPC (["password", "passkey"]).
  'passkey-06-create-existing-entry.json': (
    reply: [],
    state: [
      r'$.state[1].customData.KPRPC JSON.matcherConfigs[0].urlMatchMethod',
      r'$.state[1].customData.KPRPC JSON.fields',
    ],
  ),
  // The text after the PASSKEY_ code of an invalid RP ID. KeePassRPC says "syntax"; the port adds the reason it found.
  'passkey-14-error-bad-rpid.json': (reply: [r'$.error.message', r'$.error.errors[0].message'], state: []),
};

void main() {
  // As in the other golden tests: the browser has no 64 bit integer accessors.
  setUpAll(() => KdbxFormat.dartWebWorkaround = kIsWeb);

  final passkeyCases = kprpcServiceGoldenCases.where((c) => c.method.contains('Passkey')).toList();

  test('there are 16 passkey cases, each with its golden reply', () {
    expect(passkeyCases, hasLength(16));
    for (final c in passkeyCases) {
      expect(kprpcGolden.containsKey(c.file), isTrue, reason: c.file);
    }
  });

  test('the vector COSE_Key is the public point of the vector key, in ES256 COSE form', () {
    final prefix = _coseEs256Prefix.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    expect(_vectorCoseKey, '$prefix${_vectorX}225820$_vectorY');
  });

  for (final c in passkeyCases) {
    test(c.file, () async {
      final vault = await _freshVault();
      var counter = 0;
      final port = FakeKprpcVaultPort(openFile: vault, identity: _identity);
      final service = KprpcService(
        port,
        standardIconsBase64: _standardIconPlaceholders,
        suffixRules: kTestSuffixRules,
        uuidGenerator: () => 'RND-${++counter}',
      );
      final dispatcher = KprpcDispatcher();
      service.registerOn(dispatcher);

      // A replay case: the prior request is sent first, on the same service, and must succeed
      final prior = kprpcGoldenPriorRequests[c.file];
      if (prior != null) {
        final priorReply = await _send(dispatcher, prior.method, prior.params, c.features);
        expect(priorReply.containsKey('error'), isFalse, reason: 'the prior request succeeds: $priorReply');
      }

      final reply = await _send(dispatcher, c.method, c.params, c.features);
      final golden = jsonDecode(kprpcGolden[c.file]!) as Map<String, dynamic>;
      final known = _undocumentedDifferences[c.file];
      final bound = <String, String>{};

      // (a) the reply. The attestation object is normalised the way the harness normalises it, after its key is checked
      // against the stored key of the entry it made.
      if (c.method == 'CreatePasskey' && reply.containsKey('result')) {
        final result = reply['result'] as Map<String, dynamic>;
        final attestation = result['attestationObject'] as String;
        final credentialId = result['credentialId'] as String;
        final createdUuid = result['entryUuid'] as String;
        final created = _allEntries(vault.body.rootGroup).singleWhere((e) => kprpcUuidHex(e.uuid) == createdUuid);
        final pem = KpexFields.readPrivateKeyPemForSigning(created)!;
        expect(
          _attestedCoseKey(attestation),
          PasskeyCrypto.publicKeyCose(pem),
          reason: 'the attestation carries the COSE key of the stored private key',
        );
        result['attestationObject'] = _normaliseAttestation(attestation, credentialId);
      }
      final replyDiffs = <String>[];
      _collectDiffs(golden, reply, bound, r'$', replyDiffs);
      expect(_pathsOf(replyDiffs), known?.reply ?? <String>[], reason: 'reply differences: ${replyDiffs.join('; ')}');

      if (c.method == 'GetPasskeyAssertion' && reply.containsKey('result')) {
        // The golden signature is RFC 6979 for this key and message (checked byte for byte above), and it verifies with
        // the vector key. The signed data is authenticatorData || SHA-256(clientDataJson), as in the request.
        final result = reply['result'] as Map<String, dynamic>;
        final authenticatorData = Base64Url.decodeStrict(result['authenticatorData'] as String)!;
        final request = (jsonDecode(c.params) as List<dynamic>).single as Map<String, dynamic>;
        final clientData = utf8.encode(request['clientDataJson'] as String);
        final signed = Uint8List.fromList([...authenticatorData, ...digest.sha256.convert(clientData).bytes]);
        final sig = EcdsaDer.decode(Base64Url.decodeStrict(result['signature'] as String))!;
        final point = Pkcs8Ec.domain.curve.createPoint(
          Pkcs8Ec.bigIntFromBytes(_hex(_vectorX)),
          Pkcs8Ec.bigIntFromBytes(_hex(_vectorY)),
        );
        final verifier = ECDSASigner()
          ..init(false, PublicKeyParameter<ECPublicKey>(ECPublicKey(point, Pkcs8Ec.domain)));
        final hash = Uint8List.fromList(digest.sha256.convert(signed).bytes);
        expect(
          verifier.verifySignature(hash, ECSignature(sig.r, sig.s)),
          isTrue,
          reason: 'verifies with the vector key',
        );
        expect(result['credentialPublicKey'], Base64Url.encode(_hex(_vectorCoseKey)));
      }

      // (b) the vault after the write: every golden state entry must match one entry, and there must be no other entry
      final stateDiffs = <String>[];
      if (kprpcGolden.containsKey(_stateFileOf(c.file))) {
        final goldenStates = jsonDecode(kprpcGolden[_stateFileOf(c.file)]!) as List<dynamic>;
        final actualEntries = _allEntries(vault.body.rootGroup);
        expect(actualEntries, hasLength(goldenStates.length), reason: 'the vault has the golden entries');
        final fixedUuids = {
          for (final s in goldenStates)
            if (!_randomPlaceholder.hasMatch((s as Map<String, dynamic>)['uuid'] as String)) s['uuid'],
        };
        final added = [
          for (final e in actualEntries)
            if (!fixedUuids.contains(kprpcUuidHex(e.uuid))) e,
        ];
        for (var i = 0; i < goldenStates.length; i++) {
          final expected = Map<String, dynamic>.of(goldenStates[i] as Map<String, dynamic>);
          final uuid = expected['uuid'] as String;
          final goldenCustomData = expected['customData'] as Map<String, dynamic>;
          expected['customData'] = {
            for (final kv in goldenCustomData.entries)
              kv.key: kv.key == 'KPRPC JSON' ? _semantic(jsonDecode(kv.value as String)) : kv.value,
          };
          final KdbxEntry actual;
          if (_randomPlaceholder.hasMatch(uuid)) {
            expect(added, hasLength(1), reason: 'one entry was added');
            actual = added.single;
          } else {
            actual = actualEntries.singleWhere((e) => kprpcUuidHex(e.uuid) == uuid);
          }
          final actualState = _stateOf(actual);
          if (c.file == 'passkey-07-create-no-group.json') {
            // Documented difference: KeePassRPC puts a new entry without a group in the root group, Kee Vault 2 in the
            // Kee home group (CLAUDE.md). Only this member is skipped, in every entry of this case.
            expected.remove('parentGroupUuid');
            actualState.remove('parentGroupUuid');
          }
          _collectDiffs(expected, actualState, bound, '\$.state[$i]', stateDiffs);
        }
      }
      if (kprpcGolden.containsKey(_stateFileOf(c.file))) {
        expect(
          _pathsOf(stateDiffs),
          known?.state ?? <String>[],
          reason: 'stored state differences: ${stateDiffs.join('; ')}',
        );
      } else {
        expect(stateDiffs, isEmpty);
      }
    });
  }
}

/// The golden file's name without `.json`, for its state file.
String _stateFileOf(String file) => '${file.substring(0, file.length - '.json'.length)}.state.json';
