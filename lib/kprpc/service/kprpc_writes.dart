/// The write side of the KeePassRPC service: `AddEntry`, `UpdateEntry` and `UpdateAddonSettings` (plan §7.3, §9 K1.5).
///
/// These functions change one open [k.KdbxFile] and do nothing else: no saving, no cubits. The service runs them
/// through [KprpcVaultPort.applyChange], which saves the vault as a user edit does (plan P1-D5).
///
/// The rules are KeePassRPC's (the C# references are in each function's comment, in the KeePassRPC repository.
/// Where a rule is not in the C# source but in the goldens, the golden test shows it.
library;

import 'package:kdbx/kdbx.dart' as k;
import 'package:keevault/kprpc/dto/entry2.dart';
import 'package:keevault/kprpc/dto/enums.dart' as dto_enums;
import 'package:keevault/kprpc/dto/entry_matcher.dart' as dto;
import 'package:keevault/kprpc/dto/field.dart' as dto;
import 'package:keevault/kprpc/dto/kdbx_conversions.dart';
import 'package:keevault/kprpc/jsonrpc/dispatcher.dart';
import 'package:keevault/kprpc/matching/kprpc_entry_config.dart';
import 'package:keevault/kprpc/matching/kprpc_matcher.dart';
import 'package:keevault/kprpc/matching/match_accuracy.dart';
import 'package:keevault/kprpc/matching/url_summary.dart';
import 'package:keevault/kprpc/placeholders/placeholder_resolver.dart';
import 'package:keevault/kprpc/service/entry_expiry.dart';
import 'package:keevault/kprpc/service/kdbx_to_dto.dart';
import 'package:keevault/kprpc/service/kprpc_entry_configuration.dart';
import 'package:keevault/kprpc/service/kprpc_write_icons.dart';
import 'package:keevault/logging/logger.dart';
import 'package:public_suffix/public_suffix.dart';

/// Kee Vault 1's limit for the embedded configuration, in characters. Above it, changes are refused.
const int kprpcAddonSettingsRefuseLength = 500000;

/// Kee Vault 1 logs a warning above this length, and says that changes stop at [kprpcAddonSettingsRefuseLength].
const int kprpcAddonSettingsWarnLength = 250000;

/// Makes the mapper for one vault. The service passes its own, so icon caches are shared with the read side.
typedef KprpcMapperFactory = KprpcVaultMapper Function(k.KdbxFile file);

/// Whether a stored `UserName` or `Password` must be kept rather than replaced by the client's value
/// (`PlaceholderMergeHelper.ShouldKeepStoredValue`). Clients show the resolved text of a placeholder such as
/// `{REF:...}`, so when they send that text back the raw placeholder stays. [dereferencedStored] is the resolved text
/// of [stored]. Null values are the empty string.
bool kprpcShouldKeepStoredValue(String? stored, String? dereferencedStored, String? incoming) {
  final s = stored ?? '';
  final d = dereferencedStored ?? '';
  final i = incoming ?? '';
  if (i == s) return false;
  return i == d;
}

/// The URL merge of `KeePassRPCService.MergeEntries` (its `urlMergeMode` switch). [dest] is the entry's primary URL
/// followed by its alternative URLs, and [source] is the incoming primary URL followed by the incoming alternative URLs.
/// The result has the same shape: the primary URL first. [mode] is `urlMergeMode`; modes outside 1 to 5 change nothing,
/// as in C#.
List<String> kprpcMergeUrls(List<String> dest, List<String> source, int mode) {
  final destUrls = List<String>.of(dest);
  switch (mode) {
    case 1:
      _mergeInNewUrls(destUrls, source);
    case 2:
      destUrls.removeAt(0);
      _mergeInNewUrls(destUrls, source);
    case 3:
      for (final url in source) {
        if (!destUrls.contains(url)) destUrls.add(url);
      }
    case 5:
      return List<String>.of(source);
  }
  return destUrls;
}

/// `KeePassRPCService.MergeInNewURLs`. Walks the source from its last URL to its first. A new URL goes to
/// the front. The first source URL, when it is already present, is promoted to the front.
void _mergeInNewUrls(List<String> destUrls, List<String> sourceUrls) {
  for (var i = sourceUrls.length - 1; i >= 0; i--) {
    final url = sourceUrls[i];
    if (!destUrls.contains(url)) {
      destUrls.insert(0, url);
    } else if (i == 0) {
      destUrls.remove(url);
      destUrls.insert(0, url);
    }
  }
}

/// The protection flags of the vault's memory protection settings (the `MemoryProtection` element of its Meta XML).
/// KeePass protects passwords by default and nothing else.
class _Protection {
  const _Protection({required this.title, required this.userName, required this.password, required this.url});

  final bool title;
  final bool userName;
  final bool password;
  final bool url;

  factory _Protection.of(k.KdbxMeta meta) {
    final values = <String, bool>{};
    for (final section in meta.node.childElements.where((e) => e.name.local == 'MemoryProtection')) {
      for (final flag in section.childElements) {
        values[flag.name.local] = flag.text.trim().toLowerCase() == 'true';
      }
    }
    return _Protection(
      title: values['ProtectTitle'] ?? false,
      userName: values['ProtectUserName'] ?? false,
      password: values['ProtectPassword'] ?? true,
      url: values['ProtectURL'] ?? false,
    );
  }
}

k.StringValue _stored(String text, bool protected) {
  return protected ? k.ProtectedValue.fromString(text) : k.PlainValue(text);
}

final RegExp _uuidText = RegExp(r'^[0-9a-fA-F]{32}$');

/// The group with [hex] as its uuid, searched from [group] itself and below it (`PwGroup.FindGroup`, recursive).
k.KdbxGroup? _groupWithUuid(k.KdbxGroup group, String hex) {
  if (kprpcUuidHex(group.uuid) == hex) return group;
  for (final sub in group.groups.values) {
    final found = _groupWithUuid(sub, hex);
    if (found != null) return found;
  }
  return null;
}

/// The entry with [hex] as its uuid, searched in [group] and below it (`PwGroup.FindEntry`, recursive).
k.KdbxEntry? _entryWithUuid(k.KdbxGroup group, String hex) {
  for (final entry in group.entries.values) {
    if (kprpcUuidHex(entry.uuid) == hex) return entry;
  }
  for (final sub in group.groups.values) {
    final found = _entryWithUuid(sub, hex);
    if (found != null) return found;
  }
  return null;
}

/// Maps a `KprpcMatchException` from the home group lookup to the JSON-RPC error text, as C# throws it.
k.KdbxGroup _homeGroup(KprpcVaultMapper mapper) {
  try {
    return mapper.homeGroup;
  } on KprpcMatchException catch (e) {
    throw KprpcMethodException(e.message);
  }
}

/// The last field with [valuePath] (later fields replace earlier ones, as `setPwEntryFromEntry2` sets them), or null.
String? _lastFieldValue(List<dto.ResolvedField>? fields, String valuePath) {
  String? value;
  for (final field in fields ?? const <dto.ResolvedField>[]) {
    if (field.valuePath == valuePath) value = field.value ?? '';
  }
  return value;
}

/// `ApplyEntry2ToConfig` for the fields: the stored fields of the incoming entry (`ToStoredField`).
List<k.Field> _storedFields(List<dto.ResolvedField>? fields, KprpcUuidGenerator uuidGenerator) {
  return [
    for (final field in fields ?? const <dto.ResolvedField>[])
      kdbxFieldFromDto(
        dto.Field(
          uuid: _fieldUuid(field, uuidGenerator),
          name: field.name,
          valuePath: field.valuePath,
          value: field.valuePath == '.' ? field.value : null,
          page: field.page < 1 ? 1 : field.page,
          type: field.type,
          // Default is stored as absent, as C# stores null
          placeholderHandling: field.placeholderHandling == dto_enums.PlaceholderHandling.defaultHandling
              ? null
              : field.placeholderHandling,
          matcherConfigs: field.matcherConfigs ?? const [],
        ),
      ),
  ];
}

String _fieldUuid(dto.ResolvedField field, KprpcUuidGenerator uuidGenerator) {
  final given = field.uuid;
  return (given == null || given.isEmpty) ? uuidGenerator() : given;
}

/// Makes kdbx.dart put a backup of [entry] in its history at the next change, once (`CreateBackup`, which C# does on
/// every update).
///
/// kdbx.dart snapshots an entry at its first change, while the entry is clean. Serialising an entry marks it clean
/// (kdbx's `toXml` does that, because a save writes it). So when the entry is dirty from an earlier change in this
/// session, it is serialised here, and the update's `modify` takes the snapshot exactly as a first change does. A
/// manual copy in the history would be a second snapshot, because the serialisation has already cleaned the entry.
void _snapshotBeforeUpdate(k.KdbxEntry entry) {
  if (entry.isDirty) entry.toXml();
}

/// The write methods of the KeePassRPC service. One instance serves one service.
class KprpcEntryWriter {
  KprpcEntryWriter({
    required this.mapperFor,
    required this.standardIconsBase64,
    required this.uuidGenerator,
    this.suffixRules,
  });

  final KprpcMapperFactory mapperFor;
  final List<String> standardIconsBase64;
  final KprpcUuidGenerator uuidGenerator;

  /// The public suffix rules. Only the port of a URL is needed here, which does not use them.
  final SuffixRules? suffixRules;

  /// `KeePassRPCService.AddEntry`. A new entry in the home group, or in [parentUuid] when that
  /// group is below the home group. An unknown parent gives the home group. The entry gets no history. Returns the new
  /// entry as DTO v2.
  ///
  /// The `expiryTime` of [incoming] is read first (`EntryExpiry.ParseDtoValue`), so a malformed value is an
  /// `ArgumentException` error before anything is created. Absent (or JSON null) and `""` both leave the new entry
  /// without an expiry; a time sets it (`EntryExpiry.ApplyToEntry`, on the new entry after the other members are set).
  Entry2 addEntry(k.KdbxFile file, Entry2 incoming, {required String parentUuid, required KprpcDtoOptions options}) {
    final expiry = kprpcParseExpiryDtoValue(incoming.expiryTime);
    final home = _homeGroup(mapperFor(file));
    final parent = (_uuidText.hasMatch(parentUuid) ? _groupWithUuid(home, parentUuid.toUpperCase()) : null) ?? home;

    final entry = k.KdbxEntry.create(file, parent);
    final protection = _Protection.of(file.body.meta);
    final urls = incoming.urls ?? const <String>[];

    // setPwEntryFromEntry2: UserName and Password only when a field names them, URL only when there is one, and the
    // title always
    final userName = _lastFieldValue(incoming.fields, 'UserName');
    if (userName != null) entry.setString(k.KdbxKeyCommon.USER_NAME, _stored(userName, protection.userName));
    final password = _lastFieldValue(incoming.fields, 'Password');
    if (password != null) entry.setString(k.KdbxKeyCommon.PASSWORD, _stored(password, protection.password));
    entry.setString(k.KdbxKeyCommon.TITLE, _stored(incoming.title ?? '', protection.title));
    if (urls.isNotEmpty) entry.setString(k.KdbxKeyCommon.URL, _stored(urls.first, protection.url));

    _storeSettings(entry, _newSettings(file, incoming, urls));

    final choice = kprpcIconFromDto(
      file,
      incoming.icon,
      standardIconsBase64: standardIconsBase64,
      maxImageSize: options.iconReferences ? 64 : 16,
    );
    if (choice.matched) {
      if (choice.custom == null) {
        entry.icon.set(choice.standard);
      } else {
        entry.customIconUuid.set(choice.custom);
      }
    }

    kprpcApplyExpiryToEntry(entry, expiry);

    parent.addEntry(entry);
    return _dto(file, entry, options);
  }

  /// `KeePassRPCService.UpdateEntry`. Merges [incoming] into the entry with [oldUuid], which is
  /// searched in the home group. Returns the updated entry as DTO v2.
  ///
  /// The `expiryTime` of [incoming] is read first (`EntryExpiry.ParseDtoValue`), before the entry is looked up, so a
  /// malformed value is an `ArgumentException` error and changes nothing: no history entry and no modification time.
  /// Absent (or JSON null) leaves the stored expiry as it is, `""` clears it and a time sets it. It is applied
  /// (`EntryExpiry.ApplyToEntry`) after [_merge] has taken the history backup, so the newest history entry keeps the
  /// previous expiry.
  Entry2 updateEntry(
    k.KdbxFile file,
    Entry2 incoming, {
    required String oldUuid,
    required int urlMergeMode,
    required KprpcDtoOptions options,
  }) {
    final expiry = kprpcParseExpiryDtoValue(incoming.expiryTime);
    final home = _homeGroup(mapperFor(file));
    final entry = _uuidText.hasMatch(oldUuid) ? _entryWithUuid(home, oldUuid.toUpperCase()) : null;
    if (entry == null) {
      throw const KprpcMethodException('oldLoginUUID could not be resolved to an existing entry.');
    }
    _merge(file, entry, incoming, urlMergeMode, options);
    kprpcApplyExpiryToEntry(entry, expiry);
    return _dto(file, entry, options);
  }

  Entry2 _dto(k.KdbxFile file, k.KdbxEntry entry, KprpcDtoOptions options) {
    // A new mapper, so that the configuration is read again after the change
    return mapperFor(file)
        .fullEntry(entry, matchAccuracy: KprpcMatchAccuracy.best, options: options, abortIfHidden: false)!;
  }

  /// The configuration of a new entry: `EntryConfigv1(default).ConvertToV2`, then `ApplyEntry2ToConfig`, then the URLs
  /// and realm of `setPwEntryFromEntry2`. A top-level Hide matcher from the client is not kept (AddEntry ignores
  /// `MatcherConfigs`, golden addentry-05).
  k.BrowserEntrySettings _newSettings(k.KdbxFile file, Entry2 incoming, List<String> urls) {
    final base = kprpcDefaultEntryConfiguration(defaultMethod: KprpcDatabaseSettings.fromFile(file).defaultMethod);
    // C#: a primary URL with an explicit port gets the stricter Hostname matching
    final portRule = urls.isNotEmpty && _hasPort(urls.first);
    final matchers = [
      for (final matcher in base.matcherConfigs ?? const <dto.EntryMatcherConfig>[])
        if (portRule && matcher.matcherType == dto_enums.EntryMatcherType.url)
          dto.EntryMatcherConfig(
            matcherType: dto_enums.EntryMatcherType.url,
            urlMatchMethod: dto_enums.MatchAccuracyMethod.hostname,
          )
        else
          matcher,
    ];
    return k.BrowserEntrySettings(
      version: 2,
      includeUrls: <Pattern>[...urls.skip(1)],
      realm: incoming.realm ?? '',
      authenticationMethods: incoming.authenticationMethods ?? base.authenticationMethods ?? [],
      behaviour: kdbxBehaviourFromDto(incoming.behaviour),
      matcherConfigs: [for (final matcher in matchers) kdbxEntryMatcherConfigFromDto(matcher)],
      fields: _storedFields(incoming.fields, uuidGenerator),
    );
  }

  bool _hasPort(String url) {
    final rules = suffixRules ?? SuffixRules.fromString('');
    return UrlSummary.fromUrl(url, rules).port.isNotEmpty;
  }

  /// `KeePassRPCService.MergeEntries`. Only the parts C# copies change: the title, the icon, the username
  /// and password (placeholders kept), the realm, the fields, the URLs and the configuration's fields and realm. The
  /// behaviour, the authentication methods, the matchers and the other members of the stored configuration (blocked
  /// URLs, regular expression URLs, members this version does not know) stay as they are. The expiry is not part of
  /// the merge, as in C#: `EntryExpiry.ApplyToEntry` runs after it (see [updateEntry]), so the history backup this takes
  /// still has the previous expiry.
  void _merge(k.KdbxFile file, k.KdbxEntry entry, Entry2 incoming, int urlMergeMode, KprpcDtoOptions options) {
    final protection = _Protection.of(file.body.meta);
    final userName = _lastFieldValue(incoming.fields, 'UserName') ?? '';
    final password = _lastFieldValue(incoming.fields, 'Password') ?? '';
    // Read before any change, so that placeholders resolve against the entry as it was
    final keepUserName = _keepStored(file, entry, k.KdbxKeyCommon.USER_NAME, userName);
    final keepPassword = _keepStored(file, entry, k.KdbxKeyCommon.PASSWORD, password);

    final choice = kprpcIconFromDto(
      file,
      incoming.icon,
      standardIconsBase64: standardIconsBase64,
      maxImageSize: options.iconReferences ? 64 : 16,
    );

    final urls = incoming.urls ?? const <String>[];
    final settings = _baseSettings(file, entry);
    final destUrl = entry.getString(k.KdbxKeyCommon.URL)?.getText() ?? '';
    final destAlt = settings.includeUrls.whereType<String>().toList();
    final merged = kprpcMergeUrls(
      [destUrl, ...destAlt],
      [urls.isEmpty ? '' : urls.first, ...urls.skip(1)],
      urlMergeMode,
    );
    // Regular expression URLs are kept apart from the alternative URLs (C# RegExUrls), so they are not merged
    final regExPatterns = settings.includeUrls.where((p) => p is! String).toList();

    _snapshotBeforeUpdate(entry);
    entry.modify(() {
      entry.setString(k.KdbxKeyCommon.TITLE, _stored(incoming.title ?? '', protection.title));
      // No usable icon in the request (absent, empty or undecodable) leaves the stored icon alone: UpdateEntry gives
      // MergeEntries the stored icon to copy. A client that wants the default icon sends an explicit one, {index: "0"}.
      if (choice.matched) {
        entry.icon.set(choice.standard);
        entry.customIconUuid.set(choice.custom);
      }
      if (!keepUserName) entry.setString(k.KdbxKeyCommon.USER_NAME, _stored(userName, protection.userName));
      if (!keepPassword) entry.setString(k.KdbxKeyCommon.PASSWORD, _stored(password, protection.password));
      entry.setString(k.KdbxKeyCommon.URL, _stored(merged.first, protection.url));

      settings.realm = incoming.realm ?? '';
      settings.fields = _storedFields(incoming.fields, uuidGenerator);
      settings.includeUrls = <Pattern>[...merged.skip(1), ...regExPatterns];
      _storeSettings(entry, settings);
    });
  }

  /// The configuration an update starts from, as KeePassRPC's `GetKPRPCConfigNormalised` gives it. A stored v2
  /// configuration is kept as it is. An entry with no v2 configuration (a v1 string, or none) takes its Url method from
  /// the DTO reader, which converts it the way KeePassRPC does: no method where C# has none, and the password method.
  /// kdbx.dart's default for an entry with no configuration writes the database default explicitly, which C# does not.
  k.BrowserEntrySettings _baseSettings(k.KdbxFile file, k.KdbxEntry entry) {
    final stored = entry.browserSettings;
    if (entry.getCustomData('KPRPC JSON') != null) return stored;

    final read = readKprpcEntryConfiguration(
      entry,
      defaultMethod: KprpcDatabaseSettings.fromFile(file).defaultMethod,
      uuid: () => '',
    );
    final urlMethod = _urlMethodOf(read);
    return stored.copyWith(
      matcherConfigs: [
        for (final matcher in stored.matcherConfigs)
          if (matcher.matcherType == k.EntryMatcherType.Url)
            k.EntryMatcherConfig(
              matcherType: matcher.matcherType,
              customMatcher: matcher.customMatcher,
              urlMatchMethod: urlMethod,
              weight: matcher.weight,
              actionOnMatch: matcher.actionOnMatch,
              actionOnNoMatch: matcher.actionOnNoMatch,
              extraMembers: matcher.extraMembers,
            )
          else
            matcher,
      ],
      authenticationMethods: const ['password'],
    );
  }

  /// The Url matching method of a configuration read by the DTO reader, as the kdbx model holds it (null for none).
  static k.MatchAccuracy? _urlMethodOf(KprpcEntryConfiguration read) {
    for (final matcher in read.matcherConfigs ?? const <dto.EntryMatcherConfig>[]) {
      if (matcher.matcherType != dto_enums.EntryMatcherType.url) continue;
      final method = matcher.urlMatchMethod;
      return method == null ? null : k.MatchAccuracy.values.byName(method.wire);
    }
    return null;
  }

  /// Stores [settings] in [entry] through kdbx.dart's setter, which writes the v2 configuration and the v1 string that
  /// older clients read. kdbx.dart writes an explicit `"urlMatchMethod":"Domain"` where the model has one, as KeePassRPC
  /// keeps it.
  void _storeSettings(k.KdbxEntry entry, k.BrowserEntrySettings settings) {
    entry.browserSettings = settings;
  }

  bool _keepStored(k.KdbxFile file, k.KdbxEntry entry, k.KdbxKey key, String incoming) {
    final stored = entry.getString(key)?.getText() ?? '';
    final dereferenced = stored == incoming ? stored : PlaceholderResolver(file).dereference(stored, entry);
    return kprpcShouldKeepStoredValue(stored, dereferenced, incoming);
  }
}

/// `UpdateAddonSettings` (Kee Vault 1: `updateAddonSettings` in `kee-vault-embedded-config-model.js`). The [settings]
/// are merged shallowly into the addon preferences, the addon version is set, and the result is saved in the vault's
/// `KeeVault.Config`. Nothing is changed when the result is the same as what is stored, or when it is longer than
/// [kprpcAddonSettingsRefuseLength] characters. Values are never logged, only the length. Returns whether anything was
/// changed.
bool kprpcUpdateAddonSettings(k.KdbxFile file, Map<String, dynamic>? settings, int version) {
  final meta = file.body.meta;
  final current = meta.keeVaultSettings;
  final addon = Map<String, dynamic>.of(current.addon ?? const <String, dynamic>{});
  final prefs = <String, dynamic>{};
  final oldPrefs = addon['prefs'];
  if (oldPrefs is Map) prefs.addAll(Map<String, dynamic>.from(oldPrefs));
  if (settings != null) prefs.addAll(settings);
  addon['prefs'] = prefs;
  addon['version'] = version;

  final updated = current.copyWith(addon: addon);
  // Nothing is written when nothing changed: a write stamps the whole of KeeVault.Config as newer and bumps
  // SettingsChanged, which another device's change to it would then lose to when the files are merged.
  if (updated == current) return false;
  final length = updated.toJson().length;
  if (length > kprpcAddonSettingsRefuseLength) {
    l.w('Kee settings would be $length characters, over the $kprpcAddonSettingsRefuseLength limit: not saved');
    throw const KprpcMethodException('The Kee settings are too large to save, so they were not saved.');
  }
  if (length > kprpcAddonSettingsWarnLength) {
    l.w(
      'Kee settings are $length characters, over $kprpcAddonSettingsWarnLength: changes stop at '
      '$kprpcAddonSettingsRefuseLength',
    );
  }
  meta.keeVaultSettings = updated;
  return true;
}
