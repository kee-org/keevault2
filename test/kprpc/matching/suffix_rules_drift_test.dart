@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:public_suffix/public_suffix.dart';

import 'package:keevault/kprpc/matching/domain_name.dart';

import 'suffix_rules_subset.g.dart';
import 'test_suffix_rules.dart';

// VM only: reads the real public suffix list from the asset file. It checks that the generated subset gives the same
// domain parts as the full list for every host the matching tests use, so the subset cannot drift from the list.
// If this fails, regenerate with: dart run tool/kprpc_matching/generate_suffix_subset.dart

void main() {
  test('the subset and the full list give the same domain parts for every test host', () {
    final full = SuffixRules.fromString(File('assets/public_suffix_list.dat').readAsStringSync());
    expect(kKprpcSuffixSubsetHosts, isNotEmpty);
    for (final host in kKprpcSuffixSubsetHosts) {
      final a = DomainName.tryParse(host, full);
      final b = DomainName.tryParse(host, kTestSuffixRules);
      expect(
        [b?.subDomain, b?.domain, b?.tld, b?.registrableDomain, b?.hostname],
        [a?.subDomain, a?.domain, a?.tld, a?.registrableDomain, a?.hostname],
        reason: 'host "$host"',
      );
      expect(b == null, a == null, reason: 'host "$host"');
    }
  });

  test('the subset holds only rules that the full list has', () {
    final full = SuffixRules.fromString(File('assets/public_suffix_list.dat').readAsStringSync());
    final fullRules = {for (final r in full.rules) (r.isException ? '!' : '') + r.labels};
    for (final r in kTestSuffixRules.rules) {
      expect(fullRules, contains((r.isException ? '!' : '') + r.labels));
    }
  });
}
