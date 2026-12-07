import 'package:kdbx/kdbx.dart';
import 'package:public_suffix/public_suffix.dart';

import 'package:keevault/kprpc/matching/kprpc_entry_config.dart';
import 'package:keevault/kprpc/matching/match_accuracy.dart';
import 'package:keevault/kprpc/matching/url_summary.dart';
import 'package:keevault/kprpc/placeholders/placeholder_resolver.dart';
import 'package:keevault/kprpc/service/secret_field_guard.dart';
import 'package:keevault/logging/logger.dart';

/// Called once per entry and pattern when a regular expression cannot be compiled. The pattern is skipped, as in
/// KeePassRPC's matching, which replaces its message box with this hook. Do not log the arguments: they are user data.
typedef KprpcInvalidRegexCallback = void Function(KdbxEntry entry, String pattern);

/// Called once per entry whose Kee configuration cannot be read. KeePassRPC then matches the entry with the default
/// configuration (see [KprpcMatcher.findEntries]).
typedef KprpcEntryConfigErrorCallback = void Function(KdbxEntry entry);

/// One entry returned by [KprpcMatcher.findEntries], with the accuracy KeePassRPC reports for it.
class KprpcMatch {
  const KprpcMatch(this.entry, this.matchAccuracy);

  final KdbxEntry entry;

  /// One of the [KprpcMatchAccuracy] levels.
  final int matchAccuracy;
}

/// Thrown where KeePassRPC throws: a uuid that is not 32 hex characters, or a home group (`RootUUID`) that is missing
/// or in the recycle bin.
class KprpcMatchException implements Exception {
  const KprpcMatchException(this.message);

  final String message;

  @override
  String toString() => 'KprpcMatchException: $message';
}

/// Port of KeePassRPC's `FindEntries` selection (KeePassRPCService.JSONRPC.cs), for one open database.
///
/// Searches run in this order, and the first one with results wins: a uuid lookup, free text, then URLs. Results are
/// sorted by title. The caller checks the client features and chooses the database.
///
/// Notes on the C# behaviour that is kept:
/// * uuid and free text search the home group (`RootUUID`) and everything under it. The uuid search includes the
///   recycle bin. Free text does too (it checks only the searching flag), but URL search skips the recycle bin.
/// * Hidden entries (a Hide matcher) are never returned by a uuid or free text search, and never by a URL search.
/// * The free text search is KeePassLib's `SearchEntries` with the KeePassRPC flags: titles, user names, tags, and all
///   other strings except `Password`. Terms are split like KeePass's `SplitSearchTerms`, and `-term` excludes.
/// * The username filter (after placeholder dereferencing) applies only to accuracy matching. A regex include matches
///   whatever the username.
class KprpcMatcher {
  KprpcMatcher(this.file, {SuffixRules? suffixRules, this.onInvalidRegex, this.onEntryConfigError})
    : _rules = suffixRules ?? DefaultSuffixRules.rulesOrThrow();

  final KdbxFile file;

  /// The public suffix list. Defaults to [DefaultSuffixRules], which the app initialises at startup.
  final SuffixRules _rules;

  final KprpcInvalidRegexCallback? onInvalidRegex;
  final KprpcEntryConfigErrorCallback? onEntryConfigError;

  late final KprpcDatabaseSettings _db = KprpcDatabaseSettings.fromFile(file);
  late final PlaceholderResolver _placeholders = PlaceholderResolver(file);
  late final String? _recycleBinUuid = file.recycleBin?.uuid.uuid;

  KdbxGroup? _root;
  final Map<KdbxEntry, KprpcEntryConfig> _configs = Map.identity();
  final Map<String, RegExp?> _regexes = {};
  final Set<String> _reported = {};

  /// Returns the entries KeePassRPC's `FindEntries` returns for [urls] and the other parameters, in order.
  ///
  /// [uuid] and [freeTextSearch] are used when they are non-empty. [username] limits URL matching to entries whose
  /// (dereferenced) username equals it. Pass the URLs as the client sent them. `data:` URLs are dropped.
  List<KprpcMatch> findEntries({
    required List<String> urls,
    bool requireFullUrlMatches = false,
    String? uuid,
    String? freeTextSearch,
    String? username,
  }) {
    if (uuid != null && uuid.isNotEmpty) {
      final entry = _findByUuid(uuid);
      if (entry != null) return [KprpcMatch(entry, KprpcMatchAccuracy.best)];
    }

    final results = <KprpcMatch>[];
    if (freeTextSearch != null && freeTextSearch.isNotEmpty) {
      for (final entry in _freeTextCandidates(freeTextSearch)) {
        if (!_configOf(entry).hide) results.add(KprpcMatch(entry, KprpcMatchAccuracy.none));
      }
    }

    final sanitised = [
      for (final url in urls)
        if (!url.startsWith('data:')) url,
    ];
    if (results.isEmpty && sanitised.isNotEmpty && sanitised.first.isNotEmpty) {
      results.addAll(_urlSearch(sanitised, requireFullUrlMatches, username));
    }
    return _sortByTitle(results);
  }

  // ---- Scope -------------------------------------------------------------------------------------------------------

  /// `GetRootPwGroup`: the home group from `RootUUID`, or the database root. Throws as KeePassRPC does.
  KdbxGroup get _rootGroup => _root ??= _resolveRootGroup();

  KdbxGroup _resolveRootGroup() {
    final rootUuid = _db.rootUuid;
    if (rootUuid == null || rootUuid.trim().isEmpty || rootUuid.length != 32) return file.body.rootGroup;

    final wanted = _hexFromText(rootUuid);
    final target = _findGroup(file.body.rootGroup, wanted);
    if (target == null) {
      throw const KprpcMatchException(
        'Could not find requested group. Have you deleted your Kee home group? Set a new one and try again.',
      );
    }
    if (_recycleBinUuid != null) {
      for (KdbxGroup? group = target; group != null; group = group.parent) {
        if (group.uuid.uuid == _recycleBinUuid) {
          throw const KprpcMatchException('Kee home group is in the Recycle Bin.');
        }
      }
    }
    return target;
  }

  /// `PwGroup.FindGroup(uuid, true)`: [group] itself or a group below it. The root group can be the home group (Kee
  /// Vault 1 sets `RootUUID` to the root group's uuid when it creates a vault).
  static KdbxGroup? _findGroup(KdbxGroup group, String hex) {
    if (_hexOf(group.uuid) == hex) return group;
    for (final sub in group.groups.values) {
      final found = _findGroup(sub, hex);
      if (found != null) return found;
    }
    return null;
  }

  /// `GetEntries(true)`: the entries of a group and of all its subgroups, including the recycle bin.
  static Iterable<KdbxEntry> _entriesUnder(KdbxGroup group) sync* {
    yield* group.entries.values;
    for (final sub in group.groups.values) {
      yield* _entriesUnder(sub);
    }
  }

  /// `EntryIsInRecycleBin`: the entry is in the recycle bin group or below it.
  bool _isInRecycleBin(KdbxEntry entry) {
    final bin = _recycleBinUuid;
    if (bin == null) return false;
    for (KdbxGroup? group = entry.parent; group != null; group = group.parent) {
      if (group.uuid.uuid == bin) return true;
    }
    return false;
  }

  // ---- Configuration ----------------------------------------------------------------------------------------------

  /// `GetKPRPCConfigNormalised`. A v2 configuration is used when `KPRPC JSON` custom data exists. If that cannot be
  /// read, KeePassRPC falls back to the v1 `KPRPC JSON` string, or the default when there is none. The fallback keeps
  /// the entry (a broken Hide matcher stops hiding it). This is KeePassRPC's behaviour and it is kept. The callback
  /// reports it.
  KprpcEntryConfig _configOf(KdbxEntry entry) => _configs.putIfAbsent(entry, () => _loadConfig(entry));

  KprpcEntryConfig _loadConfig(KdbxEntry entry) =>
      KprpcEntryConfig.forEntry(entry, _db.defaultMethod, onReadError: () => _configError(entry));

  void _configError(KdbxEntry entry) {
    l.w('KeePassRPC matching: entry ${_uuidHex(entry)} has an unreadable Kee configuration; using the default');
    onEntryConfigError?.call(entry);
  }

  /// Compiles [pattern], or returns null after reporting it once. Patterns that .NET accepts and Dart does not (for
  /// example inline options such as `(?i)`) are reported the same way.
  RegExp? _regex(KdbxEntry entry, String pattern) {
    final compiled = _regexes.putIfAbsent(pattern, () {
      try {
        return RegExp(pattern);
      } on FormatException {
        return null;
      }
    });
    if (compiled == null && _reported.add('${_uuidHex(entry)}\u0000$pattern')) {
      l.w('KeePassRPC matching: invalid regular expression in entry ${_uuidHex(entry)}; the pattern is skipped');
      onInvalidRegex?.call(entry, pattern);
    }
    return compiled;
  }

  // ---- uuid -------------------------------------------------------------------------------------------------------

  /// The uuid branch of `FindEntries`. A hidden entry is not returned, and the search goes on to the next branch.
  KdbxEntry? _findByUuid(String uuid) {
    final wanted = _hexFromStrict(uuid);
    for (final entry in _entriesUnder(_rootGroup)) {
      if (_uuidHex(entry) != wanted) continue;
      return _configOf(entry).hide ? null : entry;
    }
    return null;
  }

  // ---- Free text --------------------------------------------------------------------------------------------------

  /// `SearchEntries` with KeePassRPC's flags: candidates are entries whose searching is enabled (the group chain's
  /// `EnableSearching`, default on), and each term must be found in one of the entry's fields, or be absent when it is
  /// prefixed with `-`.
  List<KdbxEntry> _freeTextCandidates(String text) {
    var candidates = [
      for (final entry in _entriesUnder(_rootGroup))
        if (_searchingEnabled(entry)) entry,
    ];
    for (final term in _splitSearchTerms(text)) {
      final negate = term.startsWith('-') && term.length >= 2;
      final needle = (negate ? term.substring(1) : term).toLowerCase();
      candidates = [
        for (final entry in candidates)
          if (_entryContains(entry, needle) != negate) entry,
      ];
    }
    return candidates;
  }

  static bool _searchingEnabled(KdbxEntry entry) {
    for (KdbxGroup? group = entry.parent; group != null; group = group.parent) {
      final enabled = group.enableSearching.get();
      if (enabled != null) return enabled;
    }
    return true;
  }

  /// Title, user name, URL, notes, other strings and tags contain [needle] (lower case). The `Password` string is not
  /// searched, and neither are the passkey strings (`KPEX_PASSKEY*`), so a search cannot test what a passkey private
  /// key contains.
  static bool _entryContains(KdbxEntry entry, String needle) {
    for (final kv in entry.stringEntries) {
      if (kv.key.key == 'Password' || isPasskeyFieldName(kv.key.key)) continue;
      final value = kv.value?.getText() ?? '';
      if (value.toLowerCase().contains(needle)) return true;
    }
    for (final tag in _tagsOf(entry)) {
      if (tag.toLowerCase().contains(needle)) return true;
    }
    return false;
  }

  /// KeePass's `StringToTags`: split on comma, semicolon or colon, trim, and drop empty tags.
  static List<String> _tagsOf(KdbxEntry entry) {
    final raw = entry.tags.get() ?? const <String>[];
    return [
      for (final tag in raw)
        for (final part in tag.split(RegExp(r'[,;:]')))
          if (part.trim().isNotEmpty) part.trim(),
    ];
  }

  /// `StrUtil.SplitSearchTerms`: spaces, tabs and line breaks separate terms, double quotes group a term.
  static List<String> _splitSearchTerms(String text) {
    final terms = <String>[];
    final term = StringBuffer();
    var quoted = false;
    for (final unit in text.codeUnits) {
      final ch = String.fromCharCode(unit);
      if ((ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n') && !quoted) {
        if (term.isNotEmpty) terms.add(term.toString());
        term.clear();
      } else if (ch == '"') {
        quoted = !quoted;
      } else {
        term.write(ch);
      }
    }
    if (term.isNotEmpty) terms.add(term.toString());
    return terms;
  }

  // ---- URL --------------------------------------------------------------------------------------------------------

  /// The URL branch of `FindEntries`, for every entry in the home group.
  List<KprpcMatch> _urlSearch(List<String> urls, bool requireFullUrlMatches, String? username) {
    final summaries = <String, UrlSummary>{};
    for (final url in urls) {
      summaries.putIfAbsent(url, () => UrlSummary.fromUrl(url, _rules));
    }
    final hasUsername = username != null && username.isNotEmpty;

    final results = <KprpcMatch>[];
    for (final entry in _entriesUnder(_rootGroup)) {
      if (_isInRecycleBin(entry)) continue;
      final config = _configOf(entry);
      if (config.hide || !config.hasUrlMatcher) continue;

      var isMatch = false;
      var bestMatchAccuracy = KprpcMatchAccuracy.none;

      // Regex includes: a match is always the best accuracy.
      for (final url in urls) {
        for (final pattern in config.regExUrls) {
          if (pattern.isEmpty) continue;
          final regex = _regex(entry, pattern);
          if (regex != null && regex.hasMatch(url)) {
            isMatch = true;
            bestMatchAccuracy = KprpcMatchAccuracy.best;
            break;
          }
        }
      }

      if (!isMatch && (!hasUsername || username == _dereferencedUserName(entry))) {
        for (final url in urls) {
          final summary = summaries[url]!;
          final accuracy = _bestAccuracyForUrl(entry, config, url, summary, _methodFor(config, summary));
          if (accuracy > bestMatchAccuracy) bestMatchAccuracy = accuracy;
        }
      }

      if (bestMatchAccuracy == KprpcMatchAccuracy.best ||
          (!requireFullUrlMatches && bestMatchAccuracy > KprpcMatchAccuracy.none)) {
        isMatch = true;
      }

      // Block lists. The plain list is checked only while the entry still matches. The regex list is checked for every
      // URL, so an invalid pattern is reported whatever the outcome.
      if (isMatch) {
        for (final url in urls) {
          if (_matchesAnyBlockedUrl(config, url)) {
            isMatch = false;
            break;
          }
        }
      }
      for (final url in urls) {
        for (final pattern in config.regExBlockedUrls) {
          if (pattern.isEmpty) continue;
          final regex = _regex(entry, pattern);
          if (regex != null && regex.hasMatch(url)) {
            isMatch = false;
            break;
          }
        }
      }

      if (isMatch) results.add(KprpcMatch(entry, bestMatchAccuracy));
    }
    return results;
  }

  /// `matchesAnyBlockedURL`. This is a substring test in the opposite direction: a blocked URL that contains the
  /// requested URL blocks it.
  static bool _matchesAnyBlockedUrl(KprpcEntryConfig config, String url) {
    for (final blocked in config.blockedUrls) {
      if (blocked.contains(url)) return true;
    }
    return false;
  }

  /// `GetMatchAccuracyMethod`: a database override for the requested URL's registrable domain, else the entry's method.
  KprpcUrlMatchMethod _methodFor(KprpcEntryConfig config, UrlSummary summary) {
    final registrable = summary.domain?.registrableDomain;
    if (registrable != null) {
      final override = _db.matchedUrlAccuracyOverrides[registrable];
      if (override != null) return override;
    }
    return config.urlMethod;
  }

  /// `BestMatchAccuracyForAnyURL`. Order matters: an exact match of any entry URL returns at once, and a query-less
  /// match returns Close before any hostname comparison.
  int _bestAccuracyForUrl(
    KdbxEntry entry,
    KprpcEntryConfig config,
    String url,
    UrlSummary summary,
    KprpcUrlMatchMethod method,
  ) {
    var best = KprpcMatchAccuracy.none;
    final entryUrls = [entry.getString(KdbxKeyCommon.URL)?.getText() ?? '', ...config.altUrls];
    for (final entryUrl in entryUrls) {
      if (entryUrl == url) return KprpcMatchAccuracy.best;

      // Exact entries skip the rest of the assessment.
      if (method == KprpcUrlMatchMethod.exact) continue;

      final entryQs = entryUrl.indexOf('?');
      final urlQs = url.indexOf('?');
      final entryExcludingQs = entryUrl.substring(0, entryQs > 0 ? entryQs : entryUrl.length);
      final urlExcludingQs = url.substring(0, urlQs > 0 ? urlQs : url.length);
      if (entryExcludingQs == urlExcludingQs) return KprpcMatchAccuracy.close;

      // Once a hostname and port match is found, only the query-less comparison above can still improve on it.
      if (best >= KprpcMatchAccuracy.hostnameAndPort) continue;

      final entrySummary = UrlSummary.fromUrl(entryUrl, _rules);
      if (entrySummary.hostnameAndPort == summary.hostnameAndPort) {
        best = KprpcMatchAccuracy.hostnameAndPort;
      }

      if (method == KprpcUrlMatchMethod.hostname) continue;

      final entryDomain = entrySummary.domain;
      final urlDomain = summary.domain;
      if (entryDomain == null || urlDomain == null) {
        if (best < KprpcMatchAccuracy.hostnameExcludingPort &&
            entrySummary.hostnameOnly.trim().isNotEmpty &&
            entrySummary.hostnameOnly == summary.hostnameOnly) {
          return KprpcMatchAccuracy.hostnameExcludingPort;
        }
        continue;
      }

      if (best < KprpcMatchAccuracy.hostnameExcludingPort && entryDomain.hostname == urlDomain.hostname) {
        best = KprpcMatchAccuracy.hostnameExcludingPort;
      }
      if (best < KprpcMatchAccuracy.domain && entryDomain.registrableDomain == urlDomain.registrableDomain) {
        best = KprpcMatchAccuracy.domain;
      }
    }
    return best;
  }

  String _dereferencedUserName(KdbxEntry entry) {
    final raw = entry.getString(KdbxKeyCommon.USER_NAME)?.getText() ?? '';
    return _placeholders.dereference(raw, entry);
  }

  // ---- Ordering and identifiers -----------------------------------------------------------------------------------

  /// Sorts by title with [compareTitles]. Entries with equal titles keep their search order (C#'s `List.Sort` is not
  /// stable, so the order of equal titles can differ from KeePassRPC).
  static List<KprpcMatch> _sortByTitle(List<KprpcMatch> matches) {
    final titled = [
      for (var i = 0; i < matches.length; i++) (match: matches[i], title: _titleOf(matches[i].entry), index: i),
    ];
    titled.sort((a, b) {
      final c = compareTitles(a.title, b.title);
      return c != 0 ? c : a.index.compareTo(b.index);
    });
    return [for (final t in titled) t.match];
  }

  static String _titleOf(KdbxEntry entry) => entry.getString(KdbxKeyCommon.TITLE)?.getText() ?? '';

  /// An approximation of `String.CompareTo` in an English culture: case-insensitive first, and then lower case before
  /// upper case at the first difference. Punctuation and digits are not ignored. Exact .NET culture tables are not
  /// available, so unusual titles can order differently.
  static int compareTitles(String a, String b) {
    final byLetter = a.toLowerCase().compareTo(b.toLowerCase());
    if (byLetter != 0) return byLetter;
    final shorter = a.length < b.length ? a.length : b.length;
    for (var i = 0; i < shorter; i++) {
      final x = a[i];
      final y = b[i];
      if (x != y) {
        return x == x.toLowerCase() ? -1 : 1;
      }
    }
    return a.length.compareTo(b.length);
  }

  static String _uuidHex(KdbxEntry entry) => _hexOf(entry.uuid);

  static String _hexOf(KdbxUuid uuid) {
    final out = StringBuffer();
    for (final b in uuid.toBytes()) {
      out.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return out.toString().toUpperCase();
  }

  /// `MemUtil.HexStringToByteArray` on a 32-character string: each pair is two hex digits, and a character that is not
  /// hex reads as zero (as in KeePassRPC's release build). Only the length is checked.
  static String _hexFromText(String text) {
    final out = StringBuffer();
    for (var i = 0; i < text.length; i += 2) {
      out.write(_nibble(text.codeUnitAt(i)).toRadixString(16));
      out.write(_nibble(text.codeUnitAt(i + 1)).toRadixString(16));
    }
    return out.toString().toUpperCase();
  }

  /// A uuid parameter. KeePassRPC throws unless it has 32 characters.
  static String _hexFromStrict(String text) {
    if (text.length != 32) {
      throw const KprpcMatchException('uuid must be 32 hexadecimal characters');
    }
    return _hexFromText(text);
  }

  static int _nibble(int c) {
    if (c >= 0x30 && c <= 0x39) return c - 0x30;
    if (c >= 0x61 && c <= 0x66) return c - 0x61 + 10;
    if (c >= 0x41 && c <= 0x46) return c - 0x41 + 10;
    return 0;
  }
}
