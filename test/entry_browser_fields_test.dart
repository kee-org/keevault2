import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/generated_password_backups.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/kdbx_builder.dart';
import 'package:keevault/model/entry.dart';

// Every entry we store must carry the UserName and Password browser fields that KeePassRPC's default config has,
// otherwise the Kee browser addon shows "no username" and cannot fill the entry.
// Run with: flutter test test/entry_browser_fields_test.dart

KdbxFile _newVault({String? defaultUserName}) {
  final file = KdbxFormat(
    null,
    null,
  ).create(Credentials(ProtectedValue.fromString('pw')), 'default user', header: KdbxHeader.createV3());
  if (defaultUserName != null) file.body.meta.defaultUserName.set(defaultUserName);
  return file;
}

/// The v2 browser fields stored in `KPRPC JSON` (custom data) for [entry].
List<Map<String, dynamic>> _storedFields(KdbxEntry entry) {
  final json = entry.getCustomData('KPRPC JSON');
  expect(json, isNotNull, reason: 'a v2 KPRPC JSON must be stored');
  final map = jsonDecode(json!) as Map<String, dynamic>;
  return (map['fields'] as List<dynamic>).cast<Map<String, dynamic>>();
}

Map<String, dynamic> _field(KdbxEntry entry, String valuePath) =>
    _storedFields(entry).singleWhere((f) => f['valuePath'] == valuePath);

/// Asserts that [entry] stores a UserName and a Password field, and returns their uuids.
({String userName, String password}) _expectDefaultFields(KdbxEntry entry) {
  final userName = _field(entry, 'UserName');
  final password = _field(entry, 'Password');
  expect(userName['type'], 'Text');
  expect(password['type'], 'Password');
  expect(userName['uuid'], isNotEmpty);
  expect(password['uuid'], isNotEmpty);
  return (userName: userName['uuid'] as String, password: password['uuid'] as String);
}

void _expectFieldMatchers(KdbxEntry entry) {
  final byPath = {for (final f in _storedFields(entry)) f['valuePath'] as String: f};
  expect((byPath['UserName']!['matcherConfigs'] as List).single['matcherType'], 'UsernameDefaultHeuristic');
  expect((byPath['Password']!['matcherConfigs'] as List).single['matcherType'], 'PasswordDefaultHeuristic');
}

KdbxEntry _onlyEntry(KdbxFile file) => file.body.rootGroup.entries.values.single;

/// The decoded Url matcher stored in `KPRPC JSON` for [entry].
Map<String, dynamic> _urlMatcher(KdbxEntry entry) {
  final json = entry.getCustomData('KPRPC JSON');
  final map = jsonDecode(json!) as Map<String, dynamic>;
  return (map['matcherConfigs'] as List<dynamic>).cast<Map<String, dynamic>>().singleWhere(
    (m) => m['matcherType'] == 'Url',
  );
}

void main() {
  group('entry editor', () {
    test('a new entry created through the cubit stores the UserName and Password fields', () {
      final file = _newVault(defaultUserName: 'me@example.com');
      final cubit = EntryCubit()..startCreating(file);
      final entry = cubit.endCreating(file)!;
      _expectDefaultFields(entry);
      _expectFieldMatchers(entry);
    });

    test('a new entry created without a default username stores the fields too', () {
      final file = _newVault();
      final cubit = EntryCubit()..startCreating(file);
      final entry = cubit.endCreating(file)!;
      _expectDefaultFields(entry);
    });

    test('editing an entry with no KPRPC JSON stores the UserName and Password fields', () {
      final file = _newVault();
      final entry = KdbxEntry.create(file, file.body.rootGroup);
      file.body.rootGroup.addEntry(entry);
      entry.setString(KdbxKeyCommon.TITLE, PlainValue('No config'));
      entry.setString(KdbxKeyCommon.USER_NAME, PlainValue('alice'));
      entry.setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('secret'));
      expect(entry.getCustomData('KPRPC JSON'), isNull);

      EditEntryViewModel.fromKdbxEntry(entry).commit(entry);

      _expectDefaultFields(entry);
      _expectFieldMatchers(entry);
    });

    test('editing an entry whose v1 config has no fields and no UserName string stores the fields', () {
      final file = _newVault();
      final entry = KdbxEntry.create(file, file.body.rootGroup);
      file.body.rootGroup.addEntry(entry);
      entry.setString(KdbxKeyCommon.TITLE, PlainValue('Empty v1'));
      entry.setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('secret'));
      // A v1 configuration with an empty formFieldList, as older Kee Vault versions wrote it
      final v1 = BrowserEntrySettings(matcherConfigs: []).convertToV1().toJson();
      entry.setString(KdbxKey('KPRPC JSON'), PlainValue(v1));
      expect(entry.getCustomData('KPRPC JSON'), isNull);
      expect(entry.getString(KdbxKeyCommon.USER_NAME), isNull);

      EditEntryViewModel.fromKdbxEntry(entry).commit(entry);

      _expectDefaultFields(entry);
      expect(entry.getString(KdbxKeyCommon.USER_NAME)?.getText() ?? '', isEmpty, reason: 'no username is invented');
    });

    test('editing an entry whose config has only a Password field stores only that field', () {
      final file = _newVault();
      final entry = KdbxEntry.create(file, file.body.rootGroup);
      file.body.rootGroup.addEntry(entry);
      entry.setString(KdbxKeyCommon.TITLE, PlainValue('Password only'));
      entry.setString(KdbxKeyCommon.USER_NAME, PlainValue('alice'));
      entry.setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('secret'));
      // What KeePassRPC stores for a password-only form: no UserName field
      entry.browserSettings = BrowserEntrySettings(
        matcherConfigs: [EntryMatcherConfig.forDefaultUrlMatchBehaviour(MatchAccuracy.Hostname)],
        fields: [
          Field(
            valuePath: 'Password',
            uuid: 'pw-uuid',
            type: FieldType.Password,
            matcherConfigs: [FieldMatcherConfig(matcherType: FieldMatcherType.PasswordDefaultHeuristic)],
          ),
        ],
      );

      EditEntryViewModel.fromKdbxEntry(entry).commit(entry);

      final fields = _storedFields(entry);
      expect(fields.map((f) => f['valuePath']).toList(), ['Password']);
      expect(fields.single['uuid'], 'pw-uuid');
    });

    test('editing an entry that already has the fields keeps their uuids', () {
      final file = _newVault();
      final cubit = EntryCubit()..startCreating(file);
      final entry = cubit.endCreating(file)!;
      final before = _expectDefaultFields(entry);

      EditEntryViewModel.fromKdbxEntry(entry).commit(entry);
      final after = _expectDefaultFields(entry);

      expect(after.userName, before.userName);
      expect(after.password, before.password);
    });

    test('opening and closing an entry with no config does not make it dirty', () {
      final file = _newVault();
      final entry = KdbxEntry.create(file, file.body.rootGroup);
      file.body.rootGroup.addEntry(entry);
      entry.setString(KdbxKeyCommon.TITLE, PlainValue('Unedited'));
      expect(EditEntryViewModel.fromKdbxEntry(entry).isDirty, isFalse);
    });
  });

  group('URL match method', () {
    KdbxFile hostnameVault() {
      final file = _newVault();
      file.body.meta.browserSettings = BrowserDbSettings(defaultMatchAccuracy: MatchAccuracy.Hostname);
      return file;
    }

    test('a new entry in a Hostname vault stores Hostname', () {
      final file = hostnameVault();
      final entry = (EntryCubit()..startCreating(file)).endCreating(file)!;
      expect(_urlMatcher(entry)['urlMatchMethod'], 'Hostname');
    });

    test('a new entry in the default Domain vault has no urlMatchMethod', () {
      final file = _newVault();
      final entry = (EntryCubit()..startCreating(file)).endCreating(file)!;
      expect(_urlMatcher(entry).containsKey('urlMatchMethod'), isFalse);
    });

    test('editing an entry with an explicit Domain method keeps it explicit', () {
      final file = _newVault();
      final entry = KdbxEntry.create(file, file.body.rootGroup);
      file.body.rootGroup.addEntry(entry);
      entry.setString(KdbxKeyCommon.TITLE, PlainValue('Explicit Domain'));
      entry.browserSettings = BrowserEntrySettings(
        matcherConfigs: [EntryMatcherConfig.forDefaultUrlMatchBehaviour(MatchAccuracy.Domain)],
      );
      expect(_urlMatcher(entry)['urlMatchMethod'], 'Domain');

      EditEntryViewModel.fromKdbxEntry(entry).commit(entry);

      expect(_urlMatcher(entry)['urlMatchMethod'], 'Domain');
    });

    test('editing an entry with no urlMatchMethod keeps it absent', () {
      final file = _newVault();
      final entry = KdbxEntry.create(file, file.body.rootGroup);
      file.body.rootGroup.addEntry(entry);
      entry.setString(KdbxKeyCommon.TITLE, PlainValue('No method'));
      entry.browserSettings = BrowserEntrySettings(
        matcherConfigs: [EntryMatcherConfig(matcherType: EntryMatcherType.Url)],
      );
      expect(_urlMatcher(entry).containsKey('urlMatchMethod'), isFalse);

      EditEntryViewModel.fromKdbxEntry(entry).commit(entry);

      expect(_urlMatcher(entry).containsKey('urlMatchMethod'), isFalse);
    });
  });

  test('an imported entry stores the UserName and Password fields', () {
    final destination = _newVault();
    final batch = ImportBatch(ImportFormatId.csv)
      ..items.add(ImportedItem(title: 'Imported', username: 'alice', password: 'pw', urls: ['https://example.com']));
    final built = ImportBatchToKdbx.build(
      batch,
      destinationMeta: destination.body.meta,
      sourceName: 'CSV',
      sourceTag: 'CSV',
    );
    final entry = _onlyEntry(built.file);
    _expectDefaultFields(entry);
    _expectFieldMatchers(entry);
    expect(entry.browserSettings.includeUrls, isEmpty);
  });

  test('a generated password backup entry stores the UserName and Password fields', () {
    final file = _newVault();
    final entry = GeneratedPasswordBackups.add(
      file,
      password: 'generated-pw',
      url: 'https://example.com',
      source: GeneratedPasswordSource.kee,
    )!;
    _expectDefaultFields(entry);
    _expectFieldMatchers(entry);
    // Its own matchers are kept: a Hostname URL matcher and the Hide matcher
    final matcherTypes = entry.browserSettings.matcherConfigs.map((m) => m.matcherType).toList();
    expect(matcherTypes, [EntryMatcherType.Url, EntryMatcherType.Hide]);
  });
}
