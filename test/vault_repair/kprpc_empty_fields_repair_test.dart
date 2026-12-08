import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/vault_repair/kprpc_empty_fields_repair.dart';

import 'repair_fixtures.dart';

Map<String, dynamic> configOf(KdbxEntry entry) =>
    json.decode(entry.getCustomData('KPRPC JSON')!) as Map<String, dynamic>;

void main() {
  final repair = KprpcEmptyFieldsRepair();

  group('needsRepair', () {
    test('is true for the customer configuration with credentials', () {
      final file = newVault();
      final entry = addEntry(file, json: brokenJson, userName: 'alice', password: 'secret');
      expect(repair.needsRepair(entry), isTrue);
    });

    test('is true when only the password is set', () {
      final file = newVault();
      final entry = addEntry(file, json: brokenJson, password: 'secret');
      expect(repair.needsRepair(entry), isTrue);
    });

    test(
      'is false for a configuration with exactly one of the two fields (KeePassRPC stores what the addon sends)',
      () {
        final file = newVault();
        final passwordOnly =
            '{"version":2,"matcherConfigs":[{"matcherType":"Url"}],"fields":['
            '{"uuid":"AAAAAAAAAAAAAAAAAAAAAQ==","valuePath":"Password","type":"Password","matcherConfigs":[]}]}';
        expect(repair.needsRepair(addEntry(file, json: passwordOnly, userName: 'alice', password: 'secret')), isFalse);
      },
    );

    test('is false when the configuration has its fields', () {
      final file = newVault();
      final entry = addEntry(file, json: healthyJson, userName: 'alice', password: 'secret');
      expect(repair.needsRepair(entry), isFalse);
    });

    test('is false when there is no v2 configuration (KeePassRPC default is fine)', () {
      final file = newVault();
      expect(repair.needsRepair(addEntry(file, userName: 'alice', password: 'secret')), isFalse);
      expect(repair.needsRepair(addEntry(file, json: '', userName: 'alice', password: 'secret')), isFalse);
    });

    test('is false when the configuration cannot be read', () {
      final file = newVault();
      for (final bad in ['{not json', '[]', '{"version":2,"fields":"nope"}', '{"fields":[1]}']) {
        final entry = addEntry(file, json: bad, userName: 'alice', password: 'secret');
        expect(repair.needsRepair(entry), isFalse, reason: 'unreadable configuration must be left alone');
      }
    });

    test('is false when both username and password are empty', () {
      final file = newVault();
      expect(repair.needsRepair(addEntry(file, json: brokenJson)), isFalse);
      expect(repair.needsRepair(addEntry(file, json: brokenJson, userName: '', password: '')), isFalse);
    });

    test('confirms by parsing when the JSON is spaced differently (pre-filter miss), and still finds fields', () {
      final file = newVault();
      final spaced = healthyJson.replaceAll('"valuePath":"UserName"', '"valuePath": "UserName"');
      final entry = addEntry(file, json: spaced, userName: 'alice', password: 'secret');
      expect(repair.needsRepair(entry), isFalse);
    });

    test('is true for spaced JSON with no fields (confirmation path)', () {
      final file = newVault();
      final spaced = brokenJson.replaceAll('"fields":[]', '"fields": []');
      final entry = addEntry(file, json: spaced, userName: 'alice');
      expect(repair.needsRepair(entry), isTrue);
    });
  });

  group('repair', () {
    test('adds deterministic UserName and Password fields and keeps the rest of the configuration', () {
      final file = newVault();
      final json =
          '{"version":2,"altUrls":["https://alt.example/login"],"authenticationMethods":["password"],'
          '"matcherConfigs":[{"matcherType":"Url"}],"fields":[],"futureThing":{"a":1}}';
      final entry = addEntry(file, json: json, userName: 'alice', password: 'secret');

      repair.repair(entry);

      final config = configOf(entry);
      expect(config['altUrls'], ['https://alt.example/login']);
      expect(config['authenticationMethods'], ['password']);
      expect(config['matcherConfigs'], [
        {'matcherType': 'Url'},
      ]);
      expect(config['futureThing'], {'a': 1});
      final fields = (config['fields'] as List).cast<Map<String, dynamic>>();
      expect(fields.map((f) => f['valuePath']), ['UserName', 'Password']);
      expect(fields[0]['type'], 'Text');
      expect(fields[1]['type'], 'Password');
      expect(fields[0]['matcherConfigs'], [
        {'matcherType': 'UsernameDefaultHeuristic'},
      ]);
      expect(fields[1]['matcherConfigs'], [
        {'matcherType': 'PasswordDefaultHeuristic'},
      ]);
    });

    test('field uuids are the same on every device and different for another entry', () async {
      final file = newVault();
      final first = addEntry(file, json: brokenJson, userName: 'alice', password: 'secret');
      final second = addEntry(file, json: brokenJson, userName: 'alice', password: 'secret');
      final bytes = await file.save();
      final credentials = Credentials(ProtectedValue.fromString('test password'));

      // Two devices read the same stored bytes and repair them independently.
      final deviceA = await KdbxFormat(null, null).read(bytes, credentials);
      final deviceB = await KdbxFormat(null, null).read(bytes, credentials);
      KdbxEntry find(KdbxFile f, KdbxEntry e) => f.body.rootGroup.entries.values.firstWhere((x) => x.uuid == e.uuid);
      for (final f in [deviceA, deviceB]) {
        repair.repair(find(f, first));
        repair.repair(find(f, second));
      }

      List<Object?> fieldUuids(KdbxEntry e) => (configOf(e)['fields'] as List).map((f) => (f as Map)['uuid']).toList();
      final firstA = fieldUuids(find(deviceA, first));
      expect(firstA, hasLength(2));
      expect(firstA.toSet(), hasLength(2), reason: 'UserName and Password have different uuids');
      expect(fieldUuids(find(deviceB, first)), firstA);
      expect(fieldUuids(find(deviceA, second)).toSet().intersection(firstA.toSet()), isEmpty);
    });

    test('writes the v1 string too, with the default fields', () {
      final file = newVault();
      final entry = addEntry(file, json: brokenJson, userName: 'alice', password: 'secret');
      repair.repair(entry);
      final v1 = entry.getString(KdbxKey('KPRPC JSON'))!.getText();
      expect(v1, contains('{USERNAME}'));
      expect(v1, contains('{PASSWORD}'));
    });

    test('adds no history entry and leaves a clean file clean', () async {
      final file = newVault();
      final entry = addEntry(file, json: brokenJson, userName: 'alice', password: 'secret');
      final bytes = await file.save();
      final clean = await KdbxFormat(null, null).read(bytes, Credentials(ProtectedValue.fromString('test password')));
      final target = clean.body.rootGroup.entries.values.firstWhere((e) => e.uuid == entry.uuid);
      expect(clean.isDirty, isFalse);

      repair.repair(target);

      expect(target.history, isEmpty);
      expect(clean.isDirty, isFalse);
    });
  });
}
