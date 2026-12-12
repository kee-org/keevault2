import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

import 'package:keevault/kprpc/matching/kprpc_entry_config.dart';

import '../tool/marketing/demo_vault_builder.dart';

// The canonical demo data lives in the kee-marketing repository (next to this one). MARKETING_DEMO_DATA overrides the path.
final _dataPath =
    Platform.environment['MARKETING_DEMO_DATA'] ??
    '${Directory.current.parent.parent.path}/kee-marketing/demo_data.json';

void main() {
  final dataFile = File(_dataPath);
  final skip = dataFile.existsSync() ? null : 'demo data not found at $_dataPath (set MARKETING_DEMO_DATA)';

  group('marketing demo vault', () {
    late Map<String, dynamic> json;
    late KdbxFile vault;

    setUpAll(() async {
      json = jsonDecode(await dataFile.readAsString()) as Map<String, dynamic>;
      final bytes = await buildDemoVault(json);
      vault = await KdbxFormat().read(bytes, Credentials(ProtectedValue.fromString(demoVaultPassword)));
    });

    test('opens with the demo password and has the name from the JSON', () {
      expect(vault.body.meta.databaseName.get(), json['vaultName']);
    });

    test('contains every entry from the JSON', () {
      final entries = vault.body.rootGroup.getAllEntries();
      expect(entries.length, (json['entries'] as List).length);
      final titles = entries.values.map((e) => e.getString(KdbxKeyCommon.TITLE)?.getText()).toSet();
      for (final spec in json['entries'] as List) {
        expect(titles, contains((spec as Map)['title']));
      }
    });

    test('the TOTP entry keeps its otpauth URL', () {
      final entry = vault.body.rootGroup.getAllEntries().values.singleWhere(
        (e) => e.getString(KdbxKeyCommon.OTP) != null,
      );
      expect(entry.getString(KdbxKeyCommon.OTP)!.getText(), startsWith('otpauth://totp/'));
    });

    test('the attachment entry has Backup codes.txt with its text', () {
      final entry = vault.body.rootGroup.getAllEntries().values.singleWhere(
        (e) => e.binaryEntries.any((b) => b.key.key == 'Backup codes.txt'),
      );
      final binary = entry.binaryEntries.singleWhere((b) => b.key.key == 'Backup codes.txt').value;
      expect(utf8.decode(binary.value), contains('Harbor Post backup codes'));
    });

    test('no string field uses the KP2A_URL convention', () {
      final keys = [
        for (final entry in vault.body.rootGroup.getAllEntries().values)
          for (final field in entry.stringEntries) field.key.key,
      ];
      expect(keys.where((k) => k.startsWith('KP2A')), isEmpty);
    });

    test('at least five entries have a colour as their background', () {
      final coloured = vault.body.rootGroup
          .getAllEntries()
          .values
          .where((e) => (e.backgroundColor.get()?.rgb ?? '').isNotEmpty)
          .length;
      expect(coloured, greaterThanOrEqualTo(5));
    });

    test('secondary URLs are the altUrls of the KPRPC JSON configuration', () {
      final entry = vault.body.rootGroup.getAllEntries().values.singleWhere(
        (e) => e.getString(KdbxKeyCommon.TITLE)?.getText() == 'Harbor Bank',
      );
      final config = KprpcEntryConfig.fromV2Json(entry.getCustomData('KPRPC JSON')!);
      expect(config.altUrls, ['https://harbor-bank.example/']);
      expect(config.hasUrlMatcher, isTrue);
    });

    test('no group is named "Imported ..."', () {
      final groups = vault.body.rootGroup.getAllGroups();
      expect(groups.values.where((g) => g.name.get()?.startsWith('Imported') ?? false), isEmpty);
    });

    test('the same input builds the same decrypted content', () async {
      final again = await KdbxFormat().read(
        await buildDemoVault(json),
        Credentials(ProtectedValue.fromString(demoVaultPassword)),
      );
      final first = vault.body.rootGroup.getAllEntries().keys.toList();
      expect(again.body.rootGroup.getAllEntries().keys.toList(), first);
    });
  }, skip: skip);
}
