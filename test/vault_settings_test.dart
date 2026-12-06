import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_autofill_service/flutter_autofill_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/argon2_params.dart';
import 'package:keevault/autofill_matching.dart';
import 'package:keevault/extension_methods.dart';
import 'package:keevault/urls.dart';
import 'package:keevault/ssh_agent/app/ssh_agent_vault_settings.dart';
import 'package:keevault/vault_settings/vault_settings.dart';
import 'package:public_suffix/public_suffix.dart';

import 'fixtures/kdbx_fixtures.dart';

final _t0 = DateTime.utc(2025, 1, 2, 3, 4, 5);
final _t1 = DateTime.utc(2025, 3, 4, 5, 6, 7);

final _credentials = Credentials(ProtectedValue.fromString('test'));

/// A new vault. Every timestamp the model might touch is [_t0]. A new vault stores the KDBX default history size of
/// 10 MiB, which is out of range for the per entry limit, so unless [settled] is false it is replaced by a size that
/// is in range: otherwise the first apply would also write the normalised size.
KdbxFile _newFile({String name = 'test', bool settled = true}) => withClock(Clock.fixed(_t0), () {
  final file = KdbxFormat().create(_credentials, name);
  if (settled) file.body.meta.historyMaxSize.set(1024 * 1024);
  return file;
});

/// Runs [body] with the clock at [_t1]
T _later<T>(T Function() body) => withClock(Clock.fixed(_t1), body);

Map<String, DateTime?> _timestamps(KdbxFile file) {
  final meta = file.body.meta;
  return {
    'databaseName': meta.databaseNameChanged.get(),
    'defaultUserName': meta.defaultUserNameChanged.get(),
    'masterKey': meta.masterKeyChanged.get(),
    'recycleBin': meta.recycleBinChanged.get(),
    'settings': meta.settingsChanged.get(),
  };
}

/// Applies [next] at [_t1]
VaultSettingsChanges _apply(KdbxFile file, VaultSettings next) => _later(() => VaultSettings.apply(file, next));

/// Cheap custom Argon2 values so that tests that save and reload are fast
VaultKdfSettings get _cheapKdf => VaultKdfSettings.argon2(iterations: 1, memoryBytes: 1024 * 1024, parallelism: 1);

Future<KdbxFile> _saveAndReload(KdbxFile file) async {
  final bytes = await file.save();
  return KdbxFormat().read(bytes, _credentials);
}

Future<void> main() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  DefaultSuffixRules.initFromString(await rootBundle.loadString('assets/public_suffix_list.dat'));

  test('the model is plain Dart that can run on the web: no dart:io, no Flutter', () {
    final files = Directory('lib/vault_settings').listSync().whereType<File>().where((f) => f.path.endsWith('.dart'));
    expect(files, isNotEmpty);
    for (final file in files) {
      final imports = file.readAsLinesSync().where((l) => l.startsWith('import ') || l.startsWith('export '));
      for (final line in imports) {
        expect(line, isNot(contains('dart:io')), reason: file.path);
        expect(line, isNot(contains('dart:isolate')), reason: file.path);
        expect(line, isNot(contains('package:flutter')), reason: file.path);
        expect(line, isNot(contains('package:material_ui')), reason: file.path);
        expect(line, isNot(contains('flutter_settings_screens')), reason: file.path);
        // The SSH agent's device settings file imports Flutter; the vault-wide settings live in a plain Dart file
        expect(line, isNot(contains('ssh_agent_settings.dart')), reason: file.path);
        expect(line, isNot(contains('extension_methods')), reason: file.path);
      }
    }
  });

  group('display name', () {
    test('database name, else root group name, else the default', () {
      final file = _newFile(name: 'Database');
      file.body.rootGroup.name.set('Group');
      expect(file.displayName, 'Database');
      file.body.meta.databaseName.set('  ');
      expect(file.displayName, 'Group');
      file.body.rootGroup.name.set('');
      expect(file.displayName, 'My Kee Vault');
      expect(file.displayName, defaultVaultName);
      expect(vaultDisplayName(file), defaultVaultName);
    });
  });

  group('Argon2BoostLevel', () {
    test('is the explicit inverse of the password strength category', () {
      expect(Argon2BoostLevel.veryHigh.strength, Argon2StrengthCategory.veryLow);
      expect(Argon2BoostLevel.high.strength, Argon2StrengthCategory.low);
      expect(Argon2BoostLevel.medium.strength, Argon2StrengthCategory.medium);
      expect(Argon2BoostLevel.low.strength, Argon2StrengthCategory.high);
      expect(Argon2BoostLevel.veryLow.strength, Argon2StrengthCategory.veryHigh);
      expect(Argon2BoostLevel.fromStrength(Argon2StrengthCategory.veryLow), Argon2BoostLevel.veryHigh);
      expect(Argon2BoostLevel.fromStrength(Argon2StrengthCategory.low), Argon2BoostLevel.high);
      expect(Argon2BoostLevel.fromStrength(Argon2StrengthCategory.medium), Argon2BoostLevel.medium);
      expect(Argon2BoostLevel.fromStrength(Argon2StrengthCategory.high), Argon2BoostLevel.low);
      expect(Argon2BoostLevel.fromStrength(Argon2StrengthCategory.veryHigh), Argon2BoostLevel.veryLow);
      for (final strength in Argon2StrengthCategory.values) {
        expect(Argon2BoostLevel.fromStrength(strength).strength, strength);
      }
    });

    test('presets are the Kee Vault 1 values', () {
      const mib = 1024 * 1024;
      final expected = {
        Argon2BoostLevel.veryHigh: (2, 75 * mib),
        Argon2BoostLevel.high: (1, 50 * mib),
        Argon2BoostLevel.medium: (1, 25 * mib),
        Argon2BoostLevel.low: (1, 10 * mib),
        Argon2BoostLevel.veryLow: (1, 3 * mib),
      };
      for (final entry in expected.entries) {
        final params = entry.key.params;
        expect((params.iterations, params.memory, params.parallelism), (entry.value.$1, entry.value.$2, 4));
      }
      expect(Argon2BoostLevel.veryHigh.params, Argon2Params.forStrength(Argon2StrengthCategory.veryLow));
      expect(Argon2BoostLevel.veryLow.params, Argon2Params.forStrength(Argon2StrengthCategory.veryHigh));
    });

    test('detect needs an exact match of all three values', () {
      for (final level in Argon2BoostLevel.values) {
        final p = level.params;
        expect(
          Argon2BoostLevel.detect(iterations: p.iterations, memoryBytes: p.memory, parallelism: p.parallelism),
          level,
        );
        expect(
          Argon2BoostLevel.detect(iterations: p.iterations + 1, memoryBytes: p.memory, parallelism: p.parallelism),
          isNull,
        );
        expect(
          Argon2BoostLevel.detect(iterations: p.iterations, memoryBytes: p.memory + 1, parallelism: p.parallelism),
          isNull,
        );
        expect(
          Argon2BoostLevel.detect(iterations: p.iterations, memoryBytes: p.memory, parallelism: p.parallelism + 1),
          isNull,
        );
      }
    });
  });

  group('custom KDF values', () {
    const mib = 1024 * 1024;
    Set<CustomKdfIssue> check({int i = 2, int m = 10 * mib, int p = 4}) =>
        CustomKdfLimits.validate(iterations: i, memoryBytes: m, parallelism: p);

    test('bounds are inclusive', () {
      expect(check(), isEmpty);
      expect(check(m: 1 * mib), isEmpty);
      expect(check(m: 75 * mib), isEmpty);
      expect(check(m: 1 * mib - 1), {CustomKdfIssue.memory});
      expect(check(m: 75 * mib + 1), {CustomKdfIssue.memory});
      expect(check(m: 0), {CustomKdfIssue.memory});
      expect(check(i: 1), isEmpty);
      expect(check(i: 100), isEmpty);
      expect(check(i: 0), {CustomKdfIssue.iterations});
      expect(check(i: 101), {CustomKdfIssue.iterations});
      expect(check(p: 1), isEmpty);
      expect(check(p: 8), isEmpty);
      expect(check(p: 0), {CustomKdfIssue.parallelism});
      expect(check(p: 9), {CustomKdfIssue.parallelism});
      expect(check(i: 0, m: 0, p: 0), CustomKdfIssue.values.toSet());
    });

    test('every preset is within the custom limits', () {
      for (final level in Argon2BoostLevel.values) {
        expect(VaultKdfSettings.preset(level).customIssues, isEmpty);
      }
    });

    test('customMiB converts and detects presets', () {
      final custom = VaultKdfSettings.customMiB(iterations: 3, memoryMiB: 20, parallelism: 2);
      expect(custom.memoryBytes, 20 * mib);
      expect(custom.memoryMiB, 20);
      expect(custom.isCustom, isTrue);
      expect(custom.boostLevel, isNull);
      final preset = VaultKdfSettings.customMiB(iterations: 2, memoryMiB: 75, parallelism: 4);
      expect(preset.isCustom, isFalse);
      expect(preset.boostLevel, Argon2BoostLevel.veryHigh);
      expect(preset, VaultKdfSettings.preset(Argon2BoostLevel.veryHigh));
    });

    test('customBoostOffered: current custom value, or dev and beta stages', () {
      bool offered(bool custom, String stage) =>
          VaultKdfSettings.customBoostOffered(currentIsCustom: custom, stage: stage);
      expect(offered(true, 'prod'), isTrue);
      expect(offered(true, 'dev'), isTrue);
      expect(offered(false, 'prod'), isFalse);
      expect(offered(false, 'dev'), isTrue);
      expect(offered(false, 'beta'), isTrue);
      expect(offered(false, ''), isFalse);
    });
  });

  group('registrableDomainOf', () {
    test('accepts hosts and URLs and normalises to the registrable domain', () {
      expect(registrableDomainOf('bank.com'), 'bank.com');
      expect(registrableDomainOf('  WWW.Bank.COM '), 'bank.com');
      expect(registrableDomainOf('https://login.bank.com/path?x=1#y'), 'bank.com');
      expect(registrableDomainOf('http://bank.com:8080'), 'bank.com');
      expect(registrableDomainOf('www.example.co.uk'), 'example.co.uk');
      expect(registrableDomainOf('user@bank.com'), isNull); // an email address, not a host
    });

    test('is null when there is none', () {
      expect(registrableDomainOf(''), isNull);
      expect(registrableDomainOf('   '), isNull);
      expect(registrableDomainOf('com'), isNull);
      expect(registrableDomainOf('co.uk'), isNull);
      expect(registrableDomainOf('localhost'), isNull);
      expect(registrableDomainOf('192.168.0.1'), isNull);
      expect(registrableDomainOf('http://[::1]:8080/'), isNull);
      expect(registrableDomainOf('two words.com'), isNull);
    });

    test('registrableDomainOrHost falls back to the host', () {
      expect(registrableDomainOrHost(' WWW.Bank.com '), 'bank.com');
      expect(registrableDomainOrHost('192.168.0.1'), '192.168.0.1');
      expect(registrableDomainOrHost('localhost'), 'localhost');
    });
  });

  group('read', () {
    test('defaults from a new vault', () {
      final s = VaultSettings.read(_newFile(settled: false));
      expect(s.name, 'test');
      expect(s.defaultUserName, '');
      expect(s.recycleBinEnabled, isTrue);
      expect(s.historyMaxItems, 20);
      // The KDBX default of 10 MiB per file is out of range for a per entry limit
      expect(s.historyMaxSizeKb, 1024);
      expect(s.defaultMatchAccuracy, MatchAccuracy.Domain);
      expect(s.matchedUrlAccuracyOverrides, isEmpty);
      expect(s.placeholdersEnabled, isFalse);
      expect(s.showPlaceholderOption, isFalse);
      expect(s.backupGeneratedPasswords, isFalse);
      expect(s.kdf.type, VaultKdfType.argon2);
      expect(s.kdf.iterations, 2);
      expect(s.kdf.memoryBytes, 1024 * 1024);
      expect(s.kdf.parallelism, 1);
      expect(s.kdf.isCustom, isTrue);
      expect(s.kdf.boostLevel, isNull);
    });

    test('equality compares content, overrides by content, and ignores showPlaceholderOption', () {
      final file = _newFile();
      final a = VaultSettings.read(file);
      final b = VaultSettings.read(file);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      final withOverride = a.copyWith(matchedUrlAccuracyOverrides: {'bank.com': MatchAccuracy.Exact});
      expect(withOverride, isNot(a));
      expect(withOverride, a.copyWith(matchedUrlAccuracyOverrides: {'bank.com': MatchAccuracy.Exact}));
      expect(
        withOverride.hashCode,
        a.copyWith(matchedUrlAccuracyOverrides: {'bank.com': MatchAccuracy.Exact}).hashCode,
      );
      expect(withOverride, isNot(a.copyWith(matchedUrlAccuracyOverrides: {'bank.com': MatchAccuracy.Domain})));
      expect(a.copyWith(name: 'x'), isNot(a));
      expect(a.copyWith(backupGeneratedPasswords: true), isNot(a));
      expect(a.copyWith(backupGeneratedPasswords: true).hashCode, isNot(a.hashCode));
      expect(a.copyWith(kdf: VaultKdfSettings.preset(Argon2BoostLevel.low)), isNot(a));
      expect(() => a.matchedUrlAccuracyOverrides['x.com'] = MatchAccuracy.Exact, throwsUnsupportedError);

      final shown = _newFile();
      shown.body.meta.browserSettings = shown.body.meta.browserSettings.copyWith(displayGlobalPlaceholderOption: true);
      final shownSettings = VaultSettings.read(shown);
      expect(shownSettings.showPlaceholderOption, isTrue);
      expect(shownSettings, a);
    });

    test('reads a KeeWeb (Argon2d) fixture and KeePass 2 KDBX 3 (AES-KDF) fixtures', () async {
      for (final name in ['keeweb', 'keepass2Kdbx3']) {
        final fixture = kdbxFixtures.singleWhere((f) => f.name == name);
        final file = await KdbxFormat().read(
          base64.decode(fixture.base64),
          Credentials(ProtectedValue.fromString(fixture.password)),
        );
        final s = VaultSettings.read(file);
        expect(s.name, isNotEmpty);
        expect(VaultSettingsLimits.historyMaxItemsInRange(s.historyMaxItems), isTrue);
        expect(VaultSettingsLimits.historyMaxSizeKbInRange(s.historyMaxSizeKb), isTrue);
        if (name == 'keeweb') {
          expect(s.kdf.type, VaultKdfType.argon2);
          expect(s.kdf.iterations, isNotNull);
        } else {
          expect(s.kdf.type, VaultKdfType.aes);
          expect(s.kdf.aesRounds, greaterThan(0));
          expect(s.kdf.isArgon2, isFalse);
          expect(s.kdf.isCustom, isFalse);
          expect(s.kdf.iterations, isNull);
        }
      }
    });

    test('a file made by the app\'s own code path has the preset of its password strength, inverted', () async {
      // forStrength(medium) is used for a password of medium strength: the boost is medium too
      final file = KdbxFormat().create(
        _credentials,
        'x',
        header: KdbxHeader.createV4_1()
          ..writeKdfParameters(
            VarDictionary([
              KdfField.uuid.item(KeyEncrypterKdf.kdfUuidForType(KdfType.Argon2d).toBytes()),
              KdfField.salt.item(ByteUtils.randomBytes(32)),
              KdfField.parallelism.item(4),
              KdfField.iterations.item(2),
              KdfField.memory.item(75 * 1024 * 1024),
              KdfField.version.item(0x13),
            ]),
          ),
      );
      expect(VaultSettings.read(file).kdf.boostLevel, Argon2BoostLevel.veryHigh);
    });
  });

  group('normalisation', () {
    test('history items outside 1..999 are shown as 999', () {
      for (final stored in [null, 0, -1, -5, 1000, 100000]) {
        expect(VaultSettingsLimits.normaliseHistoryMaxItems(stored), 999, reason: '$stored');
      }
      for (final stored in [1, 20, 999]) {
        expect(VaultSettingsLimits.normaliseHistoryMaxItems(stored), stored);
      }
      final file = _newFile();
      file.body.meta.historyMaxItems.set(0);
      expect(VaultSettings.read(file).historyMaxItems, 999);
      file.body.meta.historyMaxItems.set(-1);
      expect(VaultSettings.read(file).historyMaxItems, 999);
    });

    test('history size rounds to the nearest KB and out of range becomes 1024 KB', () {
      int kb(int? bytes) => VaultSettingsLimits.normaliseHistoryMaxSizeKb(bytes);
      expect(kb(1024), 1);
      expect(kb(1500), 1);
      expect(kb(1536), 2); // halves round up
      expect(kb(512), 1);
      expect(kb(511), 1024); // rounds to 0 KB: out of range
      expect(kb(0), 1024);
      expect(kb(-1), 1024);
      expect(kb(null), 1024);
      expect(kb(1024 * 1024), 1024);
      expect(kb(2048 * 1024), 2048);
      expect(kb(2048 * 1024 + 511), 2048);
      expect(kb(2048 * 1024 + 512), 1024); // rounds to 2049 KB: out of range
      expect(kb(10 * 1024 * 1024), 1024); // the KDBX default
      expect(kb(9007199254740991), 1024);
    });

    test('an untouched out-of-range file is not dirty, but saving anything makes the normalised values real', () {
      final file = _newFile();
      file.body.meta.historyMaxItems.set(0);
      file.body.meta.historyMaxSize.set(10 * 1024 * 1024);
      final initial = VaultSettings.read(file);
      expect(initial.historyMaxItems, 999);
      expect(initial.historyMaxSizeKb, 1024);
      // "has changes" is a comparison of the draft with the normalised initial settings
      expect(initial.copyWith(), initial);

      // Saving the unchanged draft writes the normalised history values (the raw values differ) and nothing else
      var changes = _apply(file, initial);
      expect(changes.fields, {VaultSettingsField.historyMaxItems, VaultSettingsField.historyMaxSize});
      expect(file.body.meta.historyMaxItems.get(), 999);
      expect(file.body.meta.historyMaxSize.get(), 1024 * 1024);
      // and is then stable
      changes = _apply(file, VaultSettings.read(file));
      expect(changes.isEmpty, isTrue);
    });

    test('a non-whole-KB size that rounds to the draft value stays unwritten until changed', () {
      final file = _newFile();
      file.body.meta.historyMaxSize.set(1500);
      final initial = VaultSettings.read(file);
      expect(initial.historyMaxSizeKb, 1);
      expect(_apply(file, initial).isEmpty, isTrue);
      expect(file.body.meta.historyMaxSize.get(), 1500);
      expect(_apply(file, initial.copyWith(historyMaxSizeKb: 2)).fields, {VaultSettingsField.historyMaxSize});
      expect(file.body.meta.historyMaxSize.get(), 2048);
    });
  });

  group('apply', () {
    late KdbxFile file;
    late VaultSettings initial;

    setUp(() {
      file = _newFile();
      initial = VaultSettings.read(file);
    });

    /// What changed in [file] when [next] is applied, and that exactly [stamped] of the timestamps moved to [_t1]
    void expectApply(VaultSettings next, Set<VaultSettingsField> fields, Set<String> stamped) {
      final changes = _apply(file, next);
      expect(changes.fields, fields);
      final stamps = _timestamps(file);
      for (final key in stamps.keys) {
        expect(stamps[key], stamped.contains(key) ? _t1 : _t0, reason: key);
      }
    }

    test('an unchanged draft writes nothing at all', () {
      final before = _timestamps(file);
      final kdfBefore = file.header.readKdfParameters.write();
      final changes = _apply(file, initial);
      expect(changes.isEmpty, isTrue);
      expect(changes.kdfChanged, isFalse);
      expect(_timestamps(file), before);
      expect(file.header.readKdfParameters.write(), kdfBefore);
      expect(file.body.meta.customData['KeePassRPC.Config'], isNull);
      expect(file.body.meta.recycleBinEnabled.get(), isNull);
    });

    test('name writes the database name and the root group name', () {
      file.body.rootGroup.name.set('Old group name');
      expectApply(initial.copyWith(name: '  New name '), {VaultSettingsField.name}, {'databaseName'});
      expect(file.body.meta.databaseName.get(), 'New name');
      expect(file.body.rootGroup.name.get(), 'New name');
      expect(file.displayName, 'New name');
    });

    test('default username', () {
      expectApply(
        initial.copyWith(defaultUserName: 'me@example.com'),
        {VaultSettingsField.defaultUserName},
        {'defaultUserName'},
      );
      expect(file.body.meta.defaultUserName.get(), 'me@example.com');
      expect(VaultSettings.read(file).defaultUserName, 'me@example.com');
      _apply(file, VaultSettings.read(file).copyWith(defaultUserName: ''));
      expect(VaultSettings.read(file).defaultUserName, '');
    });

    test('recycle bin', () {
      expectApply(initial.copyWith(recycleBinEnabled: false), {VaultSettingsField.recycleBinEnabled}, {'recycleBin'});
      expect(file.body.meta.recycleBinEnabled.get(), isFalse);
      expect(VaultSettings.read(file).recycleBinEnabled, isFalse);
      // The bin group is created by kdbx on the first deletion, so enabling only needs the flag
      expect(file.body.meta.recycleBinUUID.get(), isNull);
      final disabled = VaultSettings.read(file);
      final changes = _later(() => VaultSettings.apply(file, disabled.copyWith(recycleBinEnabled: true)));
      expect(changes.fields, {VaultSettingsField.recycleBinEnabled});
      expect(file.body.meta.recycleBinEnabled.get(), isTrue);
      expect(file.body.meta.recycleBinUUID.get(), isNull);
      expect(file.recycleBin, isNull);
    });

    test('history items', () {
      expectApply(initial.copyWith(historyMaxItems: 5), {VaultSettingsField.historyMaxItems}, {'settings'});
      expect(file.body.meta.historyMaxItems.get(), 5);
    });

    test('history size is stored in bytes', () {
      expectApply(initial.copyWith(historyMaxSizeKb: 2048), {VaultSettingsField.historyMaxSize}, {'settings'});
      expect(file.body.meta.historyMaxSize.get(), 2048 * 1024);
    });

    test('default match accuracy', () {
      expectApply(
        initial.copyWith(defaultMatchAccuracy: MatchAccuracy.Hostname),
        {VaultSettingsField.defaultMatchAccuracy},
        {'settings'},
      );
      expect(file.body.meta.browserSettings.defaultMatchAccuracy, MatchAccuracy.Hostname);
    });

    test('match accuracy overrides, including removal', () {
      expectApply(
        initial.copyWith(
          matchedUrlAccuracyOverrides: {'bank.com': MatchAccuracy.Exact, 'a.co.uk': MatchAccuracy.Domain},
        ),
        {VaultSettingsField.matchedUrlAccuracyOverrides},
        {'settings'},
      );
      expect(file.body.meta.browserSettings.matchedURLAccuracyOverrides, {'bank.com': 'Exact', 'a.co.uk': 'Domain'});
      final json = jsonDecode(file.body.meta.customData['KeePassRPC.Config']!.value) as Map<String, dynamic>;
      expect(json['matchedURLAccuracyOverrides'], {'bank.com': 'Exact', 'a.co.uk': 'Domain'});
      final read = VaultSettings.read(file);
      expect(read.matchedUrlAccuracyOverrides, {'bank.com': MatchAccuracy.Exact, 'a.co.uk': MatchAccuracy.Domain});
      // The same entries in another order are not a change
      expect(
        _apply(
          file,
          read.copyWith(
            matchedUrlAccuracyOverrides: {'a.co.uk': MatchAccuracy.Domain, 'bank.com': MatchAccuracy.Exact},
          ),
        ).isEmpty,
        isTrue,
      );
      _apply(file, read.copyWith(matchedUrlAccuracyOverrides: {}));
      expect(file.body.meta.browserSettings.matchedURLAccuracyOverrides, isEmpty);
    });

    test('stored overrides with an unknown accuracy are dropped when read, and only rewritten if overrides change', () {
      file.body.meta.browserSettings = file.body.meta.browserSettings.copyWith(
        matchedURLAccuracyOverrides: {'bank.com': 'Exact', 'x.com': 'Bogus'},
      );
      final s = VaultSettings.read(file);
      expect(s.matchedUrlAccuracyOverrides, {'bank.com': MatchAccuracy.Exact});
      // The stored map differs from the model, so a save writes the cleaned one
      expect(_apply(file, s).fields, {VaultSettingsField.matchedUrlAccuracyOverrides});
      expect(file.body.meta.browserSettings.matchedURLAccuracyOverrides, {'bank.com': 'Exact'});
    });

    test('placeholders write only Enabled or Disabled and anything else reads as off', () {
      expectApply(initial.copyWith(placeholdersEnabled: true), {VaultSettingsField.placeholdersEnabled}, {'settings'});
      expect(file.body.meta.browserSettings.defaultPlaceholderHandling, 'Enabled');
      final enabled = VaultSettings.read(file);
      expect(enabled.placeholdersEnabled, isTrue);
      expect(enabled.showPlaceholderOption, isTrue); // enabled, so it can always be turned off
      _apply(file, enabled.copyWith(placeholdersEnabled: false));
      expect(file.body.meta.browserSettings.defaultPlaceholderHandling, 'Disabled');
      expect(VaultSettings.read(file).showPlaceholderOption, isFalse);

      for (final other in ['Default', 'disabled', 'enabled', '', 'Enabled ']) {
        file.body.meta.browserSettings = file.body.meta.browserSettings.copyWith(defaultPlaceholderHandling: other);
        final s = VaultSettings.read(file);
        expect(s.placeholdersEnabled, isFalse, reason: other);
        // off is off: not rewritten
        expect(_apply(file, s).isEmpty, isTrue, reason: other);
        expect(file.body.meta.browserSettings.defaultPlaceholderHandling, other);
      }
    });

    test('placeholder option is shown if the file asks for it, and is never written', () {
      file.body.meta.browserSettings = file.body.meta.browserSettings.copyWith(displayGlobalPlaceholderOption: true);
      final s = VaultSettings.read(file);
      expect(s.showPlaceholderOption, isTrue);
      expect(s.placeholdersEnabled, isFalse);
      _apply(file, s.copyWith(defaultMatchAccuracy: MatchAccuracy.Exact));
      expect(file.body.meta.browserSettings.displayGlobalPlaceholderOption, isTrue);
    });

    test('browser settings keep rootUUID, displayPriorityField and everything else we do not offer', () {
      final uuid = KdbxUuid.random().uuid;
      file.body.meta.browserSettings = BrowserDbSettings(
        version: 3,
        rootUUID: uuid,
        defaultMatchAccuracy: MatchAccuracy.Hostname,
        defaultPlaceholderHandling: 'Enabled',
        displayPriorityField: true,
        displayGlobalPlaceholderOption: true,
        matchedURLAccuracyOverrides: {'bank.com': 'Exact'},
      );
      final s = VaultSettings.read(file);
      _apply(
        file,
        s.copyWith(
          defaultMatchAccuracy: MatchAccuracy.Domain,
          matchedUrlAccuracyOverrides: {'other.com': MatchAccuracy.Hostname},
          placeholdersEnabled: false,
        ),
      );
      final b = file.body.meta.browserSettings;
      expect(b.rootUUID, uuid);
      expect(b.displayPriorityField, isTrue);
      expect(b.displayGlobalPlaceholderOption, isTrue);
      expect(b.version, 3);
      expect(b.defaultMatchAccuracy, MatchAccuracy.Domain);
      expect(b.defaultPlaceholderHandling, 'Disabled');
      expect(b.matchedURLAccuracyOverrides, {'other.com': 'Hostname'});
    });

    test('backup generated passwords is its own custom data value and bumps SettingsChanged', () {
      final keeVaultConfigBefore = file.body.meta.customData['KeeVault.Config'];
      expectApply(
        initial.copyWith(backupGeneratedPasswords: true),
        {VaultSettingsField.backupGeneratedPasswords},
        {'settings'},
      );
      final item = file.body.meta.customData['KeeVault.BackupGeneratedPasswords']!;
      expect(item.value, 'true');
      expect(item.lastModified, _t1);
      expect(file.body.meta.customData['KeeVault.Config'], keeVaultConfigBefore);
      expect(file.body.meta.customData['KeePassRPC.Config'], isNull);
      expect(VaultSettings.read(file).backupGeneratedPasswords, isTrue);

      _apply(file, VaultSettings.read(file).copyWith(backupGeneratedPasswords: false));
      expect(file.body.meta.customData['KeeVault.BackupGeneratedPasswords']!.value, 'false');
      expect(VaultSettings.read(file).backupGeneratedPasswords, isFalse);
    });

    test('an unknown backup generated passwords value reads as off and is only rewritten when turned on', () {
      file.body.meta.customData['KeeVault.BackupGeneratedPasswords'] = (value: 'maybe', lastModified: _t0);
      final s = VaultSettings.read(file);
      expect(s.backupGeneratedPasswords, isFalse);
      expect(_apply(file, s).isEmpty, isTrue);
      expect(file.body.meta.customData['KeeVault.BackupGeneratedPasswords']!.value, 'maybe');
      expect(_apply(file, s.copyWith(backupGeneratedPasswords: true)).fields, {
        VaultSettingsField.backupGeneratedPasswords,
      });
      expect(file.body.meta.customData['KeeVault.BackupGeneratedPasswords']!.value, 'true');
    });

    test('several fields at once touch only their own timestamps', () {
      expectApply(
        initial.copyWith(name: 'Renamed', historyMaxItems: 3, recycleBinEnabled: false),
        {VaultSettingsField.name, VaultSettingsField.historyMaxItems, VaultSettingsField.recycleBinEnabled},
        {'databaseName', 'settings', 'recycleBin'},
      );
    });

    test('invalid drafts are rejected before anything is written', () {
      final before = _timestamps(file);
      final bad = [
        initial.copyWith(name: ' '),
        initial.copyWith(historyMaxItems: 0),
        initial.copyWith(historyMaxItems: 1000),
        initial.copyWith(historyMaxSizeKb: 0),
        initial.copyWith(historyMaxSizeKb: 2049),
        initial.copyWith(kdf: VaultKdfSettings.customMiB(iterations: 1, memoryMiB: 76, parallelism: 1)),
        initial.copyWith(kdf: const VaultKdfSettings.aes(rounds: 10)),
      ];
      for (final draft in bad) {
        expect(() => VaultSettings.apply(file, draft.copyWith(defaultUserName: 'changed')), throwsArgumentError);
        expect(draft.invalidFields(initial: initial), isNotEmpty);
      }
      expect(file.body.meta.defaultUserName.get(), '');
      expect(_timestamps(file), before);
      expect(initial.invalidFields(initial: initial), isEmpty);
      expect(initial.invalidFields(), isEmpty);
      expect(bad[0].invalidFields(), {VaultSettingsField.name});
      expect(bad[1].invalidFields(), {VaultSettingsField.historyMaxItems});
      expect(bad[3].invalidFields(), {VaultSettingsField.historyMaxSize});
      expect(bad[5].invalidFields(initial: initial), {VaultSettingsField.kdf});
    });

    test('an existing KDF outside the custom limits is accepted while unchanged', () {
      final params = file.header.readKdfParameters;
      KdfField.memory.write(params, 200 * 1024 * 1024);
      file.header.writeKdfParameters(params);
      final s = VaultSettings.read(file);
      expect(s.kdf.customIssues, {CustomKdfIssue.memory});
      expect(s.invalidFields(initial: s), isEmpty);
      expect(s.invalidFields(), {VaultSettingsField.kdf});
      expect(_apply(file, s.copyWith(historyMaxItems: 7)).fields, {VaultSettingsField.historyMaxItems});
    });
  });

  group('Argon2id (read-only)', () {
    KdbxFile argon2idFile() {
      final file = withClock(
        Clock.fixed(_t0),
        () => KdbxFormat().create(_credentials, 'test', header: KdbxHeader.createV4Argon2id()),
      );
      file.body.meta.historyMaxSize.set(1024 * 1024);
      return file;
    }

    test('is read as other, and a change to something other than the KDF keeps Argon2id and its parameters', () {
      final file = argon2idFile();
      expect(KeyEncrypterKdf.kdfTypeFor(file.header.readKdfParameters), KdfType.Argon2id);
      final before = file.header.readKdfParameters.write();

      final settings = VaultSettings.read(file);
      expect(settings.kdf, const VaultKdfSettings.other());
      expect(settings.kdf.type, VaultKdfType.other);

      final changes = _apply(file, settings.copyWith(defaultUserName: 'alice'));
      expect(changes.fields, {VaultSettingsField.defaultUserName});
      expect(changes.kdfChanged, isFalse);
      expect(KeyEncrypterKdf.kdfTypeFor(file.header.readKdfParameters), KdfType.Argon2id);
      expect(file.header.readKdfParameters.write(), before);
      expect(VaultSettings.read(file).kdf, const VaultKdfSettings.other());
    });

    test('an Argon2id key derivation is never replaced by Argon2d', () {
      final file = argon2idFile();
      final before = file.header.readKdfParameters.write();
      expect(() => _apply(file, VaultSettings.read(file).copyWith(kdf: _cheapKdf)), throwsArgumentError);
      expect(file.header.readKdfParameters.write(), before);
      expect(KeyEncrypterKdf.kdfTypeFor(file.header.readKdfParameters), KdfType.Argon2id);
    });
  });

  group('editsAppliedTo', () {
    test('keeps the latest value of every field that the draft did not change', () {
      final initial = VaultSettings.read(_newFile());
      final latest = initial.copyWith(
        name: 'renamed elsewhere',
        defaultUserName: 'someone',
        historyMaxItems: 5,
        matchedUrlAccuracyOverrides: {'bank.com': MatchAccuracy.Exact},
        kdf: VaultKdfSettings.preset(Argon2BoostLevel.low),
      );
      final draft = initial.copyWith(recycleBinEnabled: false, historyMaxSizeKb: 7);

      final result = draft.editsAppliedTo(initial: initial, latest: latest.copyWith(backupGeneratedPasswords: true));
      expect(result.backupGeneratedPasswords, isTrue);
      expect(
        initial
            .copyWith(backupGeneratedPasswords: true)
            .editsAppliedTo(initial: initial, latest: latest)
            .backupGeneratedPasswords,
        isTrue,
      );

      expect(result.recycleBinEnabled, isFalse);
      expect(result.historyMaxSizeKb, 7);
      expect(result.name, 'renamed elsewhere');
      expect(result.defaultUserName, 'someone');
      expect(result.historyMaxItems, 5);
      expect(result.matchedUrlAccuracyOverrides, {'bank.com': MatchAccuracy.Exact});
      expect(result.kdf, VaultKdfSettings.preset(Argon2BoostLevel.low));
    });

    test('an edited override list or key derivation replaces the latest one as a whole', () {
      final initial = VaultSettings.read(_newFile());
      final latest = initial.copyWith(
        matchedUrlAccuracyOverrides: {'a.com': MatchAccuracy.Exact},
        kdf: VaultKdfSettings.preset(Argon2BoostLevel.low),
      );
      final draft = initial.copyWith(
        matchedUrlAccuracyOverrides: {'b.com': MatchAccuracy.Hostname},
        kdf: VaultKdfSettings.preset(Argon2BoostLevel.high),
      );
      final result = draft.editsAppliedTo(initial: initial, latest: latest);
      expect(result.matchedUrlAccuracyOverrides, {'b.com': MatchAccuracy.Hostname});
      expect(result.kdf, VaultKdfSettings.preset(Argon2BoostLevel.high));
    });

    test('an untouched draft becomes the latest settings', () {
      final initial = VaultSettings.read(_newFile());
      final latest = initial.copyWith(name: 'other', recycleBinEnabled: false);
      expect(initial.editsAppliedTo(initial: initial, latest: latest), latest);
    });
  });

  group('KDF', () {
    late KdbxFile file;
    late VaultSettings initial;

    setUp(() {
      file = _newFile();
      initial = VaultSettings.read(file);
    });

    test('every preset is detected after it is written, and custom values are not', () {
      for (final level in Argon2BoostLevel.values) {
        _apply(file, VaultSettings.read(file).copyWith(kdf: VaultKdfSettings.preset(level)));
        final read = VaultSettings.read(file);
        expect(read.kdf.boostLevel, level);
        expect(read.kdf.isCustom, isFalse);
        final params = file.header.readKdfParameters;
        expect(KdfField.iterations.read(params), level.params.iterations);
        expect(KdfField.memory.read(params), level.params.memory);
        expect(KdfField.parallelism.read(params), level.params.parallelism);
      }
      _apply(file, VaultSettings.read(file).copyWith(kdf: _cheapKdf));
      expect(VaultSettings.read(file).kdf.isCustom, isTrue);
      expect(VaultSettings.read(file).kdf, _cheapKdf);
    });

    test('a change writes the parameters, a NEW salt and bumps MasterKeyChanged, but no other timestamp', () {
      final before = file.header.readKdfParameters;
      final saltBefore = KdfField.salt.read(before)!;
      final versionBefore = KdfField.version.read(before);
      final uuidBefore = KdfField.uuid.read(before);

      final changes = _apply(file, initial.copyWith(kdf: VaultKdfSettings.preset(Argon2BoostLevel.medium)));
      expect(changes.fields, {VaultSettingsField.kdf});
      expect(changes.kdfChanged, isTrue);
      final stamps = _timestamps(file);
      expect(stamps['masterKey'], _t1);
      for (final key in ['databaseName', 'defaultUserName', 'recycleBin', 'settings']) {
        expect(stamps[key], _t0, reason: key);
      }
      final after = file.header.readKdfParameters;
      expect(KdfField.salt.read(after), hasLength(32));
      expect(KdfField.salt.read(after), isNot(saltBefore));
      expect(KdfField.version.read(after), versionBefore);
      expect(KdfField.uuid.read(after), uuidBefore);
      expect(VaultSettings.read(file).kdf.boostLevel, Argon2BoostLevel.medium);
    });

    test('the salt is new even when the same values are written again through a different route', () {
      final first = _apply(file, initial.copyWith(kdf: _cheapKdf));
      expect(first.kdfChanged, isTrue);
      final salt1 = KdfField.salt.read(file.header.readKdfParameters);
      _apply(file, VaultSettings.read(file).copyWith(kdf: VaultKdfSettings.preset(Argon2BoostLevel.veryLow)));
      _apply(file, VaultSettings.read(file).copyWith(kdf: _cheapKdf));
      expect(KdfField.salt.read(file.header.readKdfParameters), isNot(salt1));
    });

    test('kdbx.dart does not renew the KDF salt on save (so apply must)', () async {
      final salt = KdfField.salt.read(file.header.readKdfParameters)!;
      final bytes = await file.save();
      final reloaded = await KdbxFormat().read(bytes, _credentials);
      expect(KdfField.salt.read(reloaded.header.readKdfParameters), salt);
    });

    test('switching from the AES-KDF of a KDBX 3 file to Argon2 upgrades the file and keeps working', () async {
      final fixture = kdbxFixtures.singleWhere((f) => f.name == 'keepass2Kdbx3');
      final credentials = Credentials(ProtectedValue.fromString(fixture.password));
      final v3 = await KdbxFormat().read(base64.decode(fixture.base64), credentials);
      final s = VaultSettings.read(v3);
      expect(s.kdf.type, VaultKdfType.aes);
      // The AES-KDF itself is not editable
      expect(
        () => VaultSettings.apply(v3, s.copyWith(kdf: const VaultKdfSettings.aes(rounds: 1), defaultUserName: 'x')),
        throwsArgumentError,
      );
      expect(s.invalidFields(initial: s), isEmpty);
      // Without the initial settings an AES-KDF cannot be told to be unchanged
      expect(s.invalidFields(), {VaultSettingsField.kdf});
      // Unchanged: the key derivation is left alone (and the file is still a KDBX 3 one)
      expect(VaultSettings.apply(v3, s).kdfChanged, isFalse);
      expect(v3.header.version.major, 3);

      final changes = VaultSettings.apply(v3, s.copyWith(kdf: _cheapKdf));
      expect(changes.kdfChanged, isTrue);
      expect(v3.header.version.major, 4);
      final reloaded = await KdbxFormat().read(await v3.save(), credentials);
      expect(VaultSettings.read(reloaded).kdf, _cheapKdf);
      expect(reloaded.body.rootGroup.getAllEntries().length, v3.body.rootGroup.getAllEntries().length);
    });
  });

  group('save and reload', () {
    test('changed settings survive a save and read', () async {
      final file = _newFile();
      final initial = VaultSettings.read(file);
      final uuid = KdbxUuid.random().uuid;
      file.body.meta.browserSettings = file.body.meta.browserSettings.copyWith(
        rootUUID: uuid,
        displayPriorityField: true,
        displayGlobalPlaceholderOption: true,
      );
      final next = initial.copyWith(
        name: 'A new name',
        defaultUserName: 'me@example.com',
        recycleBinEnabled: false,
        historyMaxItems: 12,
        historyMaxSizeKb: 300,
        defaultMatchAccuracy: MatchAccuracy.Exact,
        matchedUrlAccuracyOverrides: {'bank.com': MatchAccuracy.Hostname},
        placeholdersEnabled: true,
        backupGeneratedPasswords: true,
        kdf: _cheapKdf,
        sshAlwaysConfirm: true,
        sshDefaultApproval: SshVaultApprovalDefault.neverAsk,
      );
      final changes = _apply(file, next);
      expect(changes.fields, VaultSettingsField.values.toSet());

      final reloaded = await _saveAndReload(file);
      final read = VaultSettings.read(reloaded);
      expect(read, next);
      expect(read.showPlaceholderOption, isTrue);
      expect(reloaded.body.rootGroup.name.get(), 'A new name');
      expect(reloaded.body.meta.browserSettings.rootUUID, uuid);
      expect(reloaded.body.meta.browserSettings.displayPriorityField, isTrue);
      expect(reloaded.body.meta.historyMaxSize.get(), 300 * 1024);
      expect(reloaded.body.meta.masterKeyChanged.get(), _t1);
      // Nothing is left to change
      expect(VaultSettings.apply(reloaded, read).isEmpty, isTrue);
    });
  });

  group('merge', () {
    test('a KDF-only change on file A is adopted after B.merge(A)', () async {
      final original = _newFile();
      final bytes = await original.save();
      final a = await KdbxFormat().read(bytes, _credentials);
      final b = await KdbxFormat().read(bytes, _credentials);
      final kdfB = b.header.readKdfParameters.write();
      expect(a.header.readKdfParameters.write(), kdfB);

      final changes = _apply(a, VaultSettings.read(a).copyWith(kdf: VaultKdfSettings.preset(Argon2BoostLevel.low)));
      expect(changes.fields, {VaultSettingsField.kdf});
      expect(b.header.readKdfParameters.write(), kdfB);

      b.merge(a);
      expect(VaultSettings.read(b).kdf.boostLevel, Argon2BoostLevel.low);
      expect(KdfField.salt.read(b.header.readKdfParameters), KdfField.salt.read(a.header.readKdfParameters));
      expect(b.body.meta.masterKeyChanged.get(), _t1);
    });

    test('without the MasterKeyChanged bump the change would not be adopted', () async {
      final bytes = await _newFile().save();
      final a = await KdbxFormat().read(bytes, _credentials);
      final b = await KdbxFormat().read(bytes, _credentials);
      final kdfB = b.header.readKdfParameters.write();
      _later(() {
        final params = a.header.readKdfParameters;
        KdfField.iterations.write(params, 9);
        a.header.writeKdfParameters(params);
      });
      b.merge(a);
      expect(b.header.readKdfParameters.write(), kdfB);
    });

    test('the other settings are adopted by the older copy too', () async {
      final bytes = await _newFile().save();
      final a = await KdbxFormat().read(bytes, _credentials);
      final b = await KdbxFormat().read(bytes, _credentials);
      final next = VaultSettings.read(a).copyWith(
        name: 'Merged',
        defaultUserName: 'u',
        recycleBinEnabled: false,
        historyMaxItems: 4,
        historyMaxSizeKb: 64,
        defaultMatchAccuracy: MatchAccuracy.Hostname,
        placeholdersEnabled: true,
        backupGeneratedPasswords: true,
      );
      _apply(a, next);
      b.merge(a);
      expect(VaultSettings.read(b), next);
    });
  });

  group('overrides change autofill matching', () {
    AutofillMetadata metadata(String domain) => AutofillMetadata(
      appId: 'com.android.chrome',
      appIdSource: AppIdSource.component,
      appIsBrowser: true,
      webDomains: {AutofillWebDomain(scheme: 'https', domain: domain, dalVerified: true, focused: true)},
      isWebOrigin: true,
      saveInfo: null,
    );

    test('an override written by apply is used by AutofillMatches', () {
      final file = _newFile();
      KdbxEntry add(String title, String url) {
        final entry = KdbxEntry.create(file, file.body.rootGroup)
          ..setString(KdbxKeyCommon.TITLE, PlainValue(title))
          ..setString(KdbxKeyCommon.URL, PlainValue(url));
        file.body.rootGroup.addEntry(entry);
        return entry;
      }

      final www = add('www', 'https://www.bank.com');
      final login = add('login', 'https://login.bank.com');
      final other = add('other', 'https://example.org');
      AutofillMatches compute() => AutofillMatches.compute(
        AutofillTarget.fromMetadata(metadata('www.bank.com'), ownPackageName: 'com.keevault.keevault'),
        file.body.rootGroup.getAllEntries().values,
        file,
      );

      // By default any host on the registrable domain matches
      var matches = compute();
      expect(matches[www.uuid.uuid], isNotNull);
      expect(matches[login.uuid.uuid], isNotNull);
      expect(matches[other.uuid.uuid], isNull);

      // The editor normalises what the user types
      final domain = registrableDomainOf('https://www.bank.com/signin')!;
      expect(domain, 'bank.com');
      _apply(file, VaultSettings.read(file).copyWith(matchedUrlAccuracyOverrides: {domain: MatchAccuracy.Hostname}));

      matches = compute();
      expect(matches[www.uuid.uuid], isNotNull);
      expect(matches[login.uuid.uuid], isNull);

      _apply(file, VaultSettings.read(file).copyWith(matchedUrlAccuracyOverrides: {}));
      expect(compute()[login.uuid.uuid], isNotNull);
    });
  });
}
