import 'dart:io';
import 'dart:ui' show Locale;

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/model/password_generator_profile.dart';
import 'package:keevault/storage/vault_storage.dart';
import 'package:keevault/vault_settings/synced_setting.dart';
import 'package:keevault/vault_settings/vault_generator_presets.dart';
import 'package:keevault/vault_settings/vault_settings.dart';

// SyncedSetting, the generator presets stored in the vault (with the Kee Vault 1 copy), and the rule that saving a
// vault writes no settings. Run with: flutter test test/synced_settings_test.dart

final _t0 = DateTime.utc(2025, 1, 2, 3, 4, 5);
final _t1 = DateTime.utc(2025, 3, 4, 5, 6, 7);
final _t2 = DateTime.utc(2025, 5, 6, 7, 8, 9);
final _t3 = DateTime.utc(2025, 7, 8, 9, 10, 11);

final _credentials = Credentials(ProtectedValue.fromString('test'));

class _NoStorage implements VaultStorage {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A KDBX 4.1 vault, so that custom data keeps its modification time, with a Kee configuration stored at [_t0]
KdbxFile _newFile({bool withConfig = true}) => withClock(Clock.fixed(_t0), () {
  final file = KdbxFormat().create(_credentials, 'test', header: KdbxHeader.createV4());
  file.body.meta.historyMaxSize.set(1024 * 1024);
  if (withConfig) {
    file.body.meta.keeVaultSettings = KeeVaultEmbeddedConfig(
      randomId: 'vault-id',
      addon: {
        'prefs': {'base': true},
        'version': 1,
      },
    );
  }
  return file;
});

Future<KdbxFile> _reload(KdbxFile file) async => KdbxFormat().read(await file.save(), _credentials);

/// Two devices that have the same saved vault
Future<(KdbxFile, KdbxFile)> _twoDevices() async {
  final bytes = await _newFile().save();
  return (await KdbxFormat().read(bytes, _credentials), await KdbxFormat().read(bytes, _credentials));
}

/// What saving does to the vault (see [LocalVaultRepository.beforeSave]), at [at], then a save and read
Future<KdbxFile> _save(KdbxFile file, DateTime at) async {
  final repo = LocalVaultRepository(QuickUnlocker(), storage: _NoStorage());
  await withClock(Clock.fixed(at), () => repo.beforeSave(file, (f) async => f));
  return _reload(file);
}

void _addEntry(KdbxFile file, DateTime at, String title) => withClock(Clock.fixed(at), () {
  final entry = KdbxEntry.create(file, file.body.rootGroup)..setString(KdbxKeyCommon.TITLE, PlainValue(title));
  file.body.rootGroup.addEntry(entry);
});

PasswordGeneratorProfileSettings _presets(String defaultName, {List<String> disabled = const []}) =>
    PasswordGeneratorProfileSettings(
      [
        PasswordGeneratorProfile(
          name: 'mine',
          title: 'mine',
          length: 22,
          upper: true,
          lower: true,
          digits: true,
          special: false,
          brackets: false,
          high: false,
          ambiguous: false,
          include: '',
        ),
      ],
      disabled,
      defaultName,
    );

/// Sets what Kee Vault 1 would store in `KeeVault.Config`, at [at], keeping the rest of the configuration
void _writeLegacyPresets(KdbxFile file, PasswordGeneratorProfileSettings presets, DateTime at) =>
    withClock(Clock.fixed(at), () {
      final config = file.body.meta.keeVaultSettings;
      file.body.meta.keeVaultSettings = config.copyWith(
        vault: {
          'prefs': {'generatorPresets': presets.toMap()},
          'updatedAt': {'generatorPresets': at.millisecondsSinceEpoch},
        },
      );
    });

Future<void> main() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  await CurrentStrings.load(const Locale('en'));

  test('SyncedSetting is plain Dart that can run on the web: no dart:io, no Flutter', () {
    final imports = File('lib/vault_settings/synced_setting.dart')
        .readAsLinesSync()
        .where((l) => l.startsWith('import ') || l.startsWith('export '));
    expect(imports, isNotEmpty);
    for (final line in imports) {
      expect(line, isNot(contains('dart:io')));
      expect(line, isNot(contains('package:flutter')));
    }
  });

  group('SyncedSetting', () {
    final setting = SyncedSetting<int>(
      key: 'Test.Number',
      defaultValue: 5,
      encode: (value) => '$value',
      decode: int.tryParse,
    );

    test('unknown, missing and invalid values read as the default', () {
      final file = _newFile();
      expect(setting.read(file), 5);
      expect(setting.isStored(file), isFalse);
      expect(setting.lastModified(file), isNull);
      file.body.meta.customData['Test.Number'] = (value: 'many', lastModified: _t0);
      expect(setting.read(file), 5);
      expect(setting.isStored(file), isTrue);
      file.body.meta.customData['Test.Number'] = (value: '7', lastModified: _t0);
      expect(setting.read(file), 7);
      expect(setting.lastModified(file), _t0);
    });

    test('a decoder that throws reads as the default', () {
      final throwing = SyncedSetting<int>(
        key: 'Test.Number',
        defaultValue: 5,
        encode: (value) => '$value',
        decode: (stored) => throw FormatException(stored),
      );
      final file = _newFile();
      file.body.meta.customData['Test.Number'] = (value: '7', lastModified: _t0);
      expect(throwing.read(file), 5);
    });

    test('writing an unchanged value is a no-op: no key, no new modification time, no SettingsChanged', () {
      final file = _newFile();
      final settingsChanged = file.body.meta.settingsChanged.get();
      expect(withClock(Clock.fixed(_t1), () => setting.write(file, 5)), isFalse, reason: 'the default is not written');
      expect(setting.isStored(file), isFalse);
      expect(withClock(Clock.fixed(_t1), () => setting.write(file, 9)), isTrue);
      expect(file.body.meta.customData['Test.Number'], (value: '9', lastModified: _t1));
      expect(file.body.meta.settingsChanged.get(), _t1);
      expect(withClock(Clock.fixed(_t2), () => setting.write(file, 9)), isFalse);
      expect(file.body.meta.customData['Test.Number'], (value: '9', lastModified: _t1));
      expect(file.body.meta.settingsChanged.get(), _t1);
      expect(settingsChanged, _t0);
    });

    test('a write can be stamped with a time of its own', () {
      final file = _newFile();
      withClock(Clock.fixed(_t1), () => setting.write(file, 9, at: _t3));
      expect(setting.lastModified(file), _t3);
    });

    test('the later change wins when two devices change it, and an unchanged one does not undo it', () async {
      final (a, b) = await _twoDevices();
      withClock(Clock.fixed(_t1), () => setting.write(a, 1));
      withClock(Clock.fixed(_t2), () => setting.write(b, 2));
      // A device that sets the value it already has (here C, as A's copy) leaves no trace
      withClock(Clock.fixed(_t3), () => setting.write(a, 1));

      final aReloaded = await _reload(a);
      aReloaded.merge(await _reload(b));
      expect(setting.read(aReloaded), 2);
      final bReloaded = await _reload(b);
      bReloaded.merge(await _reload(a));
      expect(setting.read(bReloaded), 2);
    });
  });

  group('saving writes no settings', () {
    test('a vault saved twice with nothing changed keeps KeeVault.Config and SettingsChanged', () async {
      final file = _newFile();
      final config = file.body.meta.customData['KeeVault.Config'];
      final settingsChanged = file.body.meta.settingsChanged.get();
      expect(config?.lastModified, _t0);

      final first = await _save(file, _t1);
      final second = await _save(first, _t2);
      for (final saved in [file, first, second]) {
        expect(saved.body.meta.customData['KeeVault.Config']?.value, config?.value);
        expect(saved.body.meta.customData['KeeVault.Config']?.lastModified, _t0);
        expect(saved.body.meta.settingsChanged.get(), settingsChanged);
      }
      expect(second.body.meta.customData.containsKey(VaultGeneratorPresets.key), isFalse);
    });

    test('a vault without KeeVault.Config does not get one by being saved', () async {
      final saved = await _save(_newFile(withConfig: false), _t1);
      expect(saved.body.meta.customData.containsKey('KeeVault.Config'), isFalse);
    });

    test('the Kee extension\'s settings changed on A survive B saving an unrelated edit later, both ways', () async {
      final (a, b) = await _twoDevices();
      withClock(Clock.fixed(_t1), () {
        a.body.meta.keeVaultSettings = a.body.meta.keeVaultSettings.copyWith(
          addon: {
            'prefs': {'base': true, 'changedOnA': 'yes'},
            'version': 2,
          },
        );
      });
      _addEntry(b, _t2, 'unrelated');
      final bSaved = await _save(b, _t2);
      final aSaved = await _save(a, _t1);

      final intoA = await _reload(aSaved);
      intoA.merge(bSaved);
      final intoB = await _reload(bSaved);
      intoB.merge(aSaved);
      for (final merged in [intoA, intoB]) {
        expect(merged.body.meta.keeVaultSettings.addon, {
          'prefs': {'base': true, 'changedOnA': 'yes'},
          'version': 2,
        });
        expect(merged.body.rootGroup.entries.length, 1);
      }
    });

    test('a history limit changed on A survives B saving an unrelated edit later, both ways', () async {
      final (a, b) = await _twoDevices();
      withClock(Clock.fixed(_t1), () => VaultSettings.apply(a, VaultSettings.read(a).copyWith(historyMaxItems: 50)));
      _addEntry(b, _t2, 'unrelated');
      final bSaved = await _save(b, _t2);
      final aSaved = await _save(a, _t1);
      expect(aSaved.body.meta.historyMaxItems.get(), 50);

      final intoA = await _reload(aSaved);
      intoA.merge(bSaved);
      final intoB = await _reload(bSaved);
      intoB.merge(aSaved);
      expect(intoA.body.meta.historyMaxItems.get(), 50);
      expect(intoB.body.meta.historyMaxItems.get(), 50);
    });
  });

  group('generator presets in the vault', () {
    final mine = _presets('mine', disabled: ['Hex']);
    final other = _presets('Med');

    test('a vault with neither place has none', () {
      expect(VaultGeneratorPresets.effective(_newFile()), isNull);
      expect(VaultGeneratorPresets.effective(_newFile(withConfig: false)), isNull);
    });

    test('the new key alone, and the Kee Vault 1 place alone, are read', () {
      final withKey = _newFile();
      withClock(Clock.fixed(_t1), () => VaultGeneratorPresets.setting.write(withKey, mine));
      expect(VaultGeneratorPresets.effective(withKey), (settings: mine, updatedAt: _t1));

      final legacy = _newFile();
      _writeLegacyPresets(legacy, other, _t2);
      expect(VaultGeneratorPresets.effective(legacy), (settings: other, updatedAt: _t2));
    });

    test('the newer of the two places wins, whichever it is', () {
      final newKeyNewer = _newFile();
      _writeLegacyPresets(newKeyNewer, other, _t1);
      withClock(Clock.fixed(_t2), () => VaultGeneratorPresets.setting.write(newKeyNewer, mine));
      expect(VaultGeneratorPresets.effective(newKeyNewer)?.settings, mine);

      // A change made in Kee Vault 1 afterwards
      final legacyNewer = _newFile();
      withClock(Clock.fixed(_t1), () => VaultGeneratorPresets.setting.write(legacyNewer, mine));
      _writeLegacyPresets(legacyNewer, other, _t2);
      expect(VaultGeneratorPresets.effective(legacyNewer), (settings: other, updatedAt: _t2));
    });

    test('a corrupt copy never hides the other one, and reading writes nothing', () {
      final file = _newFile();
      withClock(Clock.fixed(_t1), () => VaultGeneratorPresets.setting.write(file, mine));
      withClock(Clock.fixed(_t0), () {
        file.body.meta.keeVaultSettings = file.body.meta.keeVaultSettings.copyWith(
          vault: {
            'prefs': {'generatorPresets': 'garbage'},
            'updatedAt': {'generatorPresets': _t3.millisecondsSinceEpoch},
          },
        );
      });
      final settingsChanged = file.body.meta.settingsChanged.get();
      expect(VaultGeneratorPresets.effective(file)?.settings, mine);

      file.body.meta.customData[VaultGeneratorPresets.key] = (value: '{not json', lastModified: _t2);
      expect(VaultGeneratorPresets.effective(file), isNull);
      expect(file.body.meta.settingsChanged.get(), settingsChanged);
    });

    test('writing stores both places, keeps the rest of KeeVault.Config, and survives a save', () async {
      final file = _newFile();
      withClock(Clock.fixed(_t0), () {
        file.body.meta.keeVaultSettings = file.body.meta.keeVaultSettings.copyWith(
          vault: {
            'prefs': {'keepMe': 1},
            'updatedAt': {'keepMeToo': 2},
            'sibling': 'x',
          },
          extraMembers: {'future': 'member'},
        );
      });

      expect(withClock(Clock.fixed(_t1), () => VaultGeneratorPresets.write(file, mine)), isTrue);
      final saved = await _reload(file);
      for (final f in [file, saved]) {
        expect(VaultGeneratorPresets.setting.read(f), mine);
        expect(VaultGeneratorPresets.setting.lastModified(f), _t1);
        final config = f.body.meta.keeVaultSettings;
        expect(config.randomId, 'vault-id');
        expect(config.addon, {
          'prefs': {'base': true},
          'version': 1,
        });
        expect(config.extraMembers, {'future': 'member'});
        expect(config.vault?['sibling'], 'x');
        expect(config.vault?['prefs']['keepMe'], 1);
        expect(config.vault?['updatedAt']['keepMeToo'], 2);
        expect(config.vault?['prefs']['generatorPresets'], mine.toMap());
        expect(config.vault?['updatedAt']['generatorPresets'], _t1.millisecondsSinceEpoch);
      }
      expect(VaultGeneratorPresets.effective(saved)?.settings, mine);
    });

    test('writing the presets the vault already has changes nothing', () {
      final file = _newFile();
      expect(withClock(Clock.fixed(_t1), () => VaultGeneratorPresets.write(file, mine)), isTrue);
      final config = file.body.meta.customData['KeeVault.Config'];
      final own = file.body.meta.customData[VaultGeneratorPresets.key];
      final settingsChanged = file.body.meta.settingsChanged.get();
      expect(withClock(Clock.fixed(_t2), () => VaultGeneratorPresets.write(file, mine)), isFalse);
      expect(file.body.meta.customData['KeeVault.Config'], config);
      expect(file.body.meta.customData[VaultGeneratorPresets.key], own);
      expect(file.body.meta.settingsChanged.get(), settingsChanged);
    });

    test('writing over a Kee Vault 1 change that is the same as the new key still wins', () {
      final file = _newFile();
      withClock(Clock.fixed(_t1), () => VaultGeneratorPresets.setting.write(file, mine));
      _writeLegacyPresets(file, other, _t2);
      // The user changes back to what the new key still holds
      expect(withClock(Clock.fixed(_t3), () => VaultGeneratorPresets.write(file, mine)), isTrue);
      expect(VaultGeneratorPresets.effective(file)?.settings, mine);
    });

    test('an edit made on a device whose clock is behind the vault\'s presets is not ignored', () {
      final file = _newFile();
      _writeLegacyPresets(file, other, _t3);
      expect(withClock(Clock.fixed(_t1), () => VaultGeneratorPresets.write(file, mine)), isTrue);
      final effective = VaultGeneratorPresets.effective(file)!;
      expect(effective.settings, mine);
      expect(effective.updatedAt.isAfter(_t3), isTrue);
    });

    test('writing makes a Kee configuration when there is none, once', () {
      final file = _newFile(withConfig: false);
      expect(withClock(Clock.fixed(_t1), () => VaultGeneratorPresets.write(file, mine)), isTrue);
      final id = file.body.meta.keeVaultSettings.randomId;
      expect(id, isNotEmpty);
      withClock(Clock.fixed(_t2), () => VaultGeneratorPresets.write(file, _presets('Med')));
      expect(file.body.meta.keeVaultSettings.randomId, id);
    });

    test('two devices that edit the presets: the later edit wins after a merge, both ways', () async {
      final (a, b) = await _twoDevices();
      withClock(Clock.fixed(_t1), () => VaultGeneratorPresets.write(a, mine));
      withClock(Clock.fixed(_t2), () => VaultGeneratorPresets.write(b, other));
      final aSaved = await _reload(a);
      final bSaved = await _reload(b);

      final intoA = await _reload(aSaved);
      intoA.merge(bSaved);
      final intoB = await _reload(bSaved);
      intoB.merge(aSaved);
      expect(VaultGeneratorPresets.effective(intoA)?.settings, other);
      expect(VaultGeneratorPresets.effective(intoB)?.settings, other);
    });

    test('a device that merged presets but did not import them does not push its stale ones back on save', () async {
      final (a, b) = await _twoDevices();
      // B once had presets of its own (its cache is stale now), A changed them later
      withClock(Clock.fixed(_t1), () => VaultGeneratorPresets.write(b, other));
      final bBytes = await b.save();
      final a2 = await KdbxFormat().read(bBytes, _credentials);
      withClock(Clock.fixed(_t2), () => VaultGeneratorPresets.write(a2, mine));

      final bReloaded = await KdbxFormat().read(bBytes, _credentials);
      bReloaded.merge(await _reload(a2));
      // B saves something unrelated later without ever importing A's presets into its cache
      _addEntry(bReloaded, _t3, 'unrelated');
      final bSaved = await _save(bReloaded, _t3);
      expect(VaultGeneratorPresets.effective(bSaved), (settings: mine, updatedAt: _t2));

      final aSaved = await _reload(a2);
      aSaved.merge(bSaved);
      expect(VaultGeneratorPresets.effective(aSaved)?.settings, mine);
      expect(a.body.meta.customData.containsKey(VaultGeneratorPresets.key), isFalse);
    });
  });
}
