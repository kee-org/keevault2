import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/kprpc/jsonrpc/dispatcher.dart';
import 'package:keevault/kprpc/service/kprpc_service.dart';
import 'package:keevault/kprpc/service/vault_port.dart';

import '../kprpc_fixtures.g.dart';
import '../matching/test_suffix_rules.dart';
import '../test_helpers.dart';
import 'fake_vault_port.dart';
import 'golden_cases.g.dart';

// The key test of the read side: every AllDatabases, AllDatabasesAndIcons, AllIcons and FindEntries case of
// test/kprpc/golden/index.json is sent through a real KprpcDispatcher with KprpcService registered, over a WebSocket
// session, with the case's client features and the case's vault. The reply must equal the KeePassRPC golden response.
//
// Differences that the test removes, and nothing else:
// * random uuids. The service takes an injected generator that returns `RND-n`. Both sides are numbered in order of
//   first appearance as `<random-N>`, as the golden README describes. Fixture field uuids are not touched.
// * the standard icons. The goldens were made with the placeholders `STD0`..`STD68`, and so does this test.
// * multi-database goldens (`-and-overrides`). The app has one open vault, so each database is checked on its own,
//   against the element of the golden array that has its file name. The golden's `active` flag of the overrides
//   database is false because the main database is active there. A single-vault reply has it true, so it is set to
//   true on the golden side.
// * find-both-01 needs both databases open in one search. It is not run (see below).
//
// Write-side cases (AddEntry, UpdateEntry) are run by golden_write_test.dart. The GeneratePasswordFromProfile cases are
// run here too (see the end of main): their errors are compared as whole replies, and the one success is compared by
// what the harness recorded about it, because the password is random and the golden does not hold it.
//
// Run with: flutter test test/kprpc/service/golden_service_test.dart

const _mainIdentity = KprpcDatabaseIdentity(
  fileName: '/kprpc-fixtures/kprpc-main.kdbx',
  name: 'KeePassRPC fixture: main',
);
const _overridesIdentity = KprpcDatabaseIdentity(
  fileName: '/kprpc-fixtures/kprpc-overrides.kdbx',
  name: 'KeePassRPC fixture: overrides',
);
const _leakStatusIdentity = KprpcDatabaseIdentity(
  fileName: '/kprpc-fixtures/kprpc-leakstatus.kdbx',
  name: 'KeePassRPC fixture: leak status',
);

final List<String> _standardIconPlaceholders = [for (var i = 0; i < 69; i++) 'STD$i'];

const _readMethods = {'AllDatabases', 'AllDatabasesAndIcons', 'AllIcons', 'FindEntries'};
const _generateMethod = 'GeneratePasswordFromProfile';

final Map<String, KdbxFile> _vaults = {};

Future<KdbxFile> _openVault(String name) async {
  final cached = _vaults[name];
  if (cached != null) return cached;
  final bytes = base64.decode(kprpcFixtureVaultsBase64[name]!);
  final file = await KdbxFormat(null, null).read(bytes, Credentials(ProtectedValue.fromString(kprpcFixturePassword)));
  return _vaults[name] = file;
}

/// The vault whose file name appears in an AllIcons parameter list such as `["/kprpc-fixtures/kprpc-overrides.kdbx"]`.
String _vaultNamedBy(String params) =>
    params.contains('kprpc-overrides.kdbx') ? 'kprpc-overrides.kdbx' : 'kprpc-main.kdbx';

KprpcDatabaseIdentity _identityFor(String vault) {
  return switch (vault) {
    'kprpc-overrides.kdbx' => _overridesIdentity,
    'kprpc-leakstatus.kdbx' => _leakStatusIdentity,
    _ => _mainIdentity,
  };
}

/// Sends one request through the dispatcher and returns the parsed reply. [openVault] is the vault served.
Future<Map<String, dynamic>> _reply({
  required String method,
  required String params,
  required List<String> features,
  required KdbxFile vault,
  required KprpcDatabaseIdentity identity,
}) async {
  var counter = 0;
  final port = FakeKprpcVaultPort(openFile: vault, identity: identity);
  final service = KprpcService(
    port,
    standardIconsBase64: _standardIconPlaceholders,
    suffixRules: kTestSuffixRules,
    uuidGenerator: () => 'RND-${++counter}',
  );
  final dispatcher = KprpcDispatcher();
  service.registerOn(dispatcher);
  final text = await dispatcher.handle(
    '{"id":1,"method":"$method","params":$params}',
    KprpcCallContext(features: features, sessionKind: KprpcSessionKind.websocket),
  );
  expect(text, isNotNull);
  return jsonDecode(text!) as Map<String, dynamic>;
}

/// Replaces every uuid that is a generated value (`RND-n`, or `<random-n>` in a golden) with `<random-N>`, numbered
/// from 1 in order of first appearance in [json]. Maps keep their order, so the numbering follows the text.
Object? _renumber(Object? json, [Map<String, String>? numbering]) {
  final numbers = numbering ?? <String, String>{};
  Object? walk(Object? value) {
    if (value is Map) {
      final out = <String, Object?>{};
      for (final entry in value.entries) {
        final key = entry.key as String;
        final item = entry.value;
        if (key == 'uuid' && item is String && (item.startsWith('RND-') || item.startsWith('<random-'))) {
          out[key] = numbers.putIfAbsent(item, () => '<random-${numbers.length + 1}>');
        } else {
          out[key] = walk(item);
        }
      }
      return out;
    }
    if (value is List) return value.map(walk).toList();
    return value;
  }

  return walk(json);
}

/// Sets `active` to true everywhere, for the overrides database served on its own (see the library comment).
Object? _activeAsSingle(Object? json) {
  if (json is Map) {
    return {
      for (final entry in json.entries)
        entry.key: entry.key == 'active' && entry.value == false ? true : _activeAsSingle(entry.value),
    };
  }
  if (json is List) return json.map(_activeAsSingle).toList();
  return json;
}

void _expectSame(Object? actual, Object? expected, String what) {
  final difference = jsonDifference(actual, expected);
  expect(difference, isNull, reason: '$what differs from the golden at $difference');
}

void main() {
  // As in test/kprpc/matching/golden_find_entries_test.dart: the browser has no 64 bit integer accessors.
  setUpAll(() => KdbxFormat.dartWebWorkaround = kIsWeb);

  test('the case list has 86 read cases, 31 write cases that golden_write_test.dart runs, 17 generator cases and '
      '16 passkey cases that golden_passkey_test.dart runs', () {
    final read = kprpcServiceGoldenCases.where((c) => _readMethods.contains(c.method)).length;
    expect(read, 86);
    expect(kprpcServiceGoldenCases.where((c) => c.method == 'AddEntry' || c.method == 'UpdateEntry').length, 31);
    expect(kprpcServiceGoldenCases.where((c) => c.method == _generateMethod).length, 17);
    expect(kprpcServiceGoldenCases.where((c) => c.method.contains('Passkey')).length, 16);
    expect(kprpcServiceGoldenCases.length, 86 + 31 + 17 + 16);
  });

  for (final c in kprpcServiceGoldenCases) {
    if (!_readMethods.contains(c.method)) continue;

    if (c.file == 'find-both-01-urls-all-open.json') {
      test(c.file, () {}, skip: 'needs both databases open in one FindEntries search; the app holds one vault');
      continue;
    }

    test(c.file, () async {
      final golden = jsonDecode(kprpcGolden[c.file]!) as Map<String, dynamic>;
      final multi = c.vaults.length > 1;

      if (c.file == 'find-both-02-urls-db-selected.json') {
        // Both are open in KeePass, and dbFileName selects the overrides database. Served on its own, the overrides
        // database must give the same answer. Only `active` differs (see the library comment).
        final actual = await _reply(
          method: c.method,
          params: c.params,
          features: c.features,
          vault: await _openVault('kprpc-overrides.kdbx'),
          identity: _overridesIdentity,
        );
        _expectSame(_renumber(actual), _renumber(_activeAsSingle(golden)), c.file);
        return;
      }

      if (!multi || c.method == 'AllIcons') {
        // AllIcons answers for the database named by its parameter, so the vault is chosen by that name.
        final vault = multi ? _vaultNamedBy(c.params) : c.vaults.single;
        final actual = await _reply(
          method: c.method,
          params: c.params,
          features: c.features,
          vault: await _openVault(vault),
          identity: _identityFor(vault),
        );
        _expectSame(_renumber(actual), _renumber(golden), c.file);
        return;
      }

      // Several databases open in the golden. An error response does not depend on the vault, so it is compared as a
      // whole. A result is an array with one element per database, in the golden's order.
      if (golden.containsKey('error')) {
        final actual = await _reply(
          method: c.method,
          params: c.params,
          features: c.features,
          vault: await _openVault('kprpc-main.kdbx'),
          identity: _mainIdentity,
        );
        _expectSame(_renumber(actual), _renumber(golden), c.file);
        return;
      }

      final goldenElements = golden['result'] as List<dynamic>;
      expect(goldenElements, hasLength(c.vaults.length), reason: 'one result per open database');
      for (var i = 0; i < c.vaults.length; i++) {
        final vault = c.vaults[i];
        final actual = await _reply(
          method: c.method,
          params: c.params,
          features: c.features,
          vault: await _openVault(vault),
          identity: _identityFor(vault),
        );
        final actualElements = actual['result'] as List<dynamic>;
        expect(actualElements, hasLength(1), reason: '$vault is the only database served');
        final expected = i == 0 ? goldenElements[i] : _activeAsSingle(goldenElements[i]);
        _expectSame(_renumber(actualElements.single), _renumber(expected), '${c.file} ($vault)');
      }
    });
  }

  for (final c in kprpcServiceGoldenCases) {
    if (c.method != _generateMethod) continue;

    test(c.file, () async {
      final golden = jsonDecode(kprpcGolden[c.file]!) as Map<String, dynamic>;
      final vault = c.vaults.single;
      final actual = await _reply(
        method: c.method,
        params: c.params,
        features: c.features,
        vault: await _openVault(vault),
        identity: _identityFor(vault),
      );

      final summary = kprpcGoldenResultSummaries[c.file];
      if (summary == null) {
        // A validation error: ArgumentException, with the text C# gives, whole reply
        expect(golden.containsKey('error'), isTrue, reason: '${c.file} is a recorded error');
        _expectSame(actual, golden, c.file);
        return;
      }

      // The success is random. The golden holds a fixed text, and the summary says what the harness checked
      expect(golden, {'id': 1, 'result': '<redacted: generated password>'});
      expect(actual.keys, unorderedEquals(['id', 'result']));
      expect(actual['id'], 1);
      final password = actual['result'];
      expect(password is String, isTrue, reason: 'the result is a string');
      // Failure messages below never include the password
      _expectSatisfies(password as String, jsonDecode(c.params) as List<dynamic>, summary);
    });
  }
}

/// Checks a generated [password] against the profile in the request [params], and that [summary] (what the C# plugin's
/// result was checked against) names exactly the rules that profile asks for. Reports a broken rule by name only.
void _expectSatisfies(String password, List<dynamic> params, KprpcGoldenResultSummary summary) {
  final profile = params[0] as Map<String, dynamic>;
  final length = profile['length'] as int;
  final allowed = profile['allowedChars'] as String;
  final required = ((profile['requiredCharSets'] as List<dynamic>?) ?? const []).cast<String>();
  final maxRun = (profile['maxConsecutiveRepeats'] as int?) ?? 0;
  final lookAlike = (profile['excludeLookAlike'] as bool?) ?? false;
  final noRepeat = (profile['noRepeatingCharacters'] as bool?) ?? false;

  final rules = [
    'allowedChars',
    if (required.isNotEmpty) 'requiredCharSets',
    if (maxRun > 0) 'maxConsecutiveRepeats',
    if (lookAlike) 'excludeLookAlike',
    if (noRepeat) 'noRepeatingCharacters',
  ];
  expect(summary.satisfies, rules, reason: 'the summary names the rules the request asks for');
  expect(summary.length, length, reason: 'the summary has the requested length');

  expect(password.length, summary.length, reason: 'the password has the requested length');
  expect(password.split('').every(allowed.contains), isTrue, reason: 'allowedChars');
  for (final set in required) {
    expect(password.split('').any(set.contains), isTrue, reason: 'requiredCharSets');
  }
  if (maxRun > 0) {
    var run = 0;
    var longest = 0;
    for (var i = 0; i < password.length; i++) {
      run = i > 0 && password[i] == password[i - 1] ? run + 1 : 1;
      if (run > longest) longest = run;
    }
    expect(longest <= maxRun, isTrue, reason: 'maxConsecutiveRepeats');
  }
  if (lookAlike) {
    expect(password.split('').any('O0Il1|'.contains), isFalse, reason: 'excludeLookAlike');
  }
  if (noRepeat) {
    expect(password.split('').toSet().length, password.length, reason: 'noRepeatingCharacters');
  }
}
