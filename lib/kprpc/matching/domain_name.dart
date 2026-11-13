import 'package:public_suffix/public_suffix.dart';

import 'package:keevault/kprpc/matching/idn.dart';

/// A host split into subdomain, domain and public suffix, as KeePassRPC's `DomainPublicSuffix.DomainName`
/// (domain-public-suffix, DomainName.cs) computes it.
///
/// [tryParse] is the only constructor. It does not throw. Parts can be null exactly where the C# library leaves them
/// null, which includes hosts that have no registrable domain (single labels, IPv6 literals, `.local`).
class DomainName {
  DomainName._(this.subDomain, this.domain, this.tld);

  /// The labels to the left of [domain], or null.
  final String? subDomain;

  /// The label directly left of the public suffix, or null.
  final String? domain;

  /// The public suffix (C# `TLD`), or null.
  final String? tld;

  /// `domain.tld` (or just the suffix when there is no domain). Null when there is nothing to report.
  String? get registrableDomain {
    final out = StringBuffer();
    if (domain != null && domain!.isNotEmpty) out.write('$domain.');
    out.write(tld ?? '');
    if (out.isEmpty) return null;
    return out.toString();
  }

  /// `subDomain.domain.tld`, with empty parts left out. Null when there is nothing to report.
  String? get hostname {
    final out = StringBuffer();
    if (subDomain != null && subDomain!.isNotEmpty) out.write('$subDomain.');
    if (domain != null && domain!.isNotEmpty) out.write('$domain.');
    out.write(tld ?? '');
    if (out.isEmpty) return null;
    return out.toString();
  }

  /// Parses [domainString] with the rules in [suffixRules], as `DomainName.TryParse` does. The input is lower-cased
  /// first. Returns null where C# returns false (the parse threw).
  static DomainName? tryParse(String? domainString, SuffixRules suffixRules) {
    if (domainString == null) return null;
    try {
      final parsed = _parseDomainName(domainString.toLowerCase(), _RuleIndex.of(suffixRules));
      return DomainName._(parsed.subDomain?.toLowerCase(), parsed.domain?.toLowerCase(), parsed.tld?.toLowerCase());
    } catch (_) {
      return null;
    }
  }
}

enum _RuleType { exception, wildcard, normal }

/// The public suffix rules in the three lookup tables of C# `TLDRulesCache`: exception rules keyed by the name without
/// `!`, wildcard rules keyed by the name without `*.`, and normal rules keyed by the name.
class _RuleIndex {
  _RuleIndex._(this._exception, this._wildcard, this._normal);

  static final Expando<_RuleIndex> _cache = Expando<_RuleIndex>('kprpc domain rules');

  factory _RuleIndex.of(SuffixRules rules) {
    final cached = _cache[rules];
    if (cached != null) return cached;
    final exception = <String>{};
    final wildcard = <String>{};
    final normal = <String>{};
    for (final rule in rules.rules) {
      final labels = rule.labels;
      if (rule.isException) {
        exception.add(labels);
      } else if (labels.startsWith('*.')) {
        wildcard.add(labels.substring(2));
      } else {
        normal.add(labels);
      }
    }
    final index = _RuleIndex._(exception, wildcard, normal);
    _cache[rules] = index;
    return index;
  }

  final Set<String> _exception;
  final Set<String> _wildcard;
  final Set<String> _normal;

  bool contains(_RuleType type, String name) => switch (type) {
    _RuleType.exception => _exception.contains(name),
    _RuleType.wildcard => _wildcard.contains(name),
    _RuleType.normal => _normal.contains(name),
  };
}

class _Rule {
  const _Rule(this.name, this.type);

  final String name;
  final _RuleType type;
}

class _Parsed {
  const _Parsed(this.tld, this.domain, this.subDomain);

  static const _Parsed none = _Parsed(null, null, null);

  final String? tld;
  final String? domain;
  final String? subDomain;
}

/// Port of `DomainName.ParseDomainName`. Anything the C# code would throw on (a substring out of range, a null
/// dereference) throws here too, and [DomainName.tryParse] turns that into null.
_Parsed _parseDomainName(String domainString, _RuleIndex index) {
  if (domainString.trim().isEmpty) throw const FormatException('The domain cannot be blank');

  final isPunycode = domainString.contains('xn--');
  final unicodeString = isPunycode ? Idn.toUnicode(domainString) : domainString;

  if (unicodeString.startsWith('.')) return _Parsed.none;
  final allParts = unicodeString.split('.');
  if (allParts.last == 'local') return _Parsed.none;

  final rule = _findMatchingRule(unicodeString, index);
  if (rule == null) {
    if (allParts.length < 2) return _Parsed.none;
    final tld = _formatPart(allParts.last, isPunycode);
    final domain = _formatPart(allParts[allParts.length - 2], isPunycode);
    final subDomain = _formatPart(allParts.sublist(0, allParts.length - 2).join('.'), isPunycode);
    return _Parsed(tld, domain, subDomain);
  }

  String? tempSubDomainAndDomain;
  String? tld;
  switch (rule.type) {
    case _RuleType.normal:
      final tldIndex = _lastIndexOfChecked(unicodeString, '.${rule.name}');
      tempSubDomainAndDomain = _formatPart(unicodeString.substring(0, tldIndex), isPunycode);
      tld = _formatPart(unicodeString.substring(tldIndex + 1), isPunycode);
    case _RuleType.wildcard:
      var tldIndex = _lastIndexOfChecked(unicodeString, '.${rule.name}');
      final beforeSuffix = unicodeString.substring(0, tldIndex);
      tldIndex = _lastIndexOfChecked(beforeSuffix, '.');
      tempSubDomainAndDomain = _formatPart(unicodeString.substring(0, tldIndex), isPunycode);
      tld = _formatPart(unicodeString.substring(tldIndex + 1), isPunycode);
    case _RuleType.exception:
      final labelsIndex = rule.name.indexOf('.');
      if (labelsIndex < 0) throw const FormatException('Exception rule without a label separator');
      final tldIndex = _indexOfChecked(unicodeString, rule.name.substring(labelsIndex));
      tempSubDomainAndDomain = _formatPart(unicodeString.substring(0, tldIndex), isPunycode);
      tld = _formatPart(unicodeString.substring(tldIndex + 1), isPunycode);
  }

  // C# calls Split on the result, which is a null dereference when the part is empty.
  if (tempSubDomainAndDomain == null) throw StateError('Null domain part');
  final remaining = tempSubDomainAndDomain.split('.');
  final domain = remaining.last;
  String? subDomain;
  if (remaining.length > 1) {
    subDomain = tempSubDomainAndDomain.substring(0, tempSubDomainAndDomain.length - domain.length - 1);
  }
  return _Parsed(tld, domain, subDomain);
}

/// `FormatPartOutput`: empty parts become null, and punycode mode encodes each label.
String? _formatPart(String part, bool usePunycode) {
  if (part.isEmpty) return null;
  return usePunycode ? Idn.toAscii(part) : part;
}

/// `String.LastIndexOf` where a result of -1 makes the C# `Substring` throw.
int _lastIndexOfChecked(String s, String pattern) {
  final i = s.lastIndexOf(pattern);
  if (i < 0) throw const FormatException('Substring out of range');
  return i;
}

int _indexOfChecked(String s, String pattern) {
  final i = s.indexOf(pattern);
  if (i < 0) throw const FormatException('Substring out of range');
  return i;
}

/// `FindMatchingTLDRule`: walks the labels from the right. An exception rule wins as soon as it is found. Otherwise the
/// rule with the most labels wins (the first one found when counts are equal).
_Rule? _findMatchingRule(String domainString, _RuleIndex index) {
  final parts = domainString.split('.').reversed.toList();
  var checkAgainst = '';
  final matches = <_Rule>[];
  for (final part in parts) {
    checkAgainst = '$part.$checkAgainst';
    if (checkAgainst.endsWith('.')) checkAgainst = checkAgainst.substring(0, checkAgainst.length - 1);
    for (final type in _RuleType.values) {
      if (index.contains(type, checkAgainst)) {
        final rule = _Rule(checkAgainst, type);
        if (type == _RuleType.exception) return rule;
        matches.add(rule);
      }
    }
  }
  if (matches.isEmpty) return null;
  var best = matches.first;
  for (final candidate in matches) {
    if (_labelCount(candidate.name) > _labelCount(best.name)) best = candidate;
  }
  return best;
}

int _labelCount(String name) => name.split('.').length;
