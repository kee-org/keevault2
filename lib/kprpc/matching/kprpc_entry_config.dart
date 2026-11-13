import 'dart:convert';

import 'package:kdbx/kdbx.dart';

import 'package:keevault/kprpc/matching/match_accuracy.dart';

/// The URL-matching part of an entry's Kee configuration, reduced to what `FindEntries` reads.
///
/// This is KeePassRPC's effective configuration (`GetKPRPCConfigNormalised`), read directly from the JSON rather than
/// through kdbx.dart's `browserSettings`. kdbx.dart compiles every regular expression while it parses, so one invalid
/// pattern makes the whole entry unreadable, and KeePassRPC skips only that pattern. Differences from kdbx.dart are in
/// the notes on [KprpcEntryConfig.fromV1Json] and [KprpcEntryConfig.fromV2Json].
class KprpcEntryConfig {
  const KprpcEntryConfig({
    required this.hide,
    required this.hasUrlMatcher,
    required this.urlMethod,
    this.altUrls = const [],
    this.blockedUrls = const [],
    this.regExUrls = const [],
    this.regExBlockedUrls = const [],
  });

  /// The configuration of an entry with none: a Url matcher whose method is the database default.
  factory KprpcEntryConfig.defaultFor(KprpcUrlMatchMethod method) =>
      KprpcEntryConfig(hide: false, hasUrlMatcher: true, urlMethod: method);

  /// True when a Hide matcher is present (`EntryVisibility.IsHiddenFromClient`).
  final bool hide;

  /// True when a Url matcher is present. Entries without one are never returned by a URL search.
  final bool hasUrlMatcher;

  /// The URL match method of the first Url matcher, with a missing method read as Domain (`UrlMatchMethod ?? Domain`).
  final KprpcUrlMatchMethod urlMethod;

  /// `AltUrls` (v2) or `AltURLs` (v1): extra URLs the entry matches exactly.
  final List<String> altUrls;

  /// `BlockedUrls` (v2) or `BlockedURLs` (v1): URLs that block a match when they contain the requested URL.
  final List<String> blockedUrls;

  /// `RegExUrls` (v2) or `RegExURLs` (v1): patterns that match a requested URL as a regular expression.
  final List<String> regExUrls;

  /// `RegExBlockedUrls` (v2) or `RegExBlockedURLs` (v1): patterns that block a match.
  final List<String> regExBlockedUrls;

  /// Parses the v1 configuration (`EntryConfigv1`, in the protected `KPRPC JSON` string), converted to v2 as
  /// `EntryConfigv1.ConvertToV2` does.
  ///
  /// The method is read from `blockHostnameOnlyMatch` (Exact) and then `blockDomainOnlyMatch` (Hostname). When neither
  /// is set, C# leaves the method null and the matcher reads that as Domain, whatever the database default is.
  /// kdbx.dart's `BrowserEntrySettingsV1` does the same. Throws [FormatException] for unreadable JSON.
  factory KprpcEntryConfig.fromV1Json(String json) {
    final map = _object(json);
    final method = map['blockHostnameOnlyMatch'] == true
        ? KprpcUrlMatchMethod.exact
        : map['blockDomainOnlyMatch'] == true
        ? KprpcUrlMatchMethod.hostname
        : KprpcUrlMatchMethod.domain;
    return KprpcEntryConfig(
      hide: map['hide'] == true,
      hasUrlMatcher: true,
      urlMethod: method,
      altUrls: _strings(map['altURLs']),
      blockedUrls: _strings(map['blockedURLs']),
      regExUrls: _strings(map['regExURLs']),
      regExBlockedUrls: _strings(map['regExBlockedURLs']),
    );
  }

  /// Parses the v2 configuration (`EntryConfigv2`, in the `KPRPC JSON` custom data). The first Url matcher gives the
  /// method (null reads as Domain), and any Hide matcher hides the entry. Throws [FormatException] for unreadable JSON.
  factory KprpcEntryConfig.fromV2Json(String json) {
    final map = _object(json);
    var hide = false;
    var hasUrlMatcher = false;
    var method = KprpcUrlMatchMethod.domain;
    final matchers = map['matcherConfigs'];
    if (matchers != null) {
      if (matchers is! List) throw const FormatException('matcherConfigs is not a list');
      for (final matcher in matchers) {
        if (matcher == null) continue;
        if (matcher is! Map<String, dynamic>) throw const FormatException('matcher is not an object');
        final type = matcher['matcherType'];
        if (type == 'Hide') hide = true;
        if (type == 'Url' && !hasUrlMatcher) {
          hasUrlMatcher = true;
          method = KprpcUrlMatchMethod.fromWireName(matcher['urlMatchMethod']) ?? KprpcUrlMatchMethod.domain;
        }
      }
    }
    return KprpcEntryConfig(
      hide: hide,
      hasUrlMatcher: hasUrlMatcher,
      urlMethod: method,
      altUrls: _strings(map['altUrls']),
      blockedUrls: _strings(map['blockedUrls']),
      regExUrls: _strings(map['regExUrls']),
      regExBlockedUrls: _strings(map['regExBlockedUrls']),
    );
  }

  /// Reads the configuration of [entry] as KeePassRPC's `GetKPRPCConfigNormalised` does.
  ///
  /// A v2 configuration is used when `KPRPC JSON` custom data exists. If that cannot be read, KeePassRPC falls back to the
  /// v1 `KPRPC JSON` string, and then to the default (the database's [defaultMethod]). That fallback keeps an entry
  /// whose Hide matcher cannot be read, and it is KeePassRPC's behaviour. [onReadError] is called when a configuration
  /// exists but cannot be read.
  factory KprpcEntryConfig.forEntry(
    KdbxEntry entry,
    KprpcUrlMatchMethod defaultMethod, {
    void Function()? onReadError,
  }) {
    final v2 = entry.getCustomData('KPRPC JSON');
    if (v2 != null) {
      try {
        if (v2.isEmpty) throw const FormatException('Empty configuration');
        return KprpcEntryConfig.fromV2Json(v2);
      } catch (_) {
        onReadError?.call();
      }
    }
    final v1 = entry.getString(KdbxKey('KPRPC JSON'))?.getText() ?? '';
    if (v1.isNotEmpty) {
      try {
        return KprpcEntryConfig.fromV1Json(v1);
      } catch (_) {
        onReadError?.call();
      }
    }
    return KprpcEntryConfig.defaultFor(defaultMethod);
  }

  static Map<String, dynamic> _object(String json) {
    final decoded = jsonDecode(json);
    if (decoded is! Map<String, dynamic>) throw const FormatException('Configuration is not an object');
    return decoded;
  }

  static List<String> _strings(Object? value) {
    if (value == null) return const [];
    if (value is! List) throw const FormatException('Expected a list of strings');
    return [
      for (final item in value)
        if (item is String) item else throw const FormatException('Expected a string'),
    ];
  }
}

/// The database-level matching settings: `KeePassRPC.Config` (`DatabaseConfig`).
class KprpcDatabaseSettings {
  const KprpcDatabaseSettings({
    this.rootUuid,
    this.defaultMethod = KprpcUrlMatchMethod.domain,
    this.matchedUrlAccuracyOverrides = const {},
  });

  /// Reads `KeePassRPC.Config` through kdbx.dart. A config that cannot be read gives the defaults, as KeePassRPC does.
  factory KprpcDatabaseSettings.fromFile(KdbxFile file) {
    final BrowserDbSettings settings;
    try {
      settings = file.body.meta.browserSettings;
    } catch (_) {
      return const KprpcDatabaseSettings();
    }
    final overrides = <String, KprpcUrlMatchMethod>{};
    settings.matchedURLAccuracyOverrides.forEach((domain, method) {
      final parsed = KprpcUrlMatchMethod.fromWireName(method);
      if (parsed != null) overrides[domain] = parsed;
    });
    return KprpcDatabaseSettings(
      rootUuid: settings.rootUUID,
      defaultMethod: KprpcUrlMatchMethod.fromWireName(settings.defaultMatchAccuracy.name) ?? KprpcUrlMatchMethod.domain,
      matchedUrlAccuracyOverrides: overrides,
    );
  }

  /// The root group (as a 32-character uuid), or null for the database root.
  final String? rootUuid;

  /// The method for entries without a configuration (`DefaultMatchAccuracy`).
  final KprpcUrlMatchMethod defaultMethod;

  /// `MatchedURLAccuracyOverrides`: registrable domain to method. Keys match exactly, as in C#.
  final Map<String, KprpcUrlMatchMethod> matchedUrlAccuracyOverrides;
}
