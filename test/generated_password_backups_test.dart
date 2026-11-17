import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_autofill_service/flutter_autofill_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:kdbx/src/kdbx_object.dart' show KdbxObjectInternal;
import 'package:keevault/autofill_matching.dart';
import 'package:keevault/generated_password_backups.dart';
import 'package:keevault/vault_settings/vault_settings.dart';
import 'package:public_suffix/public_suffix.dart';

// GeneratedPasswordBackups: the setting stored in the vault, and the hidden backup entries of generated passwords
// (KeePassRPC's AddPasswordBackupLogin). Run with: flutter test test/generated_password_backups_test.dart

final _t0 = DateTime.utc(2025, 1, 2, 3, 4, 5);
final _t1 = DateTime.utc(2025, 3, 4, 5, 6, 7);
final _t2 = DateTime.utc(2025, 5, 6, 7, 8, 9);

final _credentials = Credentials(ProtectedValue.fromString('test'));

KdbxFile _newFile() => withClock(Clock.fixed(_t0), () {
  // KDBX 4.1, so that custom data keeps its modification time, as in the vaults Kee Vault makes
  final file = KdbxFormat().create(_credentials, 'test', header: KdbxHeader.createV4());
  // In range for the vault settings screen, so that applying settings writes only what the test changes
  file.body.meta.historyMaxSize.set(1024 * 1024);
  return file;
});

Future<KdbxFile> _reload(KdbxFile file) async => KdbxFormat().read(await file.save(), _credentials);

KdbxEntry _add(KdbxFile file, {String password = 'pw-1', String url = '', GeneratedPasswordSource? source}) =>
    GeneratedPasswordBackups.add(
      file,
      password: password,
      url: url,
      source: source ?? GeneratedPasswordSource.generator,
    )!;

Future<void> main() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  DefaultSuffixRules.initFromString(await rootBundle.loadString('assets/public_suffix_list.dat'));

  test('is plain Dart that can run on the web: no dart:io, no Flutter', () {
    final imports = File('lib/generated_password_backups.dart')
        .readAsLinesSync()
        .where((l) => l.startsWith('import ') || l.startsWith('export '));
    expect(imports, isNotEmpty);
    for (final line in imports) {
      expect(line, isNot(contains('dart:io')));
      expect(line, isNot(contains('dart:isolate')));
      expect(line, isNot(contains('package:flutter')));
    }
  });

  test('KeePassRPC\'s backup group uuid', () {
    expect(GeneratedPasswordBackups.keePassRpcGroupUuid.toBytes(), [
      0xea,
      0x9f,
      0xf2,
      0xed,
      0x05,
      0x12,
      0x47,
      0x47,
      0xb6,
      0x3e,
      0xaf,
      0xa5,
      0x15,
      0xa3,
      0x04,
      0x30,
    ]);
  });

  group('setting', () {
    test('is off in a new vault, and anything but true reads as off', () {
      final file = _newFile();
      expect(GeneratedPasswordBackups.isEnabled(file), isFalse);
      for (final value in ['false', 'True', '1', 'yes', '']) {
        file.body.meta.customData[GeneratedPasswordBackups.settingKey] = (value: value, lastModified: _t0);
        expect(GeneratedPasswordBackups.isEnabled(file), isFalse, reason: value);
      }
      file.body.meta.customData[GeneratedPasswordBackups.settingKey] = (value: 'true', lastModified: _t0);
      expect(GeneratedPasswordBackups.isEnabled(file), isTrue);
    });

    test('setEnabled writes its own key with a modification time and bumps SettingsChanged', () {
      final file = _newFile();
      final keeVaultConfigBefore = file.body.meta.customData['KeeVault.Config'];
      expect(withClock(Clock.fixed(_t1), () => GeneratedPasswordBackups.setEnabled(file, true)), isTrue);
      final item = file.body.meta.customData[GeneratedPasswordBackups.settingKey]!;
      expect(item.value, 'true');
      expect(item.lastModified, _t1);
      expect(file.body.meta.settingsChanged.get(), _t1);
      expect(file.body.meta.customData['KeeVault.Config'], keeVaultConfigBefore);

      expect(withClock(Clock.fixed(_t2), () => GeneratedPasswordBackups.setEnabled(file, true)), isFalse);
      expect(file.body.meta.settingsChanged.get(), _t1, reason: 'no change, nothing written');

      expect(withClock(Clock.fixed(_t2), () => GeneratedPasswordBackups.setEnabled(file, false)), isTrue);
      expect(file.body.meta.customData[GeneratedPasswordBackups.settingKey]!.value, 'false');
      expect(GeneratedPasswordBackups.isEnabled(file), isFalse);
    });

    test('a missing value is not written to turn it off', () {
      final file = _newFile();
      expect(GeneratedPasswordBackups.setEnabled(file, false), isFalse);
      expect(file.body.meta.customData[GeneratedPasswordBackups.settingKey], isNull);
    });

    test('survives a save and read', () async {
      final file = _newFile();
      GeneratedPasswordBackups.setEnabled(file, true);
      expect(GeneratedPasswordBackups.isEnabled(await _reload(file)), isTrue);
    });

    test('a later change to KeeVault.Config on another device does not undo it when they merge', () async {
      final bytes = await _newFile().save();
      final a = await KdbxFormat().read(bytes, _credentials);
      final b = await KdbxFormat().read(bytes, _credentials);
      withClock(Clock.fixed(_t1), () => GeneratedPasswordBackups.setEnabled(a, true));
      // KeeVault.Config is merged as a whole, so a later change of any member of it on B (the Kee extension's settings,
      // say) makes B's copy of the whole value newer than A's
      withClock(Clock.fixed(_t2), () {
        final config = b.body.meta.keeVaultSettings;
        b.body.meta.keeVaultSettings = config.copyWith(
          addon: {
            'prefs': {'changed': 'on B'},
            'version': 1,
          },
        );
      });

      final aReloaded = await _reload(a);
      final bReloaded = await _reload(b);
      bReloaded.merge(aReloaded);
      expect(GeneratedPasswordBackups.isEnabled(bReloaded), isTrue);
      aReloaded.merge(await _reload(b));
      expect(GeneratedPasswordBackups.isEnabled(aReloaded), isTrue);
    });

    test('the later change wins when two devices change it', () async {
      final bytes = await _newFile().save();
      final a = await KdbxFormat().read(bytes, _credentials);
      final b = await KdbxFormat().read(bytes, _credentials);
      withClock(Clock.fixed(_t1), () => GeneratedPasswordBackups.setEnabled(a, true));
      withClock(Clock.fixed(_t1), () => GeneratedPasswordBackups.setEnabled(b, true));
      withClock(Clock.fixed(_t2), () => GeneratedPasswordBackups.setEnabled(b, false));
      final aReloaded = await _reload(a);
      aReloaded.merge(await _reload(b));
      expect(GeneratedPasswordBackups.isEnabled(aReloaded), isFalse);
    });

    test('is read and written by VaultSettings', () {
      final file = _newFile();
      final initial = VaultSettings.read(file);
      expect(initial.backupGeneratedPasswords, isFalse);
      final changes = VaultSettings.apply(file, initial.copyWith(backupGeneratedPasswords: true));
      expect(changes.fields, {VaultSettingsField.backupGeneratedPasswords});
      expect(GeneratedPasswordBackups.isEnabled(file), isTrue);
      expect(VaultSettings.read(file).backupGeneratedPasswords, isTrue);
    });
  });

  group('backup entry', () {
    test('has the password (protected), a title with the time, the url and the notes, and nothing else', () {
      final file = _newFile();
      final local = DateTime(2026, 11, 17, 20, 4, 9);
      final entry = withClock(
        Clock.fixed(local),
        () => _add(file, password: 'S3cret!', url: 'https://a.example.com/signup', source: GeneratedPasswordSource.kee),
      );

      expect(entry.getString(KdbxKeyCommon.PASSWORD), isA<ProtectedValue>());
      expect(entry.getString(KdbxKeyCommon.PASSWORD)!.getText(), 'S3cret!');
      expect(entry.getString(KdbxKeyCommon.TITLE)!.getText(), 'Generated password at 2026-11-17 20:04:09');
      expect(entry.getString(KdbxKeyCommon.URL)!.getText(), 'https://a.example.com/signup');
      expect(
        entry.getString(KdbxKeyCommon.NOTES)!.getText(),
        GeneratedPasswordBackups.notesFor(GeneratedPasswordSource.kee),
      );
      expect(entry.getString(KdbxKeyCommon.USER_NAME)?.getText() ?? '', '');
      expect(entry.parent.name.get(), 'Generated password backups');
    });

    test('from the generator has no url and its own notes', () {
      final file = _newFile();
      final entry = _add(file);
      expect(entry.getString(KdbxKeyCommon.URL)?.getText() ?? '', '');
      expect(
        entry.getString(KdbxKeyCommon.NOTES)!.getText(),
        GeneratedPasswordBackups.notesFor(GeneratedPasswordSource.generator),
      );
      expect(
        GeneratedPasswordBackups.notesFor(GeneratedPasswordSource.generator),
        isNot(GeneratedPasswordBackups.notesFor(GeneratedPasswordSource.kee)),
      );
    });

    test('is hidden from Kee, with a Hostname URL matcher, as KeePassRPC makes it', () async {
      final file = _newFile();
      _add(file, url: 'https://a.example.com/');
      final entry = (await _reload(file)).body.rootGroup.getAllEntries().values.single;
      final matchers = entry.browserSettings.matcherConfigs;
      expect(matchers.map((m) => m.matcherType), [EntryMatcherType.Url, EntryMatcherType.Hide]);
      expect(matchers.first.urlMatchMethod, MatchAccuracy.Hostname);
    });

    test('is never offered by autofill, even on its own site', () {
      final file = _newFile();
      final backup = _add(file, url: 'https://a.example.com/');
      final visible = KdbxEntry.create(file, file.body.rootGroup)
        ..setString(KdbxKeyCommon.URL, PlainValue('https://a.example.com/'));
      file.body.rootGroup.addEntry(visible);

      final target = AutofillTarget.fromMetadata(
        AutofillMetadata(
          appId: 'com.android.chrome',
          appIdSource: AppIdSource.component,
          appIsBrowser: true,
          webDomains: {AutofillWebDomain(scheme: 'https', domain: 'a.example.com', dalVerified: true, focused: true)},
          isWebOrigin: true,
          saveInfo: null,
        ),
        ownPackageName: 'com.keevault.keevault',
      );
      final matches = AutofillMatches.compute(target, [backup, visible], file);
      expect(matches[backup.uuid.uuid], isNull);
      expect(matches[visible.uuid.uuid], isNotNull);
    });

    test('an empty password stores nothing and makes no group', () {
      final file = _newFile();
      expect(
        GeneratedPasswordBackups.add(
          file,
          password: '',
          url: 'https://a.example/',
          source: GeneratedPasswordSource.kee,
        ),
        isNull,
      );
      expect(GeneratedPasswordBackups.findGroup(file), isNull);
      expect(file.body.rootGroup.getAllEntries(), isEmpty);
    });

    test('does not log or show the password in toString', () {
      final file = _newFile();
      final entry = _add(file, password: 'SECRET-TOSTRING-1');
      expect(entry.toString(), isNot(contains('SECRET-TOSTRING-1')));
    });
  });

  group('group', () {
    test('is made once below the root group with a random uuid, then reused', () {
      final file = _newFile();
      final first = _add(file, password: 'a');
      final second = _add(file, password: 'b');
      final group = first.parent;
      expect(second.parent, same(group));
      expect(group.parent, same(file.body.rootGroup));
      expect(group.uuid, isNot(GeneratedPasswordBackups.keePassRpcGroupUuid));
      expect(group.entries.length, 2);
      expect(
        file.body.rootGroup.groups.values.where((g) => g.name.get() == 'Generated password backups'),
        hasLength(1),
      );
    });

    test('is found again after a save and read', () async {
      final file = _newFile();
      final groupUuid = _add(file).parent.uuid;
      final reloaded = await _reload(file);
      expect(_add(reloaded, password: 'two').parent.uuid, groupUuid);
    });

    test('KeePassRPC\'s group is used wherever it is and whatever it is called', () {
      final file = _newFile();
      final kee = file.createGroup(parent: file.body.rootGroup, name: 'Kee');
      final keePassRpc = file.createGroup(parent: kee, name: 'Kee Generated Password Backups')
        ..forceSetUuid(GeneratedPasswordBackups.keePassRpcGroupUuid);
      file.createGroup(parent: file.body.rootGroup, name: 'Generated password backups');
      expect(_add(file).parent, same(keePassRpc));
      expect(keePassRpc.name.get(), 'Kee Generated Password Backups');
    });

    test('a group with the name below the root group comes before one elsewhere', () {
      final file = _newFile();
      final other = file.createGroup(parent: file.body.rootGroup, name: 'Other');
      file.createGroup(parent: other, name: 'Generated password backups');
      final atRoot = file.createGroup(parent: file.body.rootGroup, name: 'Generated password backups');
      expect(_add(file).parent, same(atRoot));
    });

    test('a group with the name that the user moved elsewhere is still used', () {
      final file = _newFile();
      final other = file.createGroup(parent: file.body.rootGroup, name: 'Other');
      final moved = file.createGroup(parent: other, name: 'Generated password backups');
      expect(_add(file).parent, same(moved));
    });

    test('a group in the bin is not used: a new one is made', () {
      final file = _newFile();
      final old = _add(file).parent;
      file.deleteGroup(old);
      expect(file.recycleBin!.groups.values, contains(old));
      final binnedKeePassRpc = file.createGroup(parent: file.recycleBin!, name: 'Kee Generated Password Backups')
        ..forceSetUuid(GeneratedPasswordBackups.keePassRpcGroupUuid);

      final fresh = _add(file, password: 'after delete').parent;
      expect(fresh, isNot(same(old)));
      expect(fresh, isNot(same(binnedKeePassRpc)));
      expect(fresh.parent, same(file.body.rootGroup));
      expect(old.entries.length, 1);
    });

    test('a group deleted permanently is replaced by one with a new uuid', () {
      final file = _newFile();
      file.body.meta.recycleBinEnabled.set(false);
      final old = _add(file).parent;
      file.deleteGroup(old, true);
      final fresh = _add(file, password: 'after delete').parent;
      expect(fresh.uuid, isNot(old.uuid));
    });

    test('backups made on two devices both arrive after a merge', () async {
      final bytes = await _newFile().save();
      final a = await KdbxFormat().read(bytes, _credentials);
      final b = await KdbxFormat().read(bytes, _credentials);
      _add(a, password: 'from a');
      final aReloaded = await _reload(a);
      final b2 = await _reload(b);
      b2.merge(aReloaded);
      _add(b2, password: 'from b');
      final passwords = [
        for (final e in b2.body.rootGroup.getAllEntries().values) e.getString(KdbxKeyCommon.PASSWORD)!.getText(),
      ];
      expect(passwords, unorderedEquals(['from a', 'from b']));
      expect(b2.body.rootGroup.groups.values.where((g) => g.name.get() == 'Generated password backups'), hasLength(1));
    });
  });
}
