import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as imagelib;
import 'package:kdbx/kdbx.dart';
import 'package:keevault/kprpc/jsonrpc/dispatcher.dart';
import 'package:keevault/kprpc/service/kdbx_to_dto.dart';
import 'package:keevault/kprpc/service/kprpc_service.dart';
import 'package:keevault/kprpc/service/vault_port.dart';

import '../dto/golden_write_params.dart';
import '../kprpc_fixtures.g.dart';
import '../matching/test_suffix_rules.dart';
import 'fake_vault_port.dart';
import 'golden_cases.g.dart';

// The key test of the write side. Each AddEntry and UpdateEntry case of test/kprpc/golden/index.json is sent through a
// real KprpcDispatcher with KprpcService registered, over a WebSocket session, with the case's client features and a
// fresh copy of its fixture vault. The reply must equal the KeePassRPC golden response, and the vault afterwards must
// hold the entry that the golden state describes.
//
// What the comparison allows, and nothing else:
// * Random values. KeePassRPC's random values are `<random-N>` in the goldens (README: "Normalisation"). The port
//   generates `RND-n` for field uuids, and kdbx.dart makes a random uuid for a new entry and for a new custom icon.
//   Each placeholder must match one value, and different placeholders must match different values. The numbering in
//   the golden does not have to match the port's order.
// * The KPRPC JSON custom data is compared as data, not as text. Both sides are decoded, and empty arrays and absent
//   members are treated as equal (C# writes `"altUrls":[]`, kdbx.dart omits empty lists). See [_semantic].
// * The v1 `KPRPC JSON` string that kdbx.dart writes next to the v2 configuration is not compared. Its presence is
//   checked. KeePassRPC writes only v2, except for an entry that had a v1 string, which it keeps (golden updateentry-09).
// * The standard icons are the placeholders `STD0`..`STD68`, as in the read goldens.
// * addentry-06 is served with its vault as the only open database, so its `db.active` is true. The golden has false,
//   because the main vault is active there.
// * Expiry times are compared to the whole second. C# keeps the fraction of a second that a client sends (the state of
//   updateentry-14 holds `.1234567`), and the reply shows whole seconds. This port keeps the fraction to the
//   microsecond in memory, but kdbx.dart stores times to the second, so a stored value is compared without the
//   fraction. That is a deliberate difference, and the test of updateentry-14 says so explicitly.
// * A golden that is an error reply (the malformed expiryTime cases) must be matched by the whole reply. The state must
//   then show that nothing was written: no new entry for AddEntry, and the updated entry as it was, with no history
//   item, for UpdateEntry.
//
// Run with: flutter test test/kprpc/service/golden_write_test.dart

const _mainIdentity = KprpcDatabaseIdentity(
  fileName: '/kprpc-fixtures/kprpc-main.kdbx',
  name: 'KeePassRPC fixture: main',
);
const _overridesIdentity = KprpcDatabaseIdentity(
  fileName: '/kprpc-fixtures/kprpc-overrides.kdbx',
  name: 'KeePassRPC fixture: overrides',
);

final List<String> _standardIconPlaceholders = [for (var i = 0; i < 69; i++) 'STD$i'];

final RegExp _randomPlaceholder = RegExp(r'^<random-\d+>$');

/// The golden file's name without `.json`, for its state file.
String _stateFileOf(String file) => '${file.substring(0, file.length - '.json'.length)}.state.json';

/// The vault and identity a request is about: the overrides vault when its `dbFileName` names it.
({String vault, KprpcDatabaseIdentity identity}) _targetOf(String params) {
  if (params.contains('kprpc-overrides.kdbx')) {
    return (vault: 'kprpc-overrides.kdbx', identity: _overridesIdentity);
  }
  return (vault: 'kprpc-main.kdbx', identity: _mainIdentity);
}

/// A fresh copy of a fixture vault. Writes change the vault, so every case opens its own.
Future<KdbxFile> _freshVault(String name) async {
  final bytes = base64.decode(kprpcFixtureVaultsBase64[name]!);
  return KdbxFormat(null, null).read(bytes, Credentials(ProtectedValue.fromString(kprpcFixturePassword)));
}

/// Null fields of [json] are not compared; empty arrays are dropped; so `KPRPC JSON` compares by meaning.
Object? _semantic(Object? json) {
  if (json is Map) {
    final out = <String, Object?>{};
    for (final entry in json.entries) {
      final value = _semantic(entry.value);
      if (value == null) continue;
      if (value is List && value.isEmpty) continue;
      out[entry.key as String] = value;
    }
    // kdbx.dart writes no matcherType for a custom matcher (its default); KeePassRPC writes "Custom"
    if (out.containsKey('customMatcher') && !out.containsKey('matcherType')) out['matcherType'] = 'Custom';
    return out;
  }
  if (json is List) return [for (final item in json) _semantic(item)];
  return json;
}

/// Compares [actual] with the golden [expected]. Returns where they first differ, or null. [bound] holds the value
/// each `<random-N>` placeholder matched.
String? _diff(
  Object? expected,
  Object? actual,
  Map<String, String> bound,
  String path, {
  Set<String> skipPaths = const {},
}) {
  if (skipPaths.contains(path)) return null;
  if (expected is String && _randomPlaceholder.hasMatch(expected)) {
    if (actual is! String || actual.isEmpty) return '$path: expected a random value, got ${_show(actual)}';
    final previous = bound[expected];
    if (previous != null) {
      return previous == actual ? null : '$path: $expected already matches another value';
    }
    if (bound.containsValue(actual)) return '$path: $actual is already the value of another placeholder';
    bound[expected] = actual;
    return null;
  }
  if (expected is Map) {
    if (actual is! Map) return '$path: expected an object, got ${_show(actual)}';
    for (final key in {...expected.keys, ...actual.keys}) {
      if (!expected.containsKey(key)) return '$path.$key is not in the golden';
      if (!actual.containsKey(key)) return '$path.$key is missing';
      final difference = _diff(expected[key], actual[key], bound, '$path.$key', skipPaths: skipPaths);
      if (difference != null) return difference;
    }
    return null;
  }
  if (expected is List) {
    if (actual is! List) return '$path: expected an array, got ${_show(actual)}';
    if (expected.length != actual.length) {
      return '$path has ${actual.length} items, the golden has ${expected.length}';
    }
    for (var i = 0; i < expected.length; i++) {
      final difference = _diff(expected[i], actual[i], bound, '$path[$i]', skipPaths: skipPaths);
      if (difference != null) return difference;
    }
    return null;
  }
  if (expected is num && actual is num) {
    return expected == actual ? null : '$path: $actual != $expected';
  }
  if (expected == actual) return null;
  return '$path: ${_show(actual)} != ${_show(expected)}';
}

/// Two base64 PNGs with the same size and the same pixels. Their bytes may differ, as the encoders differ.
bool _samePixels(String expected, String actual) {
  final a = imagelib.decodePng(base64.decode(expected));
  final b = imagelib.decodePng(base64.decode(actual));
  if (a == null || b == null) return false;
  if (a.width != b.width || a.height != b.height) return false;
  // Compared per pixel: an RGB and an RGBA encoding of the same picture have different byte counts
  for (var y = 0; y < a.height; y++) {
    for (var x = 0; x < a.width; x++) {
      final p = a.getPixel(x, y);
      final q = b.getPixel(x, y);
      if (p.r != q.r || p.g != q.g || p.b != q.b || p.a != q.a) return false;
    }
  }
  return true;
}

String _show(Object? value) {
  final text = jsonEncode(value);
  return text.length > 160 ? '${text.substring(0, 160)}...' : text;
}

/// An expiry time as the golden state files write it, but to the whole second (see the library comment), or null when
/// the entry does not expire. KeePass keeps a meaningless time on an entry that does not expire, so none is compared.
String? _expiryText(KdbxEntry entry) {
  if (!(entry.times.expires.get() ?? false)) return null;
  final time = entry.times.expiryTime.get()!.toUtc();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${time.year.toString().padLeft(4, '0')}-${two(time.month)}-${two(time.day)}T'
      '${two(time.hour)}:${two(time.minute)}:${two(time.second)}Z';
}

/// The golden state with every expiry time cut to the whole second, the same cut as [_expiryText] makes.
Map<String, dynamic> _wholeSeconds(Map<String, dynamic> state) {
  String? cut(Object? time) => time == null ? null : (time as String).replaceFirst(RegExp(r'\.\d+Z$'), 'Z');
  return {
    ...state,
    'expiryTime': cut(state['expiryTime']),
    'history': [
      for (final item in state['history'] as List<dynamic>)
        {...(item as Map<String, dynamic>), 'expiryTime': cut(item['expiryTime'])},
    ],
  };
}

/// The stored state of one entry, in the shape of the golden `.state.json` files (plus the v1 string, checked
/// separately).
Map<String, Object?> _stateOf(KdbxEntry entry) {
  final strings = <String, Object?>{};
  for (final s in entry.stringEntries) {
    strings[s.key.key] = {'value': s.value?.getText() ?? '', 'protected': s.value is ProtectedValue};
  }
  final customIcon = entry.customIconUuid.get();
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
    'customData': {if (entry.getCustomData('KPRPC JSON') != null) 'KPRPC JSON': entry.getCustomData('KPRPC JSON')},
  };
}

KdbxEntry? _findEntry(KdbxGroup group, String hex) {
  for (final entry in group.entries.values) {
    if (kprpcUuidHex(entry.uuid) == hex) return entry;
  }
  for (final sub in group.groups.values) {
    final found = _findEntry(sub, hex);
    if (found != null) return found;
  }
  return null;
}

void main() {
  // As in the read golden test: the browser has no 64 bit integer accessors.
  setUpAll(() => KdbxFormat.dartWebWorkaround = kIsWeb);

  final writeCases = kprpcServiceGoldenCases.where((c) => c.method == 'AddEntry' || c.method == 'UpdateEntry');

  test('there are 31 write cases, and each has its request text and its state', () {
    expect(writeCases, hasLength(31));
    for (final c in writeCases) {
      expect(kprpcGoldenWriteParams.containsKey(c.file), isTrue, reason: c.file);
      expect(kprpcGolden.containsKey(_stateFileOf(c.file)), isTrue, reason: c.file);
    }
  });

  test('updateentry-14: C# keeps the fraction of a second, this port stores whole seconds (deliberate difference)', () {
    final state =
        (jsonDecode(kprpcGolden['updateentry-14-expiry-fraction.state.json']!) as List<dynamic>).single
            as Map<String, dynamic>;
    final reply = jsonDecode(kprpcGolden['updateentry-14-expiry-fraction.json']!) as Map<String, dynamic>;
    // The plugin keeps all seven digits it was sent, and says whole seconds on the wire
    expect(state['expiryTime'], '2032-07-08T09:10:11.1234567Z');
    expect((reply['result'] as Map<String, dynamic>)['expiryTime'], '2032-07-08T09:10:11Z');
    // The comparison below cuts the golden state to the second, as kdbx.dart does when it stores a time
    expect(_wholeSeconds(state)['expiryTime'], '2032-07-08T09:10:11Z');
  });

  for (final c in writeCases) {
    test(c.file, () async {
      final target = _targetOf(c.params);
      final vault = await _freshVault(target.vault);
      var counter = 0;
      final port = FakeKprpcVaultPort(openFile: vault, identity: target.identity);
      final service = KprpcService(
        port,
        standardIconsBase64: _standardIconPlaceholders,
        suffixRules: kTestSuffixRules,
        uuidGenerator: () => 'RND-${++counter}',
      );
      final dispatcher = KprpcDispatcher();
      service.registerOn(dispatcher);
      final entriesBefore = vault.body.rootGroup.getAllEntries().length;

      final text = await dispatcher.handle(
        '{"id":1,"method":"${c.method}","params":${c.params}}',
        KprpcCallContext(features: c.features, sessionKind: KprpcSessionKind.websocket),
      );
      expect(text, isNotNull);
      final reply = jsonDecode(text!) as Map<String, dynamic>;

      final golden = jsonDecode(kprpcGolden[c.file]!) as Map<String, dynamic>;
      final stateGolden = jsonDecode(kprpcGolden[_stateFileOf(c.file)]!) as List<dynamic>;

      if (golden.containsKey('error')) {
        // A recorded failure: the same error reply, and nothing written (see the library comment)
        expect(_diff(golden, reply, {}, r'$'), isNull, reason: 'error reply differs from the golden');
        expect(vault.body.rootGroup.getAllEntries().length, entriesBefore, reason: 'no entry was added');
        if (c.method == 'AddEntry') {
          expect(stateGolden, isEmpty, reason: 'the golden state shows that no entry was added');
        } else {
          final unchanged = _findEntry(vault.body.rootGroup, _oldUuidOf(c));
          expect(unchanged, isNotNull);
          expect(
            _diff(_wholeSeconds(stateGolden.single as Map<String, dynamic>), _stateOf(unchanged!), {}, r'$.state'),
            isNull,
          );
          expect(unchanged.history, isEmpty, reason: 'a rejected update leaves no history item');
        }
        return;
      }
      expect(reply.containsKey('error'), isFalse, reason: 'the write failed: ${text.substring(0, 200)}');

      if (c.file == 'addentry-06-other-database-by-filename.json') {
        (golden['result'] as Map<String, dynamic>)['db'] = {
          ...(golden['result'] as Map<String, dynamic>)['db'] as Map<String, dynamic>,
          'active': true,
        };
      }

      // (a) the reply
      final replyBound = <String, String>{};
      final replyDifference = _diff(golden, reply, replyBound, r'$', skipPaths: _upscaledIconPaths(c.file));
      expect(replyDifference, isNull, reason: 'reply differs from the golden');
      if (_upscaledIconPaths(c.file).isNotEmpty) {
        // The golden icon is KeePass's 16x16 upscale of the sent 4x4 PNG, which cannot be reproduced. What the reply
        // must show is the picture that was sent.
        final sent = (jsonDecode(c.params) as List<dynamic>).first as Map<String, dynamic>;
        final sentPng = (sent['icon'] as Map<String, dynamic>)['base64'] as String;
        final shownPng =
            ((reply['result'] as Map<String, dynamic>)['icon'] as Map<String, dynamic>)['base64'] as String;
        expect(_samePixels(sentPng, shownPng), isTrue, reason: 'the reply shows a different picture');
      }

      // The entry the write is about: the new one (its uniqueID is in the reply), or the one that was updated
      final result = reply['result'] as Map<String, dynamic>;
      final entryHex = c.method == 'AddEntry' ? result['uniqueID'] as String : _oldUuidOf(c);
      final entry = _findEntry(vault.body.rootGroup, entryHex);
      expect(entry, isNotNull, reason: 'the written entry is in the vault');
      final goldenState = stateGolden.single as Map<String, dynamic>;
      final actualState = _stateOf(entry!);

      // (b) the stored entry. The v1 string is checked for presence and then removed from both sides.
      final stateActual = Map<String, Object?>.of(actualState);
      final actualStrings = Map<String, Object?>.of(stateActual['strings'] as Map<String, Object?>);
      expect(actualStrings.containsKey('KPRPC JSON'), isTrue, reason: 'kdbx.dart writes the v1 string too');
      actualStrings.remove('KPRPC JSON');
      stateActual['strings'] = actualStrings;
      final goldenStrings = Map<String, dynamic>.of(goldenState['strings'] as Map<String, dynamic>)
        ..remove('KPRPC JSON');
      final goldenNoV1 = _wholeSeconds(goldenState)..['strings'] = goldenStrings;

      final stateBound = Map<String, String>.of(replyBound);
      goldenNoV1.remove('customData');
      stateActual.remove('customData');
      final stateDifference = _diff(goldenNoV1, stateActual, stateBound, r'$.state');
      expect(stateDifference, isNull, reason: 'stored entry differs from the golden state');

      // The v2 configuration, compared by meaning
      final goldenCustomData = goldenState['customData'] as Map<String, dynamic>;
      final goldenV2 = _semantic(jsonDecode(goldenCustomData['KPRPC JSON'] as String));
      final actualCustomData = actualState['customData']! as Map<String, Object?>;
      final actualV2 = _semantic(jsonDecode(actualCustomData['KPRPC JSON']! as String));
      final v2Difference = _diff(goldenV2, actualV2, stateBound, r'$.KPRPC_JSON');
      expect(v2Difference, isNull, reason: 'KPRPC JSON differs from the golden configuration');
    });
  }
}

/// The JSON paths whose golden value is not reproducible. addentry-03 sends a 4x4 PNG as a new custom icon. KeePassRPC
/// answers with its own 16x16 upscale of that picture (golden README, "One further platform artefact"), and stores it
/// at 16x16. This port stores the icon at its own size, so it can only match the picture, not the bytes or the size.
Set<String> _upscaledIconPaths(String file) {
  return file == 'addentry-03-level1-custom-icon-base64.json' ? {r'$.result.icon.base64'} : const {};
}

/// The uuid of the entry an UpdateEntry case updates: the `oldLoginUuid` parameter, in hex.
String _oldUuidOf(KprpcServiceGoldenCase c) {
  final params = jsonDecode(c.params) as List<dynamic>;
  return (params[1] as String).toUpperCase();
}
