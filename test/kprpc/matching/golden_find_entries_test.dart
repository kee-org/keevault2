import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/kprpc/matching/kprpc_entry_config.dart';
import 'package:keevault/kprpc/matching/kprpc_matcher.dart';

import 'test_suffix_rules.dart';

import '../kprpc_fixtures.g.dart';
import 'find_entries_cases.g.dart';

// The golden check: every single-vault FindEntries case in test/kprpc/golden/index.json, run against the fixture vault
// with KprpcMatcher, must return the golden result (uniqueID and matchAccuracy, in order). The two find-both cases open
// two databases in one KeePass and are not run here (see find_entries_cases.g.dart).
//
// Run with: flutter test test/kprpc/matching/golden_find_entries_test.dart

final Map<String, KdbxFile> _vaults = {};

Future<KdbxFile> _openVault(String name) async {
  final cached = _vaults[name];
  if (cached != null) return cached;
  final bytes = base64.decode(kprpcFixtureVaultsBase64[name]!);
  final file = await KdbxFormat(null, null).read(bytes, Credentials(ProtectedValue.fromString(kprpcFixturePassword)));
  return _vaults[name] = file;
}

/// The uuid as 32 upper-case hex characters, as the golden files write it.
String _uuidHex(KdbxEntry entry) {
  final out = StringBuffer();
  for (final b in entry.uuid.toBytes()) {
    out.write(b.toRadixString(16).padLeft(2, '0'));
  }
  return out.toString().toUpperCase();
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    KdbxFormat.dartWebWorkaround = kIsWeb;
  });

  test('the golden cases are the 65 single-vault FindEntries cases', () {
    expect(kprpcFindEntriesGoldenCases, hasLength(65));
    expect(kprpcFindEntriesGoldenCases.every((c) => !c.file.startsWith('find-both-')), isTrue);
  });

  test('the golden set is not trivial: many cases return entries, and some return none', () {
    final withResults = kprpcFindEntriesGoldenCases.where((c) {
      final golden = jsonDecode(kprpcGolden[c.file]!) as Map<String, dynamic>;
      return ((golden['result'] as List<dynamic>?) ?? const []).isNotEmpty;
    }).length;
    expect(withResults, greaterThan(30));
    expect(kprpcFindEntriesGoldenCases.length - withResults, greaterThan(10));
  });

  for (final c in kprpcFindEntriesGoldenCases) {
    test(c.file, () async {
      final file = await _openVault(c.vault);
      final params = jsonDecode(c.params) as List<dynamic>;
      expect(params, hasLength(6));
      expect(params[3], '', reason: 'dbFileName is only used with two open databases');

      final urls = (params[0] as List<dynamic>).cast<String>();
      final golden = jsonDecode(kprpcGolden[c.file]!) as Map<String, dynamic>;
      expect(golden.containsKey('error'), isFalse, reason: 'golden responses for FindEntries are results');
      final expected = [
        for (final e in (golden['result'] as List<dynamic>?) ?? const <dynamic>[])
          {'uniqueID': (e as Map<String, dynamic>)['uniqueID'], 'matchAccuracy': e['matchAccuracy']},
      ];

      final matches = KprpcMatcher(file, suffixRules: kTestSuffixRules).findEntries(
        urls: urls,
        requireFullUrlMatches: params[1] as bool,
        uuid: params[2] as String,
        freeTextSearch: params[4] as String,
        username: params[5] as String,
      );
      final actual = [
        for (final m in matches) {'uniqueID': _uuidHex(m.entry), 'matchAccuracy': m.matchAccuracy},
      ];
      expect(actual, expected);
    });
  }

  group('our configuration reader against kdbx.dart browserSettings', () {
    for (final vault in kprpcFixtureVaultsBase64.keys) {
      test('every entry of $vault', () async {
        final file = await _openVault(vault);
        final defaultMethod = KprpcDatabaseSettings.fromFile(file).defaultMethod;
        final entries = file.body.rootGroup.getAllEntries().values;
        var kdbxUnreadable = 0;
        for (final entry in entries) {
          final title = entry.getString(KdbxKeyCommon.TITLE)?.getText();
          final ours = KprpcEntryConfig.forEntry(entry, defaultMethod);
          final BrowserEntrySettings kdbx;
          try {
            kdbx = entry.browserSettings;
          } catch (_) {
            // kdbx.dart throws while parsing an invalid regular expression. Our reader does not.
            kdbxUnreadable++;
            continue;
          }
          final kdbxUrlMatcher = kdbx.matcherConfigs.where((m) => m.matcherType == EntryMatcherType.Url).firstOrNull;
          expect(ours.hasUrlMatcher, kdbxUrlMatcher != null, reason: 'Url matcher presence for "$title"');
          expect(
            ours.hide,
            kdbx.matcherConfigs.any((m) => m.matcherType == EntryMatcherType.Hide),
            reason: 'Hide for "$title"',
          );
          expect(
            ours.urlMethod.wireName,
            (kdbxUrlMatcher?.urlMatchMethod ?? MatchAccuracy.Domain).name,
            reason: 'URL method for "$title"',
          );
          expect(ours.altUrls, kdbx.includeUrls.whereType<String>().toList(), reason: 'altUrls for "$title"');
          expect(
            ours.regExUrls,
            kdbx.includeUrls.whereType<RegExp>().map((r) => r.pattern).toList(),
            reason: 'regExUrls for "$title"',
          );
          expect(ours.blockedUrls, kdbx.excludeUrls.whereType<String>().toList(), reason: 'blockedUrls for "$title"');
          expect(
            ours.regExBlockedUrls,
            kdbx.excludeUrls.whereType<RegExp>().map((r) => r.pattern).toList(),
            reason: 'regExBlockedUrls for "$title"',
          );
        }
        // ignore: avoid_print
        print('$vault: ${entries.length} entries, $kdbxUnreadable unreadable through kdbx.dart browserSettings');
      });
    }
  });
}
