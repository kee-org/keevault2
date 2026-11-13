import 'package:public_suffix/public_suffix.dart';

import 'suffix_rules_subset.g.dart';

/// The public suffix rules for the matching tests, on every platform. This is the subset generated from the real list
/// (see tool/kprpc_matching/generate_suffix_subset.dart). It replaces loading assets/public_suffix_list.dat through
/// rootBundle, which hangs under `flutter test --platform chrome`. drift_test.dart checks the subset against the list.
final SuffixRules kTestSuffixRules = SuffixRules.fromString(kKprpcSuffixRulesSubset);
