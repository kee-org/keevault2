import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/kprpc/matching/kprpc_matcher.dart';
import 'package:keevault/kprpc/matching/match_accuracy.dart';

import 'test_suffix_rules.dart';

import 'csharp_accuracy_cases.g.dart';

// The accuracy table is KeePassRPCTest/URLMatchTest.cs CalculatesCorrectMatchAccuracyScore (75 rows, generated). Each row
// is one entry with the URL and method, searched with one URL. KeePassRPC's test calls BestMatchAccuracyForAnyURL
// directly. Here the same answer comes through findEntries, where an accuracy of 0 means the entry is not returned.

KdbxFile _vaultWithEntry(String url, KprpcUrlMatchMethod method, {Map<String, String> overrides = const {}}) {
  final file = KdbxFormat().create(Credentials(ProtectedValue.fromString('test')), 'test');
  // Set the database settings before any entry is created: KdbxEntry.create reads and caches them, and kdbx.dart's
  // browserSettings setter does not clear that cache (kdbx_meta.dart:190-194), so a later set would be ignored.
  file.body.meta.browserSettings = BrowserDbSettings(matchedURLAccuracyOverrides: overrides);
  final entry = KdbxEntry.create(file, file.body.rootGroup);
  entry.setString(KdbxKeyCommon.TITLE, PlainValue('entry'));
  entry.setString(KdbxKeyCommon.URL, PlainValue(url));
  entry.setCustomData(
    'KPRPC JSON',
    jsonEncode({
      'version': 2,
      'matcherConfigs': [
        {'matcherType': 'Url', 'urlMatchMethod': method.wireName},
      ],
    }),
  );
  file.body.rootGroup.addEntry(entry);
  return file;
}

int _accuracyOf(KdbxFile file, String search) {
  final matches = KprpcMatcher(file, suffixRules: kTestSuffixRules).findEntries(urls: [search]);
  return matches.isEmpty ? 0 : matches.single.matchAccuracy;
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    KdbxFormat.dartWebWorkaround = kIsWeb;
  });

  test('the generated table has the 75 rows of CalculatesCorrectMatchAccuracyScore', () {
    expect(kCsharpAccuracyCases, hasLength(75));
  });

  for (final row in kCsharpAccuracyCases) {
    final (entryUrl, searchUrl, method, expected) = row;
    test('entry $entryUrl (${method.wireName}) against $searchUrl', () {
      final file = _vaultWithEntry(entryUrl, method);
      expect(_accuracyOf(file, searchUrl), expected);
    });
  }

  group('match method selection (SelectsCorrectMatchAccuracyMethod)', () {
    // The method is seen through accuracy: with Hostname, a different subdomain does not match, and with Domain it does.
    KdbxFile withOverride(KprpcUrlMatchMethod entryMethod, Map<String, String> overrides) =>
        _vaultWithEntry('https://www1.kee.pm', entryMethod, overrides: overrides);

    test('an override for the registrable domain of the searched URL replaces the entry method', () {
      // Entry Domain would match www2.kee.pm (accuracy 10). Override kee.pm to Hostname: hostnames differ, so no match.
      expect(_accuracyOf(withOverride(KprpcUrlMatchMethod.domain, {}), 'https://www2.kee.pm'), 10);
      expect(_accuracyOf(withOverride(KprpcUrlMatchMethod.domain, {'kee.pm': 'Hostname'}), 'https://www2.kee.pm'), 0);
    });

    test('an override does not apply when the registrable domain differs', () {
      expect(_accuracyOf(withOverride(KprpcUrlMatchMethod.domain, {'other.pm': 'Exact'}), 'https://www2.kee.pm'), 10);
    });

    test('an override is keyed exactly by the registrable domain', () {
      expect(_accuracyOf(withOverride(KprpcUrlMatchMethod.domain, {'KEE.PM': 'Exact'}), 'https://www2.kee.pm'), 10);
    });
  });
}
