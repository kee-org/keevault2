import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/generator_profiles_cubit.dart';
import 'package:keevault/model/password_generator_profile.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/kprpc/app/vault_port_adapter.dart';
import 'package:keevault/kprpc/jsonrpc/dispatcher.dart';
import 'package:keevault/kprpc/service/kdbx_to_dto.dart';
import 'package:keevault/kprpc/service/vault_port.dart';
import 'package:keevault/kprpc/service/write_queue.dart';

import 'kprpc_app_test_support.dart';

// The port adapter: the identity (stored once, through the queue), the addon settings cache, the password profiles, the
// editor and the writes.

void main() {
  late AppTestHarness h;
  late RecordingUiDelegate ui;
  late bool connected;
  late int focusRequests;
  VaultCubitKprpcPort? port;

  setUp(() async {
    h = await AppTestHarness.create();
    ui = RecordingUiDelegate();
    connected = false;
    focusRequests = 0;
    port = null;
  });

  tearDown(() {
    port?.dispose();
    h.dispose();
  });

  VaultCubitKprpcPort makePort() => port = VaultCubitKprpcPort(
    vaultCubit: h.vault,
    accountCubit: h.account,
    entryCubit: h.entry,
    generatorProfilesCubit: h.generator,
    delegate: ui,
    loadAppVersion: () async => '1.2.3',
    platform: 'testos',
    extensionConnected: () => connected,
    onFocusRequired: () => focusRequests++,
  );

  group('identity', () {
    test('it is not stored in the vault until an extension is connected', () async {
      final file = h.newFile();
      makePort();
      h.load(file);
      await settle();

      expect(port!.identity.fileName, startsWith('keevault:'));
      await settle();
      expect(h.storage.writes, 0);
      expect(file.isDirty, isFalse);
      expect(h.vault.hasUnsavedChanges, isFalse);
    });

    test('it is stored once, through the queue, the first time it is read while an extension is connected', () async {
      final file = h.newFile();
      makePort();
      h.load(file);
      await settle();

      connected = true;
      final fileName = port!.identity.fileName;
      await waitUntil(() => h.storage.writes == 1, what: 'the stored identity');
      expect(port!.identity.fileName, fileName, reason: 'the id does not change once it is handed out');
      port!.identity;
      await settle();
      expect(h.storage.writes, 1, reason: 'reading it again does not store it again');

      final saved = await h.savedFile();
      expect(saved.body.meta.keeVaultSettings.randomId, fileName.substring('keevault:'.length));
      expect(file.isDirty, isFalse);
      expect(h.vault.hasUnsavedChanges, isFalse);
    });

    test('an id already stored in the vault is used and not written again', () async {
      final file = h.newFile();
      file.body.meta.keeVaultSettings = KeeVaultEmbeddedConfig(randomId: 'stored-id-123');
      file.onSaved();
      makePort();
      h.load(file);
      connected = true;

      expect(port!.identity.fileName, 'keevault:stored-id-123');
      await settle();
      expect(h.storage.writes, 0);
    });

    test('the id stays the same while the vault is locked', () async {
      final file = h.newFile();
      makePort();
      h.load(file);
      final fileName = port!.identity.fileName;

      h.vault.setState(VaultLocalFileCredentialsRequired('locked', false));
      await settle();
      expect(port!.openFile, isNull);
      expect(port!.identity.fileName, fileName);
    });

    test('the name is the database name, else the root group name, else the app default', () async {
      final file = h.newFile();
      makePort();
      h.load(file);
      expect(port!.identity.name, 'Test vault');

      file.body.meta.databaseName.set('Renamed');
      expect(port!.identity.name, 'Renamed');

      file.body.meta.databaseName.set('   ');
      file.body.rootGroup.name.set('Group name');
      expect(port!.identity.name, 'Group name');

      file.body.rootGroup.name.set('');
      expect(port!.identity.name, 'My Kee Vault');
    });
  });

  group('addon settings', () {
    test('they are read while the vault is open and kept while it is locked', () async {
      final file = h.newFile();
      file.body.meta.keeVaultSettings = KeeVaultEmbeddedConfig(
        addon: {
          'prefs': {'autofill': true},
          'version': 3,
        },
      );
      file.onSaved();
      makePort();
      h.load(file);
      await settle();
      expect(port!.addonSettings, {
        'prefs': {'autofill': true},
        'version': 3,
      });

      h.vault.setState(VaultLocalFileCredentialsRequired('locked', false));
      await settle();
      expect(port!.addonSettings, {
        'prefs': {'autofill': true},
        'version': 3,
      }, reason: 'the extension must not see defaults after a lock');
    });

    test('they are unknown until the vault has been open, and known after a lock', () async {
      final file = h.newFile();
      file.body.meta.keeVaultSettings = KeeVaultEmbeddedConfig(addon: {'prefs': <String, dynamic>{}, 'version': 1});
      makePort();
      await settle();
      expect(port!.addonSettingsKnown, isFalse);
      expect(port!.addonSettings, isNull);

      h.load(file);
      await settle();
      // Nothing has read the settings while the vault was open: the port must still know them after the lock.
      h.vault.setState(VaultLocalFileCredentialsRequired('locked', false));
      await settle();
      expect(port!.addonSettingsKnown, isTrue);
      expect(port!.addonSettings, {'prefs': <String, dynamic>{}, 'version': 1});
    });

    test('an opened vault without addon settings is known, with null settings', () async {
      makePort();
      h.load(h.newFile());
      await settle();
      expect(port!.addonSettingsKnown, isTrue);
      expect(port!.addonSettings, isNull);
      h.vault.setState(VaultLocalFileCredentialsRequired('locked', false));
      await settle();
      expect(port!.addonSettingsKnown, isTrue);
    });

    test('the cache is cleared when the vault is signed out', () async {
      final file = h.newFile();
      file.body.meta.keeVaultSettings = KeeVaultEmbeddedConfig(addon: {'prefs': <String, dynamic>{}, 'version': 1});
      makePort();
      h.load(file);
      expect(port!.addonSettings, isNotNull);

      h.vault.setState(VaultInitial());
      await settle();
      expect(port!.addonSettings, isNull);
      expect(port!.addonSettingsKnown, isFalse);
    });

    test('the cache is cleared when a different account is signed in', () async {
      h.account.setStateForTest(AccountChosen(signedInUser('token-a')));
      makePort();
      await settle();
      final file = h.newFile();
      file.body.meta.keeVaultSettings = KeeVaultEmbeddedConfig(
        addon: {
          'prefs': {'x': 1},
          'version': 1,
        },
      );
      h.load(file);
      expect(port!.addonSettings, isNotNull);
      h.vault.setState(VaultLocalFileCredentialsRequired('locked', false));
      await settle();

      h.account.setStateForTest(AccountChosen(signedInUser('token-b')));
      await settle();
      expect(port!.addonSettings, isNull);
      expect(port!.addonSettingsKnown, isFalse);
    });
  });

  group('password profiles', () {
    test('the enabled profiles are listed, and an empty name generates with the default profile', () {
      makePort();
      expect(port!.passwordProfileNames, isNotEmpty);
      final password = port!.generatePassword('');
      expect(password, isNotNull);
      expect(password, isNotEmpty);
    });

    test('a named profile generates with that profile, and an unknown name gives nothing', () {
      makePort();
      final name = port!.passwordProfileNames.first;
      expect(port!.generatePassword(name), isNotEmpty);
      expect(port!.generatePassword('no-such-profile'), isNull);
    });

    test('built-in profiles are listed by display title, and both the title and the stable name generate', () {
      makePort();
      final names = port!.passwordProfileNames;
      expect(names, contains(builtinPasswordGeneratorProfiles.firstWhere((p) => p.name == 'VeryHigh').title));
      expect(names, isNot(contains('VeryHigh')));
      for (final profile
          in h.generator.state is GeneratorProfilesEnabled
              ? (h.generator.state as GeneratorProfilesEnabled).enabled
              : <PasswordGeneratorProfile>[]) {
        expect(port!.generatePassword(profile.title), isNotEmpty, reason: profile.title);
        expect(port!.generatePassword(profile.name), isNotEmpty, reason: profile.name);
      }
    });
  });

  group('built-in name clash check', () {
    test('built-in names and titles, ignoring case and whitespace, are rejected', () {
      expect(PasswordGeneratorProfile.clashesWithBuiltIn('VeryHigh'), isTrue);
      expect(PasswordGeneratorProfile.clashesWithBuiltIn(' veryhigh '), isTrue);
      for (final p in builtinPasswordGeneratorProfiles) {
        expect(PasswordGeneratorProfile.clashesWithBuiltIn(p.title), isTrue, reason: p.title);
        expect(PasswordGeneratorProfile.clashesWithBuiltIn(p.title.toUpperCase()), isTrue, reason: p.title);
      }
      expect(PasswordGeneratorProfile.clashesWithBuiltIn('My profile'), isFalse);
      expect(PasswordGeneratorProfile.clashesWithBuiltIn(''), isFalse);
    });

    test('the cubit will not add a profile with a built-in name', () async {
      h.generator.startDefiningNewProfile();
      h.generator.changeName('Very high security');
      await h.generator.addNewProfile();
      expect(h.generator.state, isA<GeneratorProfilesCreating>());
      expect((h.generator.state as GeneratorProfilesEnabled).profileSettings.user, isEmpty);
    });
  });

  group('UI actions', () {
    test('requestUnlock and focusApp reach the delegate and the web focus request', () {
      makePort();
      port!.requestUnlock();
      port!.focusApp();
      expect(ui.unlockRequests, 1);
      expect(ui.focusRequests, 1);
      expect(focusRequests, 2);
    });

    test('openEntry and openGroup hand the vault objects to the delegate, and ignore unknown uuids', () {
      final file = h.newFile();
      makePort();
      h.load(file);
      final entry = file.body.rootGroup.entries.values.single;

      port!.openEntry(kprpcUuidHex(entry.uuid));
      expect(ui.openedEntries.single.uuid, entry.uuid);

      port!.openGroup(kprpcUuidHex(file.body.rootGroup.uuid));
      expect(ui.openedGroups, hasLength(1));

      port!.openEntry('00000000000000000000000000000000');
      expect(ui.openedEntries, hasLength(1));
    });

    test('notifyEntryProblem reaches the delegate', () {
      makePort();
      port!.notifyEntryProblem('ABCDEF', KprpcEntryProblem.invalidRegex);
      expect(ui.problems, [('ABCDEF', KprpcEntryProblem.invalidRegex)]);
    });
  });

  group('writes', () {
    test('a change while the vault is locked is refused with the no-database message', () async {
      makePort();
      await expectLater(
        port!.applyChange<void>((_) {}),
        throwsA(isA<KprpcMethodException>().having((e) => e.message, 'message', kprpcNoDatabaseOpenMessage)),
      );
    });

    test('a change is applied to the open vault and saved', () async {
      final file = h.newFile();
      makePort();
      h.load(file);
      await settle();

      final result = await port!.applyChange<String>((f) {
        final added = KdbxEntry.create(f, f.body.rootGroup)..setString(KdbxKeyCommon.TITLE, PlainValue('Added'));
        f.body.rootGroup.addEntry(added);
        return 'done';
      });
      expect(result, 'done');

      final saved = await h.savedFile();
      final titles = saved.body.rootGroup.entries.values.map((e) => e.getString(KdbxKeyCommon.TITLE)!.getText());
      expect(titles, containsAll(['Example login', 'Added']));
      expect(file.isDirty, isFalse);
    });

    test('a change to the entry in a clean open editor reloads the editor', () async {
      final file = h.newFile();
      makePort();
      h.load(file);
      final entry = file.body.rootGroup.entries.values.single;
      h.entry.startEditing(entry);

      await port!.applyChange<void>(
        (f) => f.body.rootGroup.entries.values.single.setString(KdbxKeyCommon.TITLE, PlainValue('Renamed by Kee')),
        entryUuid: kprpcUuidHex(entry.uuid),
      );

      final state = h.entry.state as EntryLoaded;
      expect(state.entry.label, 'Renamed by Kee');
      expect(state.entry.isDirty, isFalse);
    });
  });
}
