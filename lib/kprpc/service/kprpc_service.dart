/// The KeePassRPC service for Kee Vault 2: the JSON-RPC methods the Kee extension calls, served from the open vault
/// (plan §7.3). The port of `KeePassRPCService.JSONRPC.cs` for the read methods, and of its write methods (AddEntry,
/// UpdateEntry) and of Kee Vault 1's UpdateAddonSettings. The writes are in `kprpc_writes.dart` and go through
/// `KprpcVaultPort.applyChange`.
///
/// Rules that the methods follow:
///
/// * Every DTO v2 method needs `KPRPC_FEATURE_DTO_V2`. Icon methods also need `KPRPC_FEATURE_ICON_REFERENCES`. The
///   error texts are KeePassRPC's (`Client feature missing: ...`).
/// * The DTO v1 methods are refused with the DTO v2 error (plan P1-D1).
/// * A locked vault gives `[]` (lists), `null` (`AllIcons`, `FindEntries`), and asks the app for an unlock
///   (`FindEntries`, the editors and `ChangeDatabase`), as KeePassRPC's `EnsureDBisOpen` does.
/// * A method never returns `false`: the extension drops `result: false` (browser-addon kprpcClient.ts:708).
/// * The event session (web) wraps `AllDatabases` and `AllDatabasesAndIcons` as `{dbs, config}`, where `config` is
///   `{settings, version}` from the addon settings (plan §7.3). WebSocket sessions get the bare arrays. The WebSocket
///   session reads the same `{settings, version}` through `GetAddonSettings`, which needs `BROWSER_SETTINGS_SYNC` (a
///   feature KeePassRPC never advertises, so KeePassRPC is never asked for it). While the addon settings are unknown
///   (the vault has not been opened since the app started, or since it was signed out), the event reply is `{dbs}`
///   with no `config` and `GetAddonSettings` answers `null`, as Kee Vault 1 sent before its first unlock: the extension then neither applies nor sends
///   settings. A vault that was opened and locked again gives the settings it had when open, and an open vault with no
///   addon settings gives Kee Vault 1's defaults (`{}` and -1), which start the sync.
/// * `GeneratePasswordFromProfile` needs no client feature, as in C#. Its errors are `ArgumentException` (invalid
///   profile) and `InvalidOperationException` (no password could be generated).
/// * The generator methods come in pairs. `GeneratePassword` and `GeneratePasswordFromProfile` store a backup entry of
///   the password as they answer, as C# does. `GeneratePasswordWithoutBackup` and
///   `GeneratePasswordFromProfileWithoutBackup` give the same password and the same errors but store nothing: the
///   extension asks for the backup with `BackupGeneratedPassword` once the user has used the password. A backup is
///   stored only while the vault is open and its "Backup generated passwords" setting is on
///   ([GeneratedPasswordBackups]). It goes through [KprpcVaultPort.applyChange] without being waited for, so the reply
///   never waits for a save (C# does not save either), and a failure is logged (its type only) and not reported.
/// * Parameters and results are never logged.
library;

import 'dart:async';

import 'package:kdbx/kdbx.dart' as k;
import 'package:keevault/generated_password_backups.dart';
import 'package:keevault/kprpc/dto/configuration.dart';
import 'package:keevault/kprpc/dto/database2.dart';
import 'package:keevault/kprpc/dto/entry2.dart';
import 'package:keevault/kprpc/dto/icon.dart';
import 'package:keevault/kprpc/jsonrpc/dispatcher.dart';
import 'package:keevault/kprpc/kprpc_features.dart';
import 'package:keevault/kprpc/matching/kprpc_matcher.dart';
import 'package:keevault/kprpc/passkeys/passkey_feature.dart';
import 'package:keevault/kprpc/service/custom_password_generator.dart';
import 'package:keevault/kprpc/service/custom_password_profile.dart';
import 'package:keevault/kprpc/service/kdbx_to_dto.dart';
import 'package:keevault/kprpc/service/kprpc_entry_configuration.dart';
import 'package:keevault/kprpc/service/kprpc_passkeys.dart';
import 'package:keevault/kprpc/service/kprpc_writes.dart';
import 'package:keevault/kprpc/service/vault_port.dart';
import 'package:keevault/logging/logger.dart';
import 'package:public_suffix/public_suffix.dart';

/// The DTO v1 methods of KeePassRPC (`KeePassRPCService.DTOV1.cs` and the `[JsonRpcMethod]`s that return v1 types).
/// They are registered only to refuse them.
const List<String> _dtoV1Methods = [
  'AddGroup',
  'AddLogin',
  'FindGroups',
  'FindLogins',
  'GetAllChildEntries',
  'GetAllDatabases',
  'GetAllEntries',
  'GetAllLogins',
  'GetChildEntries',
  'GetChildGroups',
  'GetEntries',
  'GetParent',
  'GetRoot',
  'RemoveEntry',
  'RemoveGroup',
  'UpdateLogin',
];

/// Serves the KeePassRPC read methods from one [KprpcVaultPort]. Register it on a [KprpcDispatcher] with [registerOn].
///
/// One instance serves one vault. It reports each entry problem once per instance.
class KprpcService {
  KprpcService(
    this.port, {
    required List<String> standardIconsBase64,
    this.suffixRules,
    KprpcUuidGenerator? uuidGenerator,
    KprpcPasskeyGate? passkeys,
  }) : _standardIcons = List<String>.unmodifiable(standardIconsBase64),
       _uuidGenerator = uuidGenerator ?? kprpcRandomUuid {
    _writer = KprpcEntryWriter(
      mapperFor: _mapperFor,
      standardIconsBase64: _standardIcons,
      uuidGenerator: _uuidGenerator,
      suffixRules: suffixRules,
    );
    // Passkeys are on unless the caller gates them (the controller does, from the setting and the self-test).
    _passkeys = KprpcPasskeyMethods(
      port,
      suffixRules: suffixRules,
      gate: passkeys ?? KprpcPasskeyGate.defaults(enabled: _passkeysEnabledByDefault),
    );
  }

  static bool _passkeysEnabledByDefault() => true;

  /// The app side of the service.
  final KprpcVaultPort port;

  /// The public suffix rules for URL matching. The app initialises them at startup (plan §8.2).
  final SuffixRules? suffixRules;

  final List<String> _standardIcons;
  final KprpcUuidGenerator _uuidGenerator;
  late final KprpcEntryWriter _writer;
  late final KprpcPasskeyMethods _passkeys;

  k.KdbxFile? _iconCacheFile;
  KprpcIconCache _iconCache = KprpcIconCache();
  final Set<String> _reportedProblems = {};

  /// Registers the read methods with KeePassRPC's names and positional parameters (the `parameterCount` is the number
  /// of C# parameters; extra parameters are dropped, as Jayrock drops them).
  void registerOn(KprpcDispatcher dispatcher) {
    dispatcher
      ..register('AllDatabases', _allDatabases, parameterCount: 1)
      ..register('AllDatabasesAndIcons', _allDatabasesAndIcons, parameterCount: 1)
      ..register('AllIcons', _allIcons, parameterCount: 1)
      ..register('FindEntries', _findEntries, parameterCount: 6)
      ..register('GetCurrentKFConfig', _getCurrentKFConfig, parameterCount: 0)
      ..register('GetApplicationMetadata', _getApplicationMetadata, parameterCount: 0)
      ..register('GetPasswordProfiles', _getPasswordProfiles, parameterCount: 0)
      ..register('GeneratePassword', _generatePassword, parameterCount: 2)
      ..register('GeneratePasswordWithoutBackup', _generatePasswordWithoutBackup, parameterCount: 1)
      ..register('GeneratePasswordFromProfile', _generatePasswordFromProfile, parameterCount: 2)
      ..register(
        'GeneratePasswordFromProfileWithoutBackup',
        _generatePasswordFromProfileWithoutBackup,
        parameterCount: 1,
      )
      ..register('BackupGeneratedPassword', _backupGeneratedPassword, parameterCount: 2)
      ..register('LaunchLoginEditor', _launchLoginEditor, parameterCount: 2)
      ..register('LaunchGroupEditor', _launchGroupEditor, parameterCount: 2)
      ..register('OpenAndFocusDatabase', _openAndFocusDatabase, parameterCount: 1)
      ..register('ChangeDatabase', _changeDatabase, parameterCount: 2)
      ..register('AddEntry', _addEntry, parameterCount: 3)
      ..register('UpdateEntry', _updateEntry, parameterCount: 4)
      ..register('GetAddonSettings', _getAddonSettings, parameterCount: 0)
      ..register('UpdateAddonSettings', _updateAddonSettings, parameterCount: 2);
    _passkeys.registerOn(dispatcher);
    for (final name in _dtoV1Methods) {
      dispatcher.register(name, _refuseDtoV1);
    }
  }

  // ---- Databases and icons --------------------------------------------------------------------------------------------

  Future<Object?> _allDatabases(List<Object?> params, KprpcCallContext context) async {
    _requireFeature(context, kprpcFeatureDtoV2);
    final dbs = _databases(fullDetails: _bool(params[0]), context: context);
    return _sessionReply(context, dbs);
  }

  Future<Object?> _allDatabasesAndIcons(List<Object?> params, KprpcCallContext context) async {
    _requireFeature(context, kprpcFeatureDtoV2);
    _requireFeature(context, kprpcFeatureIconReferences);
    final dbs = _databases(fullDetails: _bool(params[0]), context: context);
    final out = <DatabaseAndIcons>[];
    for (final db in dbs) {
      out.add(DatabaseAndIcons(database: db, icons: _icons(db.fileName ?? '', context)));
    }
    return _sessionReply(context, out);
  }

  Future<Object?> _allIcons(List<Object?> params, KprpcCallContext context) async {
    _requireFeature(context, kprpcFeatureDtoV2);
    _requireFeature(context, kprpcFeatureIconReferences);
    return _icons(_str(params[0]), context);
  }

  /// `AllDatabases` for the one open vault. Empty when the vault is locked, or when its configuration is not version 3.
  List<Database2> _databases({required bool fullDetails, required KprpcCallContext context}) {
    final mapper = _mapper();
    if (mapper == null || !mapper.isCorrectVersion) return const [];
    final db = mapper.database(fullDetails: fullDetails, options: _options(context));
    return db == null ? const [] : [db];
  }

  /// `AllIcons(dbFileName)`: null for a database that is not open, as KeePassRPC returns null.
  IconCollection? _icons(String dbFileName, KprpcCallContext context) {
    final mapper = _mapper();
    if (mapper == null || dbFileName != port.identity.fileName) return null;
    return mapper.iconCollection(options: _options(context));
  }

  // ---- FindEntries ------------------------------------------------------------------------------------------------------

  Future<Object?> _findEntries(List<Object?> params, KprpcCallContext context) async {
    _requireFeature(context, kprpcFeatureDtoV2);
    final urls = _strings(params[0]);
    final requireFullUrlMatches = _bool(params[1]);
    final uuid = _str(params[2]);
    final dbFileName = _str(params[3]);
    final freeTextSearch = _str(params[4]);
    final username = _str(params[5]);

    final mapper = _mapper();
    if (mapper == null) {
      port.requestUnlock();
      return null;
    }
    // A named database that is not open is searched as the active one, as KeePassRPC's SelectDatabase does. The
    // version filter applies only to the search of all databases (ConfigIsCorrectVersion).
    if (dbFileName.isEmpty && !mapper.isCorrectVersion) return <Entry2>[];

    final file = mapper.file;
    final matcher = KprpcMatcher(
      file,
      suffixRules: suffixRules,
      onInvalidRegex: (entry, _) => _reportEntry(entry, KprpcEntryProblem.invalidRegex),
      onEntryConfigError: (entry) => _reportEntry(entry, KprpcEntryProblem.invalidConfiguration),
    );
    final List<KprpcMatch> matches;
    try {
      matches = matcher.findEntries(
        urls: urls,
        requireFullUrlMatches: requireFullUrlMatches,
        uuid: uuid,
        freeTextSearch: freeTextSearch,
        username: username,
      );
    } on KprpcMatchException catch (e) {
      throw KprpcMethodException(e.message);
    }
    final options = _options(context);
    final out = <Entry2>[];
    for (final match in matches) {
      final dto = mapper.fullEntry(
        match.entry,
        matchAccuracy: match.matchAccuracy,
        options: options,
        abortIfHidden: true,
      );
      if (dto != null) out.add(dto);
    }
    return out;
  }

  // ---- Configuration, metadata and passwords -----------------------------------------------------------------------

  Future<Object?> _getCurrentKFConfig(List<Object?> params, KprpcCallContext context) async {
    // C# lists the most recently used files. Kee Vault has one vault, so it lists that one by its identity.
    return Configuration(knownDatabases: [port.identity.fileName], autoCommit: true);
  }

  Future<Object?> _getApplicationMetadata(List<Object?> params, KprpcCallContext context) async {
    // The members Kee Vault 1 sends for a non-.NET host. Kee Vault 1 wrote `IsMono: "unknown"`, but the DTO has a
    // boolean there (C# `ApplicationMetadata.isMono`), so this is false.
    return ApplicationMetadata(
      keePassVersion: 'Kee Vault ${await _appVersion()} (${port.platform})',
      isMono: false,
      nETCLR: '0',
      nETversion: 'unknown',
      monoVersion: 'unknown',
    );
  }

  Future<Object?> _getPasswordProfiles(List<Object?> params, KprpcCallContext context) async {
    return List<String>.of(port.passwordProfileNames);
  }

  /// `GeneratePassword(profileName, url)`: a password from the named profile, and a backup of it for the page at `url`
  /// ([_storeBackup]). An unknown profile gives "" and stores nothing, as in C#.
  Future<Object?> _generatePassword(List<Object?> params, KprpcCallContext context) async {
    final password = _namedPassword(params);
    _storeBackup(password, _str(params[1]));
    return password;
  }

  /// `GeneratePasswordWithoutBackup(profileName)`: the same password as [_generatePassword], with no backup.
  Future<Object?> _generatePasswordWithoutBackup(List<Object?> params, KprpcCallContext context) async =>
      _namedPassword(params);

  /// `GeneratePasswordFromProfile(profile, url)`: one password that satisfies the profile the client derived from a
  /// site's password rules, and a backup of it for the page at `url`, as for [_generatePassword]. C# checks no client
  /// feature. An invalid profile is an `ArgumentException` error and a failed generation an `InvalidOperationException`
  /// one, as in C#, and neither stores a backup. The profile and the password are never logged.
  Future<Object?> _generatePasswordFromProfile(List<Object?> params, KprpcCallContext context) async {
    final password = _profilePassword(params[0]);
    _storeBackup(password, _str(params[1]));
    return password;
  }

  /// `GeneratePasswordFromProfileWithoutBackup(profile)`: the same password and errors as
  /// [_generatePasswordFromProfile], with no backup.
  Future<Object?> _generatePasswordFromProfileWithoutBackup(List<Object?> params, KprpcCallContext context) async =>
      _profilePassword(params[0]);

  /// `BackupGeneratedPassword(password, url)`: the extension calls it once the user copies, inserts or applies a
  /// password from one of the `WithoutBackup` methods. Stores a backup of it ([_storeBackup]) and answers null. A
  /// missing, empty or non-string password stores nothing, and missing parameters are not an error. The password is
  /// never logged.
  Future<Object?> _backupGeneratedPassword(List<Object?> params, KprpcCallContext context) async {
    _storeBackup(_str(params[0]), _str(params[1]));
    return null;
  }

  /// Stores a backup entry of [password] for the page at [url] (`StoreGeneratedPassword`) when the vault is open and its
  /// "Backup generated passwords" setting is on, and the password is not empty. C# skips the backup in the same way
  /// when no database is open. The write is queued and not waited for; the setting is read again when it runs.
  void _storeBackup(String password, String url) {
    if (password.isEmpty) return;
    final file = port.openFile;
    if (file == null || !GeneratedPasswordBackups.isEnabled(file)) return;
    unawaited(
      port
          .applyChange<void>((file) {
            if (!GeneratedPasswordBackups.isEnabled(file)) return;
            GeneratedPasswordBackups.add(file, password: password, url: url, source: GeneratedPasswordSource.kee);
          })
          .catchError((Object error) {
            l.w('kprpc: a generated password backup could not be stored (${error.runtimeType})');
          }),
    );
  }

  /// The password for the profile named by `params[0]`, shared by `GeneratePassword` and
  /// `GeneratePasswordWithoutBackup`.
  String _namedPassword(List<Object?> params) {
    final profileName = _str(params[0]);
    return port.generatePassword(profileName) ?? '';
  }

  /// The password for the profile in [raw], shared by the two `GeneratePasswordFromProfile` methods.
  String _profilePassword(Object? raw) {
    CustomPasswordProfileDto? profile;
    if (raw != null) {
      if (raw is! Map<String, dynamic>) throw _argument('The password profile must be a JSON object.');
      try {
        profile = CustomPasswordProfileDto.fromJson(raw);
      } on FormatException catch (e) {
        throw _argument('The password profile is not valid: ${e.message}');
      }
    }
    return CustomPasswordGenerator.generate(CustomPasswordProfile.prepare(profile));
  }

  // ---- Editors and unlock -------------------------------------------------------------------------------------------

  Future<Object?> _launchLoginEditor(List<Object?> params, KprpcCallContext context) async {
    final uuid = _str(params[0]);
    final mapper = _mapper();
    if (mapper == null) {
      port.requestUnlock();
      return null;
    }
    if (uuid.isEmpty) return null;
    final hex = _uuidOrNotFound(uuid);
    final home = _homeGroupOrThrow(mapper);
    final entry = _findEntryUnder(home, hex);
    if (entry == null) throw const KprpcMethodException('Could not find requested entry.');
    port.openEntry(hex);
    port.focusApp();
    return null;
  }

  Future<Object?> _launchGroupEditor(List<Object?> params, KprpcCallContext context) async {
    final uuid = _str(params[0]);
    final mapper = _mapper();
    if (mapper == null) {
      port.requestUnlock();
      return null;
    }
    if (uuid.isEmpty) return null;
    final hex = _uuidOrNotFound(uuid);
    final home = _homeGroupOrThrow(mapper);
    final group = _findGroupUnder(home, hex);
    if (group == null) throw const KprpcMethodException('Could not find requested entry.');
    port.openGroup(hex);
    port.focusApp();
    return null;
  }

  /// `OpenAndFocusDatabase`. Kee Vault has one vault, so this focuses the app, or asks for the unlock when locked.
  Future<Object?> _openAndFocusDatabase(List<Object?> params, KprpcCallContext context) async {
    _focusOrUnlock();
    return null;
  }

  /// `ChangeDatabase(fileName, closeCurrent)`. Kee Vault cannot open or close another vault, so this focuses the app,
  /// or asks for the unlock when locked. `closeCurrent` is ignored.
  Future<Object?> _changeDatabase(List<Object?> params, KprpcCallContext context) async {
    _focusOrUnlock();
    return null;
  }

  void _focusOrUnlock() {
    if (_mapper() == null) {
      port.requestUnlock();
    } else {
      port.focusApp();
    }
  }

  Future<Object?> _refuseDtoV1(List<Object?> params, KprpcCallContext context) async {
    throw const KprpcMethodException('Client feature missing: KPRPC_FEATURE_DTO_V2');
  }

  // ---- Writes -------------------------------------------------------------------------------------------------------

  /// `AddEntry(entry, parentUuid, dbFileName)`. The database name is not used: the app has one vault, and KeePassRPC's
  /// SelectDatabase falls back to the active database when the name matches none (plan §7.3).
  Future<Object?> _addEntry(List<Object?> params, KprpcCallContext context) async {
    _requireFeature(context, kprpcFeatureDtoV2);
    final parentUuid = _str(params[1]);
    if (port.openFile == null) {
      port.requestUnlock();
      return null;
    }
    final incoming = _entryParam(params[0], 'addEntry');
    final options = _options(context);
    return port.applyChange<Entry2>(
      (file) => _writer.addEntry(file, incoming, parentUuid: parentUuid, options: options),
    );
  }

  /// `UpdateEntry(entry, oldLoginUuid, urlMergeMode, dbFileName)`, with C#'s argument checks in its order.
  Future<Object?> _updateEntry(List<Object?> params, KprpcCallContext context) async {
    _requireFeature(context, kprpcFeatureDtoV2);
    final raw = params[0];
    final oldUuid = _str(params[1]);
    final modeValue = params[2];
    final urlMergeMode = modeValue is num ? modeValue.toInt() : 0;
    final dbFileName = _str(params[3]);
    if (raw == null) throw _argument('(new) entry was not passed to the updateEntry function');
    if (oldUuid.isEmpty) throw _argument('oldLoginUUID was not passed to the updateEntry function');
    if (dbFileName.isEmpty) throw _argument('dbFileName was not passed to the updateEntry function');
    final incoming = _entryParam(raw, 'updateEntry');
    if (port.openFile == null) {
      port.requestUnlock();
      return null;
    }
    final options = _options(context);
    final hex = oldUuid.toUpperCase();
    return port.applyChange<Entry2>(
      (file) => _writer.updateEntry(file, incoming, oldUuid: hex, urlMergeMode: urlMergeMode, options: options),
      entryUuid: hex,
    );
  }

  /// `GetAddonSettings()`: the `{settings, version}` that the event session sends as `config`, for the WebSocket session.
  /// It needs `BROWSER_SETTINGS_SYNC` from the client, and it is served from the cache while the vault is locked, as
  /// `_addonConfig` is for the event session. While the settings are unknown it answers `null`, as the event session
  /// leaves out `config`: the extension ignores a falsy result, so it neither applies nor sends settings.
  Future<Object?> _getAddonSettings(List<Object?> params, KprpcCallContext context) async {
    _requireFeature(context, kprpcBrowserSettingsSync);
    if (!port.addonSettingsKnown) return null;
    return _addonConfig();
  }

  /// `UpdateAddonSettings(settings, version)`: Kee Vault 1's method. It answers `null`, because the extension drops a
  /// `false` result (plan §7.3). It needs no client feature, as in Kee Vault 1.
  Future<Object?> _updateAddonSettings(List<Object?> params, KprpcCallContext context) async {
    final settings = params[0];
    if (settings != null && settings is! Map) {
      throw _argument('The addon settings must be an object.');
    }
    final version = params[1];
    if (version is! num) throw _argument('The addon settings version must be a number.');
    final prefs = settings == null ? null : Map<String, dynamic>.from(settings as Map);
    final versionNumber = version.toInt();
    // Settings that are already stored must not save the vault: the save's signal makes the extension compare its settings
    // again, and versions up to 4.2.10 and 4.3.1 can then send the same ones for ever.
    await port.applyChange<bool>(
      (file) => kprpcUpdateAddonSettings(file, prefs, versionNumber),
      needsSave: (changed) => changed,
    );
    return null;
  }

  /// The entry sent by the client. A value that is not an entry is a JSON-RPC error, with the reason and no value.
  static Entry2 _entryParam(Object? value, String method) {
    if (value is! Map<String, dynamic>) {
      throw KprpcMethodException('The entry passed to $method is not an object.', typeName: 'ArgumentException');
    }
    try {
      return Entry2.fromJson(value);
    } on FormatException catch (e) {
      throw KprpcMethodException(
        'The entry passed to $method is not valid: ${e.message}',
        typeName: 'ArgumentException',
      );
    }
  }

  static KprpcMethodException _argument(String message) {
    return KprpcMethodException(message, typeName: 'ArgumentException');
  }

  // ---- Helpers ------------------------------------------------------------------------------------------------------

  /// The event session wraps the reply as `{dbs, config}` (plan §7.3). The WebSocket session sends the bare array.
  /// `config` is left out while the addon settings are unknown, so that the extension does not take Kee Vault 1's
  /// defaults for "nothing stored yet" and send its settings to a vault that cannot store them.
  Object _sessionReply(KprpcCallContext context, List<Object> items) {
    if (context.sessionKind != KprpcSessionKind.event) return items;
    if (!port.addonSettingsKnown) return <String, Object?>{'dbs': items};
    return <String, Object?>{'dbs': items, 'config': _addonConfig()};
  }

  /// `{settings, version}` from the addon map. Without addon settings, the defaults Kee Vault 1 used (`{}` and -1).
  Map<String, Object?> _addonConfig() {
    final addon = port.addonSettings;
    final prefs = addon?['prefs'];
    final version = addon?['version'];
    return <String, Object?>{
      'settings': prefs is Map ? Map<String, dynamic>.from(prefs) : <String, dynamic>{},
      'version': version is num ? version.toInt() : -1,
    };
  }

  /// The app's version, or [kprpcUnknownAppVersion] when it cannot be read.
  Future<String> _appVersion() async {
    try {
      return await port.appVersion;
    } catch (error) {
      // The type only: the error text may name a path.
      l.w('kprpc: the app version could not be read (${error.runtimeType})');
      return kprpcUnknownAppVersion;
    }
  }

  /// The mapper for the open vault, or null when it is locked.
  KprpcVaultMapper? _mapper() {
    final file = port.openFile;
    if (file == null) return null;
    return _mapperFor(file);
  }

  /// A mapper for [file]. Each call makes a new one, so the configurations it reads are current.
  KprpcVaultMapper _mapperFor(k.KdbxFile file) {
    return KprpcVaultMapper(
      file: file,
      identity: port.identity,
      standardIconsBase64: _standardIcons,
      iconCache: _iconCacheFor(file),
      uuidGenerator: _uuidGenerator,
      onEntryProblem: _reportEntry,
    );
  }

  /// Custom icon conversions are kept for as long as the same [k.KdbxFile] is open.
  KprpcIconCache _iconCacheFor(k.KdbxFile file) {
    if (!identical(file, _iconCacheFile)) {
      _iconCacheFile = file;
      _iconCache = KprpcIconCache();
    }
    return _iconCache;
  }

  void _reportEntry(k.KdbxEntry entry, KprpcEntryProblem problem) {
    final uuid = kprpcUuidHex(entry.uuid);
    if (_reportedProblems.add('${problem.name}/$uuid')) {
      l.w('kprpc: entry $uuid reported as ${problem.name}; the app is told once');
      port.notifyEntryProblem(uuid, problem);
    }
  }

  KprpcDtoOptions _options(KprpcCallContext context) {
    return KprpcDtoOptions(
      iconReferences: context.hasFeature(kprpcFeatureIconReferences),
      entryClientMatchers: context.hasFeature(kprpcFeatureEntryClientMatchers),
      iconSet1: context.hasFeature(kprpcFeatureIconSet1),
      passkeys: context.hasFeature(kprpcFeaturePasskeys) && _passkeys.gate.offered,
    );
  }

  static void _requireFeature(KprpcCallContext context, String feature) {
    if (!context.hasFeature(feature)) {
      throw KprpcMethodException('Client feature missing: $feature');
    }
  }

  static k.KdbxGroup _homeGroupOrThrow(KprpcVaultMapper mapper) {
    try {
      return mapper.homeGroup;
    } on KprpcMatchException catch (e) {
      throw KprpcMethodException(e.message);
    }
  }

  static String _uuidOrNotFound(String text) {
    final valid = RegExp(r'^[0-9a-fA-F]{32}$').hasMatch(text);
    if (!valid) throw const KprpcMethodException('Could not find requested entry.');
    return text.toUpperCase();
  }

  static k.KdbxEntry? _findEntryUnder(k.KdbxGroup group, String hex) {
    for (final entry in group.entries.values) {
      if (kprpcUuidHex(entry.uuid) == hex) return entry;
    }
    for (final sub in group.groups.values) {
      final found = _findEntryUnder(sub, hex);
      if (found != null) return found;
    }
    return null;
  }

  static k.KdbxGroup? _findGroupUnder(k.KdbxGroup group, String hex) {
    if (kprpcUuidHex(group.uuid) == hex) return group;
    for (final sub in group.groups.values) {
      final found = _findGroupUnder(sub, hex);
      if (found != null) return found;
    }
    return null;
  }

  static String _str(Object? value) => value is String ? value : '';

  static bool _bool(Object? value) => value == true;

  static List<String> _strings(Object? value) {
    if (value is! List) return const [];
    return [
      for (final item in value)
        if (item is String) item,
    ];
  }
}
