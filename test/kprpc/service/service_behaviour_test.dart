import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logger/logger.dart';
import 'package:keevault/generated_password_backups.dart';
import 'package:keevault/kprpc/jsonrpc/dispatcher.dart';
import 'package:keevault/kprpc/service/kdbx_to_dto.dart';
import 'package:keevault/kprpc/service/kprpc_entry_configuration.dart';
import 'package:keevault/kprpc/service/kprpc_service.dart';
import 'package:keevault/kprpc/service/vault_port.dart';

import '../kprpc_fixtures.g.dart';
import '../matching/test_suffix_rules.dart';
import 'fake_vault_port.dart';

// Behaviour of KprpcService that the golden cases do not cover: the event-session wrapping, the locked vault, the
// feature errors, the refused DTO v1 methods, the password and editor methods, the one-time entry problem reports,
// and log redaction. Run with: flutter test test/kprpc/service/service_behaviour_test.dart

const _identity = KprpcDatabaseIdentity(fileName: 'keevault:test-vault', name: 'Test vault');
const _dtoV2 = ['KPRPC_FEATURE_DTO_V2'];
const _dtoV2WithIcons = ['KPRPC_FEATURE_DTO_V2', 'KPRPC_FEATURE_ICON_REFERENCES'];
const _basicLoginUuid = 'F4DCCB68837B2DB075B95CB2FC3B722B';
const _plainGroupUuid = '70984C155B026EA0011239137B3F54DE';

final List<String> _standardIcons = [for (var i = 0; i < 69; i++) 'STD$i'];

Future<KdbxFile> _freshMainVault() {
  final bytes = base64.decode(kprpcFixtureVaultsBase64['kprpc-main.kdbx']!);
  return KdbxFormat(null, null).read(bytes, Credentials(ProtectedValue.fromString(kprpcFixturePassword)));
}

/// One dispatcher with the service registered on it. Entry problems are reported once per service, so tests that need
/// the deduplication use the same dispatcher for every call.
class _Server {
  _Server(this.port, {KprpcUuidGenerator? uuid}) {
    service = KprpcService(
      port,
      standardIconsBase64: _standardIcons,
      suffixRules: kTestSuffixRules,
      uuidGenerator: uuid,
    );
    service.registerOn(dispatcher);
  }

  final FakeKprpcVaultPort port;
  late final KprpcService service;
  final KprpcDispatcher dispatcher = KprpcDispatcher();

  Future<String> send(
    String method,
    String params, {
    List<String> features = _dtoV2WithIcons,
    KprpcSessionKind session = KprpcSessionKind.websocket,
  }) async {
    final text = await dispatcher.handle(
      '{"id":1,"method":"$method","params":$params}',
      KprpcCallContext(features: features, sessionKind: session),
    );
    expect(text, isNotNull, reason: '$method was answered');
    return text!;
  }

  Future<Map<String, dynamic>> call(
    String method,
    String params, {
    List<String> features = _dtoV2WithIcons,
    KprpcSessionKind session = KprpcSessionKind.websocket,
  }) async {
    return jsonDecode(await send(method, params, features: features, session: session)) as Map<String, dynamic>;
  }
}

String _errorMessage(Map<String, dynamic> reply) {
  final error = reply['error'] as Map<String, dynamic>;
  final errors = error['errors'] as List<dynamic>;
  return (errors.single as Map<String, dynamic>)['message'] as String;
}

void main() {
  setUpAll(() => KdbxFormat.dartWebWorkaround = kIsWeb);

  group('event session (web)', () {
    test('AllDatabases is wrapped as {dbs, config} with the addon settings', () async {
      final server = _Server(
        FakeKprpcVaultPort(
          openFile: await _freshMainVault(),
          identity: _identity,
          addonSettings: {
            'prefs': {'theme': 'dark'},
            'version': 7,
          },
        ),
      );
      final text = await server.send('AllDatabases', '[false]', session: KprpcSessionKind.event);
      final reply = jsonDecode(text) as Map<String, dynamic>;
      expect(reply['jsonrpc'], '2.0');
      final result = reply['result'] as Map<String, dynamic>;
      expect(result.keys, unorderedEquals(['dbs', 'config']));
      expect(result['config'], {
        'settings': {'theme': 'dark'},
        'version': 7,
      });
      final dbs = result['dbs'] as List<dynamic>;
      expect(dbs, hasLength(1));
      expect((dbs.single as Map<String, dynamic>)['name'], 'Test vault');
      expect((dbs.single as Map<String, dynamic>)['fileName'], 'keevault:test-vault');
    });

    test('without addon settings the config is the defaults Kee Vault 1 sent: {} and -1', () async {
      final server = _Server(FakeKprpcVaultPort(openFile: await _freshMainVault(), identity: _identity));
      final reply = await server.call('AllDatabases', '[true]', session: KprpcSessionKind.event);
      expect((reply['result'] as Map<String, dynamic>)['config'], {'settings': {}, 'version': -1});
    });

    test('AllDatabasesAndIcons is wrapped the same way, with the icons of each database', () async {
      final server = _Server(FakeKprpcVaultPort(openFile: await _freshMainVault(), identity: _identity));
      final reply = await server.call('AllDatabasesAndIcons', '[false]', session: KprpcSessionKind.event);
      final result = reply['result'] as Map<String, dynamic>;
      expect(result.keys, unorderedEquals(['dbs', 'config']));
      final dbs = result['dbs'] as List<dynamic>;
      expect(dbs, hasLength(1));
      final element = dbs.single as Map<String, dynamic>;
      expect(element.keys, unorderedEquals(['database', 'icons']));
      expect((element['icons'] as Map<String, dynamic>)['databaseFilename'], 'keevault:test-vault');
    });

    test('a WebSocket session gets the bare arrays', () async {
      final server = _Server(
        FakeKprpcVaultPort(
          openFile: await _freshMainVault(),
          identity: _identity,
          addonSettings: {'prefs': <String, dynamic>{}, 'version': 1},
        ),
      );
      final dbs = await server.call('AllDatabases', '[false]');
      expect(dbs['result'], isA<List<dynamic>>());
      final both = await server.call('AllDatabasesAndIcons', '[false]');
      expect(both['result'], isA<List<dynamic>>());
    });
  });

  group('locked vault', () {
    test('the lists are empty, AllIcons and FindEntries are null, and FindEntries asks for the unlock', () async {
      final port = FakeKprpcVaultPort(openFile: null, identity: _identity);
      final server = _Server(port);

      expect((await server.call('AllDatabases', '[false]'))['result'], isEmpty);
      expect((await server.call('AllDatabasesAndIcons', '[false]'))['result'], isEmpty);
      final eventDbs = await server.call('AllDatabases', '[false]', session: KprpcSessionKind.event);
      expect(eventDbs['result'], {'dbs': <dynamic>[]}, reason: 'never opened: the settings are unknown, so no config');
      expect(await server.send('AllIcons', '["keevault:test-vault"]'), contains('"result":null'));

      expect(port.unlockRequests, 0, reason: 'listing and icons do not ask for an unlock');
      final find = await server.call('FindEntries', '[["https://app.example.com/"],false,"","","",""]');
      expect(find['result'], isNull);
      expect(port.unlockRequests, 1);
    });

    test('a vault never opened gives {dbs} with no config to AllDatabases and AllDatabasesAndIcons', () async {
      final server = _Server(FakeKprpcVaultPort(openFile: null, identity: _identity));
      for (final method in ['AllDatabases', 'AllDatabasesAndIcons']) {
        final reply = await server.call(method, '[false]', session: KprpcSessionKind.event);
        expect(reply.containsKey('error'), isFalse, reason: method);
        expect(reply['result'], {'dbs': <dynamic>[]}, reason: method);
      }
    });

    test('a vault opened earlier gives the settings it had when open', () async {
      final server = _Server(
        FakeKprpcVaultPort(
          openFile: null,
          identity: _identity,
          addonSettings: {
            'prefs': {'theme': 'dark'},
            'version': 7,
          },
          knownAddonSettings: true,
        ),
      );
      for (final method in ['AllDatabases', 'AllDatabasesAndIcons']) {
        final reply = await server.call(method, '[false]', session: KprpcSessionKind.event);
        expect(reply['result'], {
          'dbs': <dynamic>[],
          'config': {
            'settings': {'theme': 'dark'},
            'version': 7,
          },
        }, reason: method);
      }
    });

    test('a vault opened earlier with no addon settings gives the defaults', () async {
      final server = _Server(FakeKprpcVaultPort(openFile: null, identity: _identity, knownAddonSettings: true));
      final reply = await server.call('AllDatabases', '[false]', session: KprpcSessionKind.event);
      expect(reply['result'], {
        'dbs': <dynamic>[],
        'config': {'settings': <String, dynamic>{}, 'version': -1},
      });
    });

    test('the editors and ChangeDatabase ask for the unlock and open nothing', () async {
      final port = FakeKprpcVaultPort(openFile: null, identity: _identity);
      final server = _Server(port);
      expect((await server.call('LaunchLoginEditor', '["$_basicLoginUuid","keevault:test-vault"]'))['result'], isNull);
      expect((await server.call('LaunchGroupEditor', '["$_plainGroupUuid","keevault:test-vault"]'))['result'], isNull);
      expect((await server.call('ChangeDatabase', '["keevault:test-vault",false]'))['result'], isNull);
      expect((await server.call('OpenAndFocusDatabase', '["keevault:test-vault"]'))['result'], isNull);
      expect(port.openedEntries, isEmpty);
      expect(port.openedGroups, isEmpty);
      expect(port.focusRequests, 0);
      expect(port.unlockRequests, 4, reason: 'every one of the four asks for the unlock');
    });

    test('GetCurrentKFConfig names the vault while it is locked', () async {
      final server = _Server(FakeKprpcVaultPort(openFile: null, identity: _identity));
      final reply = await server.call('GetCurrentKFConfig', '[]');
      expect(reply['result'], {
        'knownDatabases': ['keevault:test-vault'],
        'autoCommit': true,
      });
    });
  });

  group('GetAddonSettings (WebSocket session)', () {
    const withSettingsSync = [..._dtoV2, 'BROWSER_SETTINGS_SYNC'];

    test('without BROWSER_SETTINGS_SYNC it is refused with the client feature error', () async {
      final port = FakeKprpcVaultPort(
        openFile: await _freshMainVault(),
        identity: _identity,
        addonSettings: {
          'prefs': {'theme': 'dark'},
          'version': 7,
        },
      );
      final server = _Server(port);
      expect(
        _errorMessage(await server.call('GetAddonSettings', '[]', features: _dtoV2)),
        'Client feature missing: BROWSER_SETTINGS_SYNC',
      );
      expect(
        _errorMessage(await server.call('GetAddonSettings', '[]', features: const [])),
        'Client feature missing: BROWSER_SETTINGS_SYNC',
      );
    });

    test('with the feature it returns the stored {settings, version}', () async {
      final server = _Server(
        FakeKprpcVaultPort(
          openFile: await _freshMainVault(),
          identity: _identity,
          addonSettings: {
            'prefs': {'theme': 'dark'},
            'version': 7,
          },
        ),
      );
      final reply = await server.call('GetAddonSettings', '[]', features: withSettingsSync);
      expect(reply['result'], {
        'settings': {'theme': 'dark'},
        'version': 7,
      });
    });

    test('with the feature and no stored settings it returns the defaults {} and -1', () async {
      final server = _Server(FakeKprpcVaultPort(openFile: await _freshMainVault(), identity: _identity));
      final reply = await server.call('GetAddonSettings', '[]', features: withSettingsSync);
      expect(reply['result'], {'settings': <String, dynamic>{}, 'version': -1});
    });

    test('while the vault is locked it is served from the cached settings, as the event config is', () async {
      final server = _Server(
        FakeKprpcVaultPort(
          openFile: null,
          identity: _identity,
          addonSettings: {
            'prefs': {'theme': 'light'},
            'version': 3,
          },
          knownAddonSettings: true,
        ),
      );
      final webSocket = await server.call('GetAddonSettings', '[]', features: withSettingsSync);
      final event = await server.call('AllDatabases', '[false]', session: KprpcSessionKind.event);
      expect(webSocket['result'], {
        'settings': {'theme': 'light'},
        'version': 3,
      });
      expect((event['result'] as Map<String, dynamic>)['config'], webSocket['result']);
    });

    test('while the settings are unknown (never opened) it answers null', () async {
      final server = _Server(FakeKprpcVaultPort(openFile: null, identity: _identity));
      final reply = await server.call('GetAddonSettings', '[]', features: withSettingsSync);
      expect(reply.containsKey('error'), isFalse);
      expect(reply.containsKey('result'), isTrue);
      expect(reply['result'], isNull);
    });
  });

  group('feature checks', () {
    test('a DTO v2 method without KPRPC_FEATURE_DTO_V2 is refused with the KeePassRPC error', () async {
      final port = FakeKprpcVaultPort(openFile: await _freshMainVault(), identity: _identity);
      final server = _Server(port);
      for (final call in [
        ('AllDatabases', '[false]'),
        ('AllDatabasesAndIcons', '[false]'),
        ('AllIcons', '["keevault:test-vault"]'),
        ('FindEntries', '[[],false,"","","",""]'),
      ]) {
        final reply = await server.call(call.$1, call.$2, features: const []);
        expect(_errorMessage(reply), 'Client feature missing: KPRPC_FEATURE_DTO_V2', reason: call.$1);
      }
      expect(port.unlockRequests, 0, reason: 'the feature check comes before the unlock request');
    });

    test('AllIcons and AllDatabasesAndIcons need KPRPC_FEATURE_ICON_REFERENCES', () async {
      final server = _Server(FakeKprpcVaultPort(openFile: await _freshMainVault(), identity: _identity));
      expect(
        _errorMessage(await server.call('AllIcons', '["keevault:test-vault"]', features: _dtoV2)),
        'Client feature missing: KPRPC_FEATURE_ICON_REFERENCES',
      );
      expect(
        _errorMessage(await server.call('AllDatabasesAndIcons', '[false]', features: _dtoV2)),
        'Client feature missing: KPRPC_FEATURE_ICON_REFERENCES',
      );
      // AllDatabases does not need the icon feature.
      expect((await server.call('AllDatabases', '[false]', features: _dtoV2))['result'], isA<List<dynamic>>());
    });
  });

  group('DTO v1 methods', () {
    const v1Methods = [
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

    test('every DTO v1 method is refused with the DTO v2 error, whatever the features', () async {
      final server = _Server(FakeKprpcVaultPort(openFile: await _freshMainVault(), identity: _identity));
      for (final method in v1Methods) {
        final reply = await server.call(method, '[]', features: _dtoV2WithIcons);
        expect(_errorMessage(reply), 'Client feature missing: KPRPC_FEATURE_DTO_V2', reason: method);
        expect(reply.containsKey('result'), isFalse, reason: method);
      }
    });
  });

  group('password generator', () {
    test('GetPasswordProfiles returns the enabled profile names', () async {
      final server = _Server(
        FakeKprpcVaultPort(
          openFile: await _freshMainVault(),
          identity: _identity,
          passwordProfileNames: const ['High', 'Pin4'],
        ),
      );
      expect((await server.call('GetPasswordProfiles', '[]'))['result'], ['High', 'Pin4']);
    });

    test('GeneratePassword uses the named profile, the default for an empty name, and "" for an unknown one', () async {
      final port = FakeKprpcVaultPort(
        openFile: await _freshMainVault(),
        identity: _identity,
        passwordProfileNames: const ['High', 'Pin4'],
      );
      final server = _Server(port);

      expect((await server.call('GeneratePassword', '["Pin4","https://a.example/"]'))['result'], 'pw:Pin4');
      expect((await server.call('GeneratePassword', '["","https://a.example/"]'))['result'], 'pw:High');
      final unknown = await server.call('GeneratePassword', '["Nope","https://a.example/"]');
      expect(unknown.containsKey('error'), isFalse);
      expect(unknown['result'], '', reason: 'C# returns an empty string for an unknown profile');
      expect(port.generatedProfiles, ['Pin4', '', 'Nope']);
    });

    test('GeneratePassword works while the vault is locked', () async {
      final server = _Server(FakeKprpcVaultPort(openFile: null, identity: _identity));
      expect((await server.call('GeneratePassword', '["High","https://a.example/"]'))['result'], 'pw:High');
    });

    test('GeneratePasswordWithoutBackup uses the same profiles as GeneratePassword', () async {
      final port = FakeKprpcVaultPort(
        openFile: await _freshMainVault(),
        identity: _identity,
        passwordProfileNames: const ['High', 'Pin4'],
      );
      final server = _Server(port);

      expect((await server.call('GeneratePasswordWithoutBackup', '["Pin4"]'))['result'], 'pw:Pin4');
      expect((await server.call('GeneratePasswordWithoutBackup', '[""]'))['result'], 'pw:High');
      final unknown = await server.call('GeneratePasswordWithoutBackup', '["Nope"]');
      expect(unknown.containsKey('error'), isFalse);
      expect(unknown['result'], '', reason: 'C# returns an empty string for an unknown profile');
      expect(port.generatedProfiles, ['Pin4', '', 'Nope']);
    });

    test('GeneratePasswordWithoutBackup works while the vault is locked', () async {
      final server = _Server(FakeKprpcVaultPort(openFile: null, identity: _identity));
      expect((await server.call('GeneratePasswordWithoutBackup', '["High"]'))['result'], 'pw:High');
    });

    test('BackupGeneratedPassword answers null for a normal call and for missing parameters, and generates nothing '
        '(backups are off in the fixture)', () async {
      final port = FakeKprpcVaultPort(
        openFile: await _freshMainVault(),
        identity: _identity,
        passwordProfileNames: const ['High'],
      );
      final server = _Server(port);

      final normal = await server.call('BackupGeneratedPassword', '["pw:High","https://a.example/"]');
      expect(normal.containsKey('error'), isFalse);
      expect(normal.containsKey('result'), isTrue);
      expect(normal['result'], isNull, reason: 'never false: the extension drops result false');

      for (final params in ['[]', '["pw:High"]']) {
        final reply = await server.call('BackupGeneratedPassword', params);
        expect(reply.containsKey('error'), isFalse, reason: params);
        expect(reply['result'], isNull, reason: params);
      }
      expect(port.generatedProfiles, isEmpty, reason: 'backing up a password generates nothing');
    });

    test('BackupGeneratedPassword never logs the password it is given', () async {
      const secret = 'SECRET-BACKUP-PW-5521';
      final logs = <String>[];
      void capture(OutputEvent event) => logs.addAll(event.lines);
      Logger.addOutputListener(capture);
      addTearDown(() => Logger.removeOutputListener(capture));

      final server = _Server(FakeKprpcVaultPort(openFile: null, identity: _identity));
      final reply = await server.call('BackupGeneratedPassword', '["$secret","https://a.example/"]');
      expect(reply['result'], isNull);
      expect(logs.join('\n'), isNot(contains(secret)));
    });

    test('the generator methods and BackupGeneratedPassword are registered under their KeePassRPC names', () {
      final server = _Server(FakeKprpcVaultPort(openFile: null, identity: _identity));
      expect(
        server.dispatcher.methodNames,
        containsAll([
          'GeneratePassword',
          'GeneratePasswordWithoutBackup',
          'GeneratePasswordFromProfile',
          'GeneratePasswordFromProfileWithoutBackup',
          'BackupGeneratedPassword',
        ]),
      );
    });
  });

  group('generated password backups', () {
    const profile = '{"length":6,"allowedChars":"z"}';

    Future<KdbxFile> vault({required bool backups}) async {
      final file = await _freshMainVault();
      GeneratedPasswordBackups.setEnabled(file, backups);
      return file;
    }

    /// The backups in [file] as (password, url), after the queued writes have run
    Future<List<(String, String)>> backups(KdbxFile file) async {
      await pumpEventQueue();
      return [
        for (final e in GeneratedPasswordBackups.findGroup(file)?.entries.values ?? const <KdbxEntry>[])
          (e.getString(KdbxKeyCommon.PASSWORD)!.getText(), e.getString(KdbxKeyCommon.URL)?.getText() ?? ''),
      ];
    }

    test('are off in the fixture vault', () async {
      expect(GeneratedPasswordBackups.isEnabled(await _freshMainVault()), isFalse);
    });

    test('with the setting off, no method stores one or asks for a write', () async {
      final file = await vault(backups: false);
      final port = FakeKprpcVaultPort(openFile: file, identity: _identity);
      final server = _Server(port);
      await server.call('GeneratePassword', '["High","https://a.example/"]');
      await server.call('GeneratePasswordFromProfile', '[$profile,"https://a.example/"]');
      expect((await server.call('BackupGeneratedPassword', '["pw","https://a.example/"]'))['result'], isNull);
      expect(await backups(file), isEmpty);
      expect(port.appliedEntryUuids, isEmpty);
      expect(GeneratedPasswordBackups.findGroup(file), isNull);
    });

    test('BackupGeneratedPassword stores the password and url through the write queue', () async {
      final file = await vault(backups: true);
      final port = FakeKprpcVaultPort(openFile: file, identity: _identity);
      final server = _Server(port);
      final reply = await server.call('BackupGeneratedPassword', '["used-pw","https://a.example/signup"]');
      expect(reply['result'], isNull);
      expect(reply.containsKey('error'), isFalse);
      expect(await backups(file), [('used-pw', 'https://a.example/signup')]);
      expect(port.appliedEntryUuids, [null], reason: 'a change to no entry in particular');
      final entry = GeneratedPasswordBackups.findGroup(file)!.entries.values.single;
      expect(
        entry.getString(KdbxKeyCommon.NOTES)!.getText(),
        GeneratedPasswordBackups.notesFor(GeneratedPasswordSource.kee),
      );
      expect(entry.browserSettings.matcherConfigs.map((m) => m.matcherType), contains(EntryMatcherType.Hide));
    });

    test('BackupGeneratedPassword without a url stores the password with none', () async {
      final file = await vault(backups: true);
      final server = _Server(FakeKprpcVaultPort(openFile: file, identity: _identity));
      await server.call('BackupGeneratedPassword', '["used-pw"]');
      await server.call('BackupGeneratedPassword', '["used-pw-2",null]');
      expect(await backups(file), [('used-pw', ''), ('used-pw-2', '')]);
    });

    test('GeneratePassword and GeneratePasswordFromProfile store what they answer, as C# does', () async {
      final file = await vault(backups: true);
      final server = _Server(FakeKprpcVaultPort(openFile: file, identity: _identity));
      expect((await server.call('GeneratePassword', '["Pin4","https://a.example/"]'))['result'], 'pw:Pin4');
      expect((await server.call('GeneratePasswordFromProfile', '[$profile,"https://b.example/"]'))['result'], 'zzzzzz');
      expect(await backups(file), [('pw:Pin4', 'https://a.example/'), ('zzzzzz', 'https://b.example/')]);
    });

    test('the WithoutBackup methods store nothing', () async {
      final file = await vault(backups: true);
      final port = FakeKprpcVaultPort(openFile: file, identity: _identity);
      final server = _Server(port);
      expect((await server.call('GeneratePasswordWithoutBackup', '["Pin4"]'))['result'], 'pw:Pin4');
      expect((await server.call('GeneratePasswordFromProfileWithoutBackup', '[$profile]'))['result'], 'zzzzzz');
      expect(await backups(file), isEmpty);
      expect(port.appliedEntryUuids, isEmpty);
    });

    test('nothing is stored for an unknown profile, an invalid profile, or a missing or empty password', () async {
      final file = await vault(backups: true);
      final port = FakeKprpcVaultPort(openFile: file, identity: _identity);
      final server = _Server(port);
      expect((await server.call('GeneratePassword', '["Nope","https://a.example/"]'))['result'], '');
      final invalid = await server.call('GeneratePasswordFromProfile', '[{"length":0,"allowedChars":"z"},"u"]');
      expect(invalid.containsKey('error'), isTrue);
      for (final params in ['[]', '[null,"https://a.example/"]', '["","https://a.example/"]', '[42,"u"]']) {
        expect((await server.call('BackupGeneratedPassword', params))['result'], isNull, reason: params);
      }
      expect(await backups(file), isEmpty);
      expect(port.appliedEntryUuids, isEmpty);
    });

    test('a locked vault stores nothing and does not ask for an unlock, as C# skips the backup', () async {
      final port = FakeKprpcVaultPort(openFile: null, identity: _identity);
      final server = _Server(port);
      expect((await server.call('GeneratePassword', '["High","https://a.example/"]'))['result'], 'pw:High');
      expect((await server.call('BackupGeneratedPassword', '["pw","https://a.example/"]'))['result'], isNull);
      await pumpEventQueue();
      expect(port.appliedEntryUuids, isEmpty);
      expect(port.unlockRequests, 0);
    });

    test('the reply does not wait for the write, and the setting is read again when the write runs', () async {
      final file = await vault(backups: true);
      final port = _HeldWritesPort(file);
      final server = _Server(port);
      expect((await server.call('GeneratePassword', '["High","https://a.example/"]'))['result'], 'pw:High');
      expect((await server.call('BackupGeneratedPassword', '["kept","https://a.example/"]'))['result'], isNull);
      expect(port.held, hasLength(2));
      port.release(0);
      GeneratedPasswordBackups.setEnabled(file, false);
      port.release(1);
      expect(await backups(file), [('pw:High', 'https://a.example/')]);
    });

    test('a write that fails is logged without the password and the reply is unchanged', () async {
      const secret = 'SECRET-BACKUP-FAIL-7731';
      final logs = <String>[];
      void capture(OutputEvent event) => logs.addAll(event.lines);
      Logger.addOutputListener(capture);
      addTearDown(() => Logger.removeOutputListener(capture));

      final file = await vault(backups: true);
      final server = _Server(_FailingWritesPort(file));
      final reply = await server.call('BackupGeneratedPassword', '["$secret","https://a.example/"]');
      expect(reply['result'], isNull);
      expect(reply.containsKey('error'), isFalse);
      await pumpEventQueue();
      final logged = logs.join('\n');
      expect(logged, contains('generated password backup could not be stored (KprpcMethodException)'));
      expect(logged, isNot(contains(secret)));
      expect(await backups(file), isEmpty);
    });

    test('a stored backup never logs the password', () async {
      const secret = 'SECRET-BACKUP-STORED-4410';
      final logs = <String>[];
      void capture(OutputEvent event) => logs.addAll(event.lines);
      Logger.addOutputListener(capture);
      addTearDown(() => Logger.removeOutputListener(capture));

      final file = await vault(backups: true);
      final server = _Server(FakeKprpcVaultPort(openFile: file, identity: _identity));
      await server.call('BackupGeneratedPassword', '["$secret","https://a.example/"]');
      expect(await backups(file), [(secret, 'https://a.example/')]);
      expect(logs.join('\n'), isNot(contains(secret)));
    });
  });

  group('editors', () {
    test('LaunchLoginEditor opens the entry and brings the app forward', () async {
      final port = FakeKprpcVaultPort(openFile: await _freshMainVault(), identity: _identity);
      final server = _Server(port);
      final reply = await server.call('LaunchLoginEditor', '["$_basicLoginUuid","keevault:test-vault"]');
      expect(reply['result'], isNull);
      expect(port.openedEntries, [_basicLoginUuid]);
      expect(port.focusRequests, 1);
    });

    test('LaunchLoginEditor refuses an uuid that is not in the vault, as KeePassRPC does', () async {
      final port = FakeKprpcVaultPort(openFile: await _freshMainVault(), identity: _identity);
      final server = _Server(port);
      final reply = await server.call('LaunchLoginEditor', '["00000000000000000000000000000000",""]');
      expect(_errorMessage(reply), 'Could not find requested entry.');
      expect(port.openedEntries, isEmpty);
      expect(port.focusRequests, 0);
    });

    test('LaunchLoginEditor with an empty uuid does nothing', () async {
      final port = FakeKprpcVaultPort(openFile: await _freshMainVault(), identity: _identity);
      final server = _Server(port);
      expect((await server.call('LaunchLoginEditor', '["",""]'))['result'], isNull);
      expect(port.openedEntries, isEmpty);
      expect(port.focusRequests, 0);
    });

    test('LaunchGroupEditor opens the group and refuses an unknown one', () async {
      final port = FakeKprpcVaultPort(openFile: await _freshMainVault(), identity: _identity);
      final server = _Server(port);
      expect((await server.call('LaunchGroupEditor', '["$_plainGroupUuid",""]'))['result'], isNull);
      expect(port.openedGroups, [_plainGroupUuid]);
      expect(
        _errorMessage(await server.call('LaunchGroupEditor', '["00000000000000000000000000000000",""]')),
        'Could not find requested entry.',
      );
    });

    test('OpenAndFocusDatabase focuses the app when the vault is open', () async {
      final port = FakeKprpcVaultPort(openFile: await _freshMainVault(), identity: _identity);
      final server = _Server(port);
      expect((await server.call('OpenAndFocusDatabase', '["keevault:test-vault"]'))['result'], isNull);
      expect(port.focusRequests, 1);
      expect(port.unlockRequests, 0);
    });
  });

  group('database version', () {
    test('a database whose KeePassRPC config is not version 3 is left out of the lists', () async {
      final file = await _freshMainVault();
      file.body.meta.browserSettings = BrowserDbSettings(version: 2);
      final server = _Server(FakeKprpcVaultPort(openFile: file, identity: _identity));
      expect((await server.call('AllDatabases', '[false]'))['result'], isEmpty);
      expect(
        (await server.call('FindEntries', '[["https://www.example.com/login"],false,"","","",""]'))['result'],
        isEmpty,
      );
    });
  });

  group('home group', () {
    test('a RootUUID that names the root group itself lists the database (Kee Vault 1 vaults)', () async {
      final file = await _freshMainVault();
      final rootHex = kprpcUuidHex(file.body.rootGroup.uuid);
      file.body.meta.browserSettings = BrowserDbSettings(rootUUID: rootHex);
      final server = _Server(FakeKprpcVaultPort(openFile: file, identity: _identity));
      final reply = await server.call('AllDatabasesAndIcons', '[false]', session: KprpcSessionKind.event);
      final dbs = (reply['result'] as Map<String, dynamic>)['dbs'] as List<dynamic>;
      expect(dbs, hasLength(1));
      final root = ((dbs.single as Map<String, dynamic>)['database'] as Map<String, dynamic>)['root'];
      expect((root as Map<String, dynamic>)['uniqueID'], rootHex);
      expect(
        (await server.call('FindEntries', '[["https://www.example.com/login"],false,"","","",""]'))['result'],
        isNotEmpty,
      );
    });
  });

  group('entry problems', () {
    test('an unreadable configuration is reported once, however often the service sees it', () async {
      final file = await _freshMainVault();
      final entry = KdbxEntry.create(file, file.body.rootGroup);
      entry.setString(KdbxKeyCommon.TITLE, PlainValue('Broken config'));
      entry.setString(KdbxKeyCommon.URL, PlainValue('https://broken.example.com/'));
      entry.setCustomData('KPRPC JSON', '{not json');
      file.body.rootGroup.addEntry(entry);

      final port = FakeKprpcVaultPort(openFile: file, identity: _identity);
      final server = _Server(port);
      await server.call('AllDatabases', '[true]');
      await server.call('AllDatabases', '[true]');
      final reports = port.problems.where((p) => p.$2 == KprpcEntryProblem.invalidConfiguration).toList();
      expect(reports, hasLength(1));
    });

    test('an invalid regular expression is reported to the app, once', () async {
      final file = await _freshMainVault();
      final entry = KdbxEntry.create(file, file.body.rootGroup);
      entry.setString(KdbxKeyCommon.TITLE, PlainValue('Bad regex'));
      entry.setString(KdbxKeyCommon.URL, PlainValue('https://regex-bad.example.com/'));
      entry.setCustomData(
        'KPRPC JSON',
        jsonEncode({
          'matcherConfigs': [
            {'matcherType': 'Url'},
          ],
          'regExUrls': ['(unclosed'],
        }),
      );
      file.body.rootGroup.addEntry(entry);

      final port = FakeKprpcVaultPort(openFile: file, identity: _identity);
      final server = _Server(port);
      for (var i = 0; i < 2; i++) {
        await server.call('FindEntries', '[["https://elsewhere.example.com/"],false,"","","",""]');
      }
      final reports = port.problems.where((p) => p.$2 == KprpcEntryProblem.invalidRegex).toList();
      expect(reports, hasLength(1));
    });
  });

  group('log redaction', () {
    test('no log line at info or above contains a field value, while the replies do', () async {
      const secrets = ['SECRET-PW-7431', 'SECRET-USER-7431', 'SECRET-NOTE-7431', 'SECRET-EXTRA-7431'];
      final file = await _freshMainVault();
      final entry = KdbxEntry.create(file, file.body.rootGroup);
      entry.setString(KdbxKeyCommon.TITLE, PlainValue('Planted secret'));
      entry.setString(KdbxKeyCommon.URL, PlainValue('https://planted.example.com/login'));
      entry.setString(KdbxKeyCommon.USER_NAME, PlainValue('SECRET-USER-7431'));
      entry.setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('SECRET-PW-7431'));
      entry.setString(KdbxKeyCommon.NOTES, PlainValue('SECRET-NOTE-7431'));
      entry.setString(KdbxKey('Extra'), ProtectedValue.fromString('SECRET-EXTRA-7431'));
      // A regular expression that cannot compile, so the matcher logs a warning about this entry.
      entry.setCustomData(
        'KPRPC JSON',
        jsonEncode({
          'matcherConfigs': [
            {'matcherType': 'Url'},
          ],
          'regExUrls': ['(unclosed'],
          'fields': [
            {'valuePath': 'UserName', 'name': 'Login'},
            {'valuePath': 'Password'},
          ],
        }),
      );
      file.body.rootGroup.addEntry(entry);
      final uuid = kprpcUuidHex(entry.uuid);

      final logs = <String>[];
      void capture(OutputEvent event) => logs.addAll(event.lines);
      Logger.addOutputListener(capture);
      addTearDown(() => Logger.removeOutputListener(capture));

      final port = FakeKprpcVaultPort(openFile: file, identity: _identity);
      final server = _Server(port);
      final replies = [
        await server.send('AllDatabases', '[true]'),
        await server.send('AllDatabasesAndIcons', '[true]'),
        await server.send('AllIcons', '["keevault:test-vault"]'),
        await server.send('FindEntries', '[["https://planted.example.com/login"],false,"","","",""]'),
        await server.send('FindEntries', '[[],false,"","","SECRET",""]'),
        await server.send('FindEntries', '[[],false,"$uuid","","",""]'),
        await server.send('LaunchLoginEditor', '["$uuid",""]'),
        await server.send('GeneratePassword', '["High","https://planted.example.com/login"]'),
      ];

      // The values do reach the replies (the entry is served), so the absence in the logs means something.
      expect(replies.join('\n'), contains('SECRET-PW-7431'));
      expect(logs, isNotEmpty, reason: 'the capture must see the warnings');
      final output = logs.join('\n');
      for (final secret in secrets) {
        expect(output, isNot(contains(secret)), reason: 'log output must not contain $secret');
      }
      expect(port.problems, isNotEmpty);
    });
  });
}

/// Holds every write until the test releases it, as the real write queue does while the vault is busy
class _HeldWritesPort extends FakeKprpcVaultPort {
  _HeldWritesPort(KdbxFile file) : super(openFile: file, identity: _identity);

  final List<void Function()> held = [];

  @override
  Future<T> applyChange<T>(T Function(KdbxFile file) change, {String? entryUuid, bool Function(T result)? needsSave}) {
    final completer = Completer<T>();
    held.add(() => completer.complete(super.applyChange(change, entryUuid: entryUuid, needsSave: needsSave)));
    return completer.future;
  }

  void release(int index) => held[index]();
}

/// Refuses every write, as the real write queue does when the vault stays busy
class _FailingWritesPort extends FakeKprpcVaultPort {
  _FailingWritesPort(KdbxFile file) : super(openFile: file, identity: _identity);

  @override
  Future<T> applyChange<T>(
    T Function(KdbxFile file) change, {
    String? entryUuid,
    bool Function(T result)? needsSave,
  }) async => throw const KprpcMethodException('Kee Vault is busy. Please try again.');
}
