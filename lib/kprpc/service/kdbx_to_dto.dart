/// The KDBX to DTO v2 mapping, a port of KeePassRPC's `KeePassRPCService.DTOV2.cs` and `IconConverter.cs` (plan §8.1).
///
/// One [KprpcVaultMapper] serves one request against one open vault. It holds the per-request uuid generator and
/// configuration cache, so an entry gets the same random field uuids throughout the reply. Icon conversions are kept
/// per [k.KdbxFile] in a [KprpcIconCache], as the plan asks.
library;

import 'dart:convert';

import 'package:kdbx/kdbx.dart' as k;
import 'package:keevault/kprpc/dto/database2.dart';
import 'package:keevault/kprpc/dto/entry2.dart';
import 'package:keevault/kprpc/dto/enums.dart';
import 'package:keevault/kprpc/dto/field.dart';
import 'package:keevault/kprpc/dto/field_matcher.dart';
import 'package:keevault/kprpc/dto/group2.dart';
import 'package:keevault/kprpc/dto/icon.dart';
import 'package:keevault/kprpc/dto/light_entry2.dart';
import 'package:keevault/kprpc/matching/kprpc_entry_config.dart';
import 'package:keevault/kprpc/matching/kprpc_matcher.dart';
import 'package:keevault/kprpc/matching/match_accuracy.dart';
import 'package:keevault/kprpc/passkeys/passkey_removal.dart';
import 'package:keevault/kprpc/placeholders/placeholder_resolver.dart';
import 'package:keevault/kprpc/service/hibp_status.dart';
import 'package:keevault/kprpc/service/kprpc_entry_configuration.dart';
import 'package:keevault/kprpc/service/secret_field_guard.dart';
import 'package:keevault/kprpc/service/vault_port.dart';

/// What the client asked for, from its features (the same checks as KeePassRPC's `ClientMetadata.Features`).
class KprpcDtoOptions {
  const KprpcDtoOptions({
    required this.iconReferences,
    required this.entryClientMatchers,
    required this.iconSet1,
    this.passkeys = false,
  });

  /// `KPRPC_FEATURE_ICON_REFERENCES`: icons are sent as an index or a custom icon id, not as base64.
  final bool iconReferences;

  /// `KPRPC_FEATURE_ENTRY_CLIENT_MATCHERS`: full entries carry `matcherConfigs`.
  final bool entryClientMatchers;

  /// `KPRPC_FEATURE_ICON_SET_1`: the client knows standard icons 0 to 67 already.
  final bool iconSet1;

  /// The client has `KPRPC_FEATURE_PASSKEYS` and the server offers passkeys, so full entries carry the `passkey`
  /// summary.
  final bool passkeys;
}

/// The uuid of a KDBX object as KeePassRPC writes it: 32 upper-case hex characters.
String kprpcUuidHex(k.KdbxUuid uuid) {
  final out = StringBuffer();
  for (final b in uuid.toBytes()) {
    out.write(b.toRadixString(16).padLeft(2, '0'));
  }
  return out.toString().toUpperCase();
}

/// Base64 PNG data of the custom icons of one open vault, converted once (`IconCache<PwUuid>` in C#).
class KprpcIconCache {
  final Map<String, String> _base64ByIcon = {};

  /// The base64 of [data] for the icon with [uuid]. [data] is the stored PNG, which is not re-encoded.
  String customIconBase64(k.KdbxUuid uuid, List<int> data) {
    return _base64ByIcon.putIfAbsent(kprpcUuidHex(uuid), () => base64.encode(data));
  }
}

/// Maps one open vault to DTOs. See the library comment.
class KprpcVaultMapper {
  KprpcVaultMapper({
    required this.file,
    required this.identity,
    required this.standardIconsBase64,
    required this.iconCache,
    required this.uuidGenerator,
    required this.onEntryProblem,
  }) : _settings = _browserSettingsOf(file),
       _defaultMethod = KprpcDatabaseSettings.fromFile(file).defaultMethod;

  final k.KdbxFile file;
  final KprpcDatabaseIdentity identity;

  /// The standard icons, index 0 to 68. Tests pass placeholders; the app passes the bundled set.
  final List<String> standardIconsBase64;
  final KprpcIconCache iconCache;
  final KprpcUuidGenerator uuidGenerator;

  /// Called once per entry whose configuration cannot be read. The caller decides what to show.
  final void Function(k.KdbxEntry entry, KprpcEntryProblem problem) onEntryProblem;

  final k.BrowserDbSettings? _settings;
  final KprpcUrlMatchMethod _defaultMethod;
  final Map<k.KdbxEntry, KprpcEntryConfiguration> _configs = Map.identity();
  late final PlaceholderResolver _placeholders = PlaceholderResolver(file);
  k.KdbxGroup? _home;

  /// `ConfigIsCorrectVersion`: AllDatabases and FindEntries without a file name only look at version 3 databases.
  bool get isCorrectVersion => (_settings?.version ?? 3) == 3;

  /// The home group (`GetRootPwGroup`): `RootUUID` from `KeePassRPC.Config`, or the database root. Throws
  /// [KprpcMatchException] when it is missing or in the recycle bin, as KeePassRPC does.
  k.KdbxGroup get homeGroup => _home ??= _resolveHomeGroup();

  /// The Kee configuration of [entry] (`GetKPRPCConfigNormalised`), read once per request.
  KprpcEntryConfiguration configOf(k.KdbxEntry entry) {
    return _configs.putIfAbsent(
      entry,
      () => readKprpcEntryConfiguration(
        entry,
        defaultMethod: _defaultMethod,
        uuid: uuidGenerator,
        onReadError: () => onEntryProblem(entry, KprpcEntryProblem.invalidConfiguration),
      ),
    );
  }

  // ---- Databases and groups -----------------------------------------------------------------------------------------

  /// `GetDatabase2FromPwDatabase`. With [fullDetails] the tree has full entries, else light entries. Returns null
  /// when the home group cannot be found, as KeePassRPC returns null.
  Database2? database({required bool fullDetails, required KprpcDtoOptions options}) {
    final k.KdbxGroup home;
    try {
      home = homeGroup;
    } on KprpcMatchException {
      return null;
    }
    return _databaseDto(_treeGroup(home, options, fullDetails: fullDetails), options);
  }

  /// `GetDatabase2FromPwDatabase(db, false, true, ...)`: the database with its root group only, for `Entry2.db`.
  Database2? databaseReference({required KprpcDtoOptions options}) {
    final k.KdbxGroup home;
    try {
      home = homeGroup;
    } on KprpcMatchException {
      return null;
    }
    return _databaseDto(_group(home, options), options);
  }

  Database2 _databaseDto(Group2 root, KprpcDtoOptions options) {
    return Database2(
      name: identity.name,
      fileName: identity.fileName,
      root: root,
      active: true,
      icon: options.iconReferences ? null : Icon(base64: ''),
    );
  }

  /// `AllIcons` for this database: the custom icons, and the standard icons the client does not know.
  IconCollection iconCollection({required KprpcDtoOptions options}) {
    final customIcons = [
      for (final icon in file.body.meta.customIcons.values)
        IconData(id: kprpcUuidHex(icon.uuid), icon: iconCache.customIconBase64(icon.uuid, icon.data)),
    ];
    return IconCollection(
      databaseFilename: identity.fileName,
      databaseIcon: '',
      customIcons: customIcons,
      standardIcons: _unknownStandardIcons(options),
    );
  }

  /// `Base64StandardIconsUnknownToClient`: the ids are the absolute index, so the first is 68 with ICON_SET_1.
  List<IconData> _unknownStandardIcons(KprpcDtoOptions options) {
    final highest = options.iconSet1 ? 68 : 0;
    return [
      for (var i = highest; i < standardIconsBase64.length; i++) IconData(id: '$i', icon: standardIconsBase64[i]),
    ];
  }

  /// `GetEntry2FromPwEntry`, full form. Returns null when [abortIfHidden] is set and the entry has a Hide matcher.
  Entry2? fullEntry(
    k.KdbxEntry entry, {
    required int matchAccuracy,
    required KprpcDtoOptions options,
    required bool abortIfHidden,
  }) {
    final conf = configOf(entry);
    if (abortIfHidden && conf.isHidden) return null;

    final urls = <String>[];
    final url = _stringOf(entry, 'URL');
    if (url.isNotEmpty) urls.add(url);
    urls.addAll(conf.altUrls ?? const <String>[]);

    final fields = <ResolvedField>[];
    final dbDefaultEnabled = _dbPlaceholdersEnabled;
    for (final field in conf.fields ?? const <Field>[]) {
      final ffValue = _valueOfField(entry, field);
      if (ffValue.isNotEmpty) {
        fields.add(
          ResolvedField(
            uuid: field.uuid,
            name: field.name,
            valuePath: field.valuePath,
            value: _rawValueOut(entry, field.value),
            page: field.page,
            type: field.type,
            placeholderHandling: field.placeholderHandling,
            matcherConfigs: field.matcherConfigs ?? <FieldMatcherConfig>[],
            resolvedValue: _resolvedValueOf(entry, field, ffValue, dbDefaultEnabled),
          ),
        );
      }
    }

    final hibp = _hibpStatusOf(entry);
    return Entry2(
      urls: urls,
      realm: conf.httpRealm ?? '',
      title: _stringOf(entry, 'Title'),
      fields: fields,
      behaviour: conf.behaviour,
      uniqueID: kprpcUuidHex(entry.uuid),
      icon: _iconOf(entry.customIconUuid.get(), entry.icon.get(), options),
      parent: _parentGroup(entry, options),
      db: databaseReference(options: options),
      matchAccuracy: matchAccuracy,
      matcherConfigs: options.entryClientMatchers ? conf.matcherConfigs : null,
      authenticationMethods: conf.authenticationMethods,
      expiryTime: _expiryOf(entry),
      passwordLeaked: hibp.leaked,
      passwordLeakCount: hibp.count,
      passkey: options.passkeys ? passkeySummaryOf(entry) : null,
    );
  }

  /// `GetEntry2FromPwEntry`, light form: the URLs, the title, the username of the entry's UserName field, and the
  /// passkey summary when [KprpcDtoOptions.passkeys] is set (the same gate as the full form).
  LightEntry2 lightEntry(k.KdbxEntry entry, {required KprpcDtoOptions options}) {
    final conf = configOf(entry);
    final urls = <String>[];
    final url = _stringOf(entry, 'URL');
    if (url.isNotEmpty) urls.add(url);
    urls.addAll(conf.altUrls ?? const <String>[]);

    var usernameName = '';
    var usernameValue = '';
    final dbDefaultEnabled = _dbPlaceholdersEnabled;
    for (final field in conf.fields ?? const <Field>[]) {
      if (field.valuePath != 'UserName') continue;
      final ffValue = _valueOfField(entry, field);
      final name = field.name;
      usernameName = (name != null && name.trim().isNotEmpty) ? name : 'username';
      usernameValue = _resolvedValueOf(entry, field, ffValue, dbDefaultEnabled);
    }

    final hibp = _hibpStatusOf(entry);
    return LightEntry2(
      urls: urls,
      title: _stringOf(entry, 'Title'),
      uniqueID: kprpcUuidHex(entry.uuid),
      usernameValue: usernameValue,
      usernameName: usernameName,
      icon: _iconOf(entry.customIconUuid.get(), entry.icon.get(), options),
      authenticationMethods: conf.authenticationMethods,
      expiryTime: _expiryOf(entry),
      passwordLeaked: hibp.leaked,
      passwordLeakCount: hibp.count,
      passkey: options.passkeys ? passkeySummaryOf(entry) : null,
    );
  }

  /// `GetChildEntries2` with full details: the direct entries of [group] that have a URL, are not in the recycle bin
  /// and are not hidden, sorted by title.
  List<Entry2> _fullChildEntries(k.KdbxGroup group, KprpcDtoOptions options) {
    final out = <Entry2>[];
    for (final entry in _childEntryCandidates(group)) {
      final dto = fullEntry(entry, matchAccuracy: 0, options: options, abortIfHidden: true);
      if (dto != null) out.add(dto);
    }
    out.sort((a, b) => KprpcMatcher.compareTitles(a.title ?? '', b.title ?? ''));
    return out;
  }

  /// `GetChildEntries2` with light details. Same selection as [_fullChildEntries].
  List<LightEntry2> _lightChildEntries(k.KdbxGroup group, KprpcDtoOptions options) {
    final out = <LightEntry2>[];
    for (final entry in _childEntryCandidates(group)) {
      if (configOf(entry).isHidden) continue;
      out.add(lightEntry(entry, options: options));
    }
    out.sort((a, b) => KprpcMatcher.compareTitles(a.title ?? '', b.title ?? ''));
    return out;
  }

  /// The entries [GetChildEntries2] looks at: direct children, outside the recycle bin, with a URL (`urlRequired`).
  Iterable<k.KdbxEntry> _childEntryCandidates(k.KdbxGroup group) sync* {
    for (final entry in group.entries.values) {
      if (_isInRecycleBin(entry)) continue;
      if (_stringOf(entry, 'URL').isEmpty) continue;
      yield entry;
    }
  }

  /// A group of the tree with its child groups and its entries (`GetChildGroups2` with complete = true, and the root
  /// part of `GetDatabase2FromPwDatabase`). Full details give `childEntries`, else `childLightEntries`.
  Group2 _treeGroup(k.KdbxGroup group, KprpcDtoOptions options, {required bool fullDetails}) {
    return Group2(
      title: group.name.get() ?? '',
      uniqueID: kprpcUuidHex(group.uuid),
      icon: _iconOf(group.customIconUuid.get(), group.icon.get(), options),
      path: _groupPath(group),
      childGroups: _childGroups(group, options, fullDetails: fullDetails),
      childEntries: fullDetails ? _fullChildEntries(group, options) : null,
      childLightEntries: fullDetails ? null : _lightChildEntries(group, options),
    );
  }

  /// `GetChildGroups2` with complete = true. The recycle bin group is skipped. Sorted by title.
  List<Group2> _childGroups(k.KdbxGroup group, KprpcDtoOptions options, {required bool fullDetails}) {
    final bin = file.recycleBin;
    final out = <Group2>[
      for (final sub in group.groups.values)
        if (bin == null || sub.uuid != bin.uuid) _treeGroup(sub, options, fullDetails: fullDetails),
    ];
    out.sort((a, b) => KprpcMatcher.compareTitles(a.title ?? '', b.title ?? ''));
    return out;
  }

  /// `GetGroup2FromPwGroup`: a group without children.
  Group2 _group(k.KdbxGroup group, KprpcDtoOptions options) {
    return Group2(
      title: group.name.get() ?? '',
      uniqueID: kprpcUuidHex(group.uuid),
      icon: _iconOf(group.customIconUuid.get(), group.icon.get(), options),
      path: _groupPath(group),
    );
  }

  /// `parent`: the entry's group, without children.
  Group2 _parentGroup(k.KdbxEntry entry, KprpcDtoOptions options) => _group(entry.parent, options);

  /// `GetFullPath("/", false)`: the group names from the top-level group's child down to [group]. The database root
  /// itself is named only when it is the group asked for.
  String _groupPath(k.KdbxGroup group) {
    final names = <String>[group.name.get() ?? ''];
    var parent = group.parent;
    while (parent != null && parent.parent != null) {
      names.insert(0, parent.name.get() ?? '');
      parent = parent.parent;
    }
    return names.join('/');
  }

  // ---- Icons ----------------------------------------------------------------------------------------------------------

  /// `IconConverter.iconToDto`: a reference with ICON_REFERENCES, else the base64 of the icon. A custom icon that is
  /// not in the database (including an empty or nil `CustomIconUUID`) falls back to the standard icon, as the client
  /// could not resolve a reference to it.
  Icon _iconOf(k.KdbxUuid? customIcon, k.KdbxIcon? icon, KprpcDtoOptions options) {
    final standard = icon ?? k.KdbxIcon.Key;
    if (options.iconReferences) {
      if (customIcon != null && file.body.meta.customIcons.containsKey(customIcon)) {
        return Icon(refId: kprpcUuidHex(customIcon));
      }
      return Icon(index: '${standard.index}');
    }
    return Icon(base64: _iconBase64(customIcon, standard));
  }

  /// `IconConverter.iconToBase64`. A custom icon that is not in the database falls back to the standard icon.
  String _iconBase64(k.KdbxUuid? customIcon, k.KdbxIcon icon) {
    if (customIcon != null) {
      final stored = file.body.meta.customIcons[customIcon];
      if (stored != null) return iconCache.customIconBase64(stored.uuid, stored.data);
    }
    final index = icon.index;
    return index < standardIconsBase64.length ? standardIconsBase64[index] : '';
  }

  // ---- Fields and placeholders -------------------------------------------------------------------------------------

  bool get _dbPlaceholdersEnabled => _settings?.defaultPlaceholderHandling == 'Enabled';

  /// `enablePlaceholders` in C#: an explicit Enabled or Disabled wins, Default follows the database.
  bool _placeholdersEnabled(Field field, bool dbDefaultEnabled) {
    final handling = field.placeholderHandling ?? PlaceholderHandling.defaultHandling;
    return handling == PlaceholderHandling.enabled ||
        (handling == PlaceholderHandling.defaultHandling && dbDefaultEnabled);
  }

  /// `ffValue`: the literal value for `.`, else the raw string named by the value path. Not dereferenced. A passkey
  /// private key is never read, so a field whose path names one is empty and is left out.
  String _valueOfField(k.KdbxEntry entry, Field field) {
    final path = field.valuePath;
    if (path == null) return '';
    if (isPrivateKeyFieldName(path)) return '';
    if (path == '.') return field.value ?? '';
    return _stringOf(entry, path);
  }

  /// The `resolvedValue` of a field: [ffValue] dereferenced when the field's placeholders are enabled, then checked for
  /// passkey private keys. A template that names a private key is not resolved at all, and gives ''.
  String _resolvedValueOf(k.KdbxEntry entry, Field field, String ffValue, bool dbDefaultEnabled) {
    if (templateMentionsPrivateKey(ffValue)) return '';
    final value = _placeholdersEnabled(field, dbDefaultEnabled) ? _placeholders.dereference(ffValue, entry) : ffValue;
    return filterOutput(entry, value);
  }

  /// The `value` of a field as sent (the template of a `.` field, for instance). Same rules as [_resolvedValueOf],
  /// without the placeholders.
  String? _rawValueOut(k.KdbxEntry entry, String? value) {
    if (value == null) return null;
    if (templateMentionsPrivateKey(value)) return '';
    return filterOutput(entry, value);
  }

  // ---- Expiry, recycle bin, uuids -------------------------------------------------------------------------------------

  /// `EntryExpiry.ToDtoValue`: `yyyy-MM-ddTHH:mm:ssZ` in UTC, or null when the entry does not expire.
  String? _expiryOf(k.KdbxEntry entry) {
    final expires = entry.times.expires.get() ?? false;
    if (!expires) return null;
    final at = entry.times.expiryTime.get() ?? DateTime.utc(1);
    final u = at.toUtc();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${u.year.toString().padLeft(4, '0')}-${two(u.month)}-${two(u.day)}T'
        '${two(u.hour)}:${two(u.minute)}:${two(u.second)}Z';
  }

  /// `HibpStatus.ReadEntry` with the plugin's default field name and texts (Kee Vault has no HIBP plugin configuration
  /// to read them from). Read-only: the entry is not modified. The status text is never logged.
  HibpStatus _hibpStatusOf(k.KdbxEntry entry) => HibpStatus.readEntry((name) => _stringOf(entry, name));

  /// `EntryIsInRecycleBin`: the entry is in the recycle bin group or below it.
  bool _isInRecycleBin(k.KdbxEntry entry) {
    final bin = file.recycleBin;
    if (bin == null) return false;
    for (k.KdbxGroup? group = entry.parent; group != null; group = group.parent) {
      if (group.uuid == bin.uuid) return true;
    }
    return false;
  }

  String _stringOf(k.KdbxEntry entry, String key) => entry.getString(k.KdbxKey(key))?.getText() ?? '';

  k.KdbxGroup _resolveHomeGroup() => keeHomeGroupOf(file);

  /// `GetRootPwGroup` for [file]: the group named by `RootUUID` in its `KeePassRPC.Config`, or the root group when there
  /// is none. Throws [KprpcMatchException] when the named group is missing or in the recycle bin. Shared with the
  /// passkey store, which uses the same default group as AddEntry.
  static k.KdbxGroup keeHomeGroupOf(k.KdbxFile file) {
    final rootUuid = _browserSettingsOf(file)?.rootUUID;
    final root = file.body.rootGroup;
    if (rootUuid == null || rootUuid.trim().isEmpty || rootUuid.length != 32) return root;

    final wanted = _hexFromText(rootUuid);
    final target = _findGroup(root, wanted);
    if (target == null) {
      throw const KprpcMatchException(
        'Could not find requested group. Have you deleted your Kee home group? Set a new one and try again.',
      );
    }
    final bin = file.recycleBin;
    if (bin != null) {
      for (k.KdbxGroup? group = target; group != null; group = group.parent) {
        if (group.uuid == bin.uuid) throw const KprpcMatchException('Kee home group is in the Recycle Bin.');
      }
    }
    return target;
  }

  static k.BrowserDbSettings? _browserSettingsOf(k.KdbxFile file) {
    try {
      return file.body.meta.browserSettings;
    } catch (_) {
      return null;
    }
  }

  /// `PwGroup.FindGroup(uuid, true)`: [group] itself or a group below it. The root group can be the home group (Kee
  /// Vault 1 sets `RootUUID` to the root group's uuid when it creates a vault).
  static k.KdbxGroup? _findGroup(k.KdbxGroup group, String hex) {
    if (kprpcUuidHex(group.uuid) == hex) return group;
    for (final sub in group.groups.values) {
      final found = _findGroup(sub, hex);
      if (found != null) return found;
    }
    return null;
  }

  /// The hex form of a 32-character uuid text, as `MemUtil.HexStringToByteArray` reads it (a non-hex character is 0).
  static String _hexFromText(String text) {
    final out = StringBuffer();
    for (var i = 0; i + 1 < text.length; i += 2) {
      final hi = _nibble(text.codeUnitAt(i));
      final lo = _nibble(text.codeUnitAt(i + 1));
      out.write((hi << 4 | lo).toRadixString(16).padLeft(2, '0'));
    }
    return out.toString().toUpperCase();
  }

  static int _nibble(int c) {
    if (c >= 0x30 && c <= 0x39) return c - 0x30;
    if (c >= 0x41 && c <= 0x46) return c - 0x41 + 10;
    if (c >= 0x61 && c <= 0x66) return c - 0x61 + 10;
    return 0;
  }
}
