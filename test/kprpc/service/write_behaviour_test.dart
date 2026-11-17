import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/kprpc/jsonrpc/dispatcher.dart';
import 'package:keevault/kprpc/service/kdbx_to_dto.dart';
import 'package:keevault/kprpc/service/kprpc_service.dart';
import 'package:keevault/kprpc/service/kprpc_writes.dart';
import 'package:keevault/kprpc/service/write_queue.dart';
import 'package:logger/logger.dart';

import '../matching/test_suffix_rules.dart';
import 'fake_vault_port.dart';

// The write rules that the golden cases do not isolate: the URL merge modes, the placeholder rule, the parent and icon
// choices of AddEntry, the errors of UpdateEntry and UpdateAddonSettings, the history snapshot, and the log output.
// Each C# rule is cited in the function that implements it (kprpc_writes.dart).

const _standardIcons = <String>[
  'STD0', 'STD1', 'STD2', 'STD3', 'STD4', 'STD5', 'STD6', 'STD7', 'STD8', 'STD9', //
  'STD10', 'STD11', 'STD12', 'STD13', 'STD14', 'STD15', 'STD16', 'STD17', 'STD18', 'STD19',
  'STD20', 'STD21', 'STD22', 'STD23', 'STD24', 'STD25', 'STD26', 'STD27', 'STD28', 'STD29',
  'STD30', 'STD31', 'STD32', 'STD33', 'STD34', 'STD35', 'STD36', 'STD37', 'STD38', 'STD39',
  'STD40', 'STD41', 'STD42', 'STD43', 'STD44', 'STD45', 'STD46', 'STD47', 'STD48', 'STD49',
  'STD50', 'STD51', 'STD52', 'STD53', 'STD54', 'STD55', 'STD56', 'STD57', 'STD58', 'STD59',
  'STD60', 'STD61', 'STD62', 'STD63', 'STD64', 'STD65', 'STD66', 'STD67', 'STD68',
];

const _dtoV2 = ['KPRPC_FEATURE_DTO_V2'];
const _dtoV2AndRefs = ['KPRPC_FEATURE_DTO_V2', 'KPRPC_FEATURE_ICON_REFERENCES'];

/// Two different 2x2 PNGs, the pictures a client sends as custom icons.
const _pngA =
    'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAFElEQVR4nGP4z8DwHwyBNBAw/AcAR8oI+ItOQ4UAAAAASUVORK5CYII=';

const _pngB =
    'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAGklEQVR4nGPgEpH7r2Fk85/BLSDqf0pexX8AMtoHCdC1xmkAAAAASUVORK5CYII=';

KdbxFile _newVault({BrowserDbSettings? settings}) {
  final file = KdbxFormat(
    null,
    null,
  ).create(Credentials(ProtectedValue.fromString('pw')), 'write test', header: KdbxHeader.createV3());
  if (settings != null) file.body.meta.browserSettings = settings;
  return file;
}

KdbxEntry _entryIn(KdbxFile file, String title, {String url = 'https://example.com/login'}) {
  final entry = KdbxEntry.create(file, file.body.rootGroup);
  entry.setString(KdbxKeyCommon.TITLE, PlainValue(title));
  entry.setString(KdbxKeyCommon.URL, PlainValue(url));
  file.body.rootGroup.addEntry(entry);
  file.onSaved();
  return entry;
}

/// The uuid of an entry or group as the port writes it.
String _hex(KdbxObject object) => kprpcUuidHex(object.uuid);

class _Harness {
  _Harness(this.file) : port = FakeKprpcVaultPort(openFile: file) {
    service = KprpcService(
      port,
      standardIconsBase64: _standardIcons,
      suffixRules: kTestSuffixRules,
      uuidGenerator: () => 'RND-${++_counter}',
    );
    service.registerOn(dispatcher);
  }

  final KdbxFile file;
  final FakeKprpcVaultPort port;
  late final KprpcService service;
  final KprpcDispatcher dispatcher = KprpcDispatcher();
  int _counter = 0;

  /// Sends one request and returns the parsed reply.
  Future<Map<String, dynamic>> send(String method, List<Object?> params, {List<String> features = _dtoV2}) async {
    final text = await dispatcher.handle(
      jsonEncode({'id': 1, 'method': method, 'params': params}),
      KprpcCallContext(features: features, sessionKind: KprpcSessionKind.websocket),
    );
    return jsonDecode(text!) as Map<String, dynamic>;
  }

  /// The error reply's message, or fails the test when the request succeeded.
  Future<String> errorOf(String method, List<Object?> params, {List<String> features = _dtoV2}) async {
    final reply = await send(method, params, features: features);
    expect(reply.containsKey('error'), isTrue, reason: 'expected an error, got ${jsonEncode(reply)}');
    return (reply['error'] as Map<String, dynamic>)['message'] as String;
  }
}

Map<String, dynamic> _entry2({
  String? title,
  List<String>? urls,
  Map<String, dynamic>? icon,
  String? behaviour,
  List<Map<String, dynamic>>? fields,
  String? realm,
}) {
  return {'title': title, 'urls': urls, 'realm': realm, 'behaviour': behaviour, 'icon': icon, 'fields': fields};
}

Map<String, dynamic> _field(String valuePath, String value, {String? name}) {
  return {'name': name ?? valuePath, 'valuePath': valuePath, 'value': value, 'page': 1, 'type': 'Text'};
}

/// Stores [config] as the entry's v2 configuration through kdbx.dart's setter. kdbx caches the settings it reads, and
/// `setCustomData` does not clear that cache.
void _storeConfig(KdbxEntry entry, Map<String, dynamic> config) {
  entry.browserSettings = BrowserEntrySettings.fromMap(config, minimumMatchAccuracy: MatchAccuracy.Domain);
}

Map<String, dynamic> _v2ConfigOf(KdbxEntry entry) {
  return jsonDecode(entry.getCustomData('KPRPC JSON')!) as Map<String, dynamic>;
}

void main() {
  // As in the golden tests: the browser has no 64 bit integer accessors.
  setUpAll(() => KdbxFormat.dartWebWorkaround = kIsWeb);

  group('URL merge (MergeEntries, KeePassRPCService.cs:565-632)', () {
    test('mode 1 puts new URLs first and promotes a known source URL', () {
      expect(kprpcMergeUrls(['A', 'B'], ['S', 'B'], 1), ['S', 'A', 'B']);
      expect(kprpcMergeUrls(['A', 'B', 'C'], ['B'], 1), ['B', 'A', 'C']);
    });

    test('mode 2 drops the primary URL, then merges as mode 1', () {
      expect(kprpcMergeUrls(['A', 'B', 'C'], ['S', 'B'], 2), ['S', 'B', 'C']);
    });

    test('mode 3 appends the new URLs and keeps the primary', () {
      expect(kprpcMergeUrls(['A', 'B'], ['S', 'B', 'C'], 3), ['A', 'B', 'S', 'C']);
    });

    test('mode 4 changes nothing', () {
      expect(kprpcMergeUrls(['A', 'B'], ['S', 'T'], 4), ['A', 'B']);
    });

    test('mode 5 replaces every URL with the new ones', () {
      expect(kprpcMergeUrls(['A', 'B'], ['S', 'T'], 5), ['S', 'T']);
    });

    test('a mode outside 1 to 5 changes nothing, as in C#', () {
      expect(kprpcMergeUrls(['A', 'B'], ['S'], 0), ['A', 'B']);
      expect(kprpcMergeUrls(['A', 'B'], ['S'], 9), ['A', 'B']);
    });
  });

  group('placeholder rule (PlaceholderMergeHelper.ShouldKeepStoredValue)', () {
    test('an unchanged raw value is written as it is', () {
      expect(kprpcShouldKeepStoredValue('{REF:U@I:1}', 'alice', '{REF:U@I:1}'), isFalse);
    });

    test('the resolved text of a stored placeholder keeps the placeholder', () {
      expect(kprpcShouldKeepStoredValue('{REF:U@I:1}', 'alice', 'alice'), isTrue);
    });

    test('a new value replaces the placeholder', () {
      expect(kprpcShouldKeepStoredValue('{REF:U@I:1}', 'alice', 'bob'), isFalse);
    });

    test('nulls are the empty string', () {
      expect(kprpcShouldKeepStoredValue(null, null, null), isFalse);
      expect(kprpcShouldKeepStoredValue(null, '', ''), isFalse);
    });
  });

  group('AddEntry', () {
    test('the vault default username is not applied: KeePassRPC leaves UserName to the client', () async {
      final file = _newVault();
      file.body.meta.defaultUserName.set('default@example.com');
      final h = _Harness(file);

      await h.send('AddEntry', [
        _entry2(title: 'No username', urls: ['https://a.example.com/']),
        null,
        '',
      ]);
      await h.send('AddEntry', [
        _entry2(title: 'With username', urls: ['https://b.example.com/'], fields: [_field('UserName', 'client')]),
        null,
        '',
      ]);

      final byTitle = {
        for (final e in file.body.rootGroup.entries.values) e.getString(KdbxKeyCommon.TITLE)!.getText(): e,
      };
      expect(byTitle['No username']!.getString(KdbxKeyCommon.USER_NAME)?.getText() ?? '', isEmpty);
      expect(byTitle['With username']!.getString(KdbxKeyCommon.USER_NAME)?.getText(), 'client');
    });

    test('an unknown parent gives the home group, and a known one gives that group', () async {
      final file = _newVault();
      final level = file.createGroup(parent: file.body.rootGroup, name: 'Level');
      final h = _Harness(file);

      final unknown = await h.send('AddEntry', [
        _entry2(title: 'A', urls: ['https://a.example.com/']),
        '00000000000000000000000000000001',
        '',
      ]);
      expect((unknown['result'] as Map)['parent']['uniqueID'], _hex(file.body.rootGroup));

      final known = await h.send('AddEntry', [
        _entry2(title: 'B', urls: ['https://b.example.com/']),
        _hex(level),
        '',
      ]);
      expect((known['result'] as Map)['parent']['uniqueID'], _hex(level));
      expect(level.entries.values.map((e) => e.getString(KdbxKeyCommon.TITLE)?.getText()), ['B']);
    });

    test('the new entry has no history, and the port receives no entry uuid', () async {
      final file = _newVault();
      final h = _Harness(file);
      await h.send('AddEntry', [
        _entry2(title: 'C', urls: ['https://c.example.com/']),
        null,
        '',
      ]);
      final added = file.body.rootGroup.entries.values.single;
      expect(added.history, isEmpty);
      expect(h.port.appliedEntryUuids, [null]);
    });

    test('an icon index, a standard icon by base64, and a custom icon by base64 (once, then reused)', () async {
      final file = _newVault();
      final h = _Harness(file);

      final byIndex = await h.send('AddEntry', [
        _entry2(title: 'index', icon: {'index': '12'}),
        null,
        '',
      ], features: _dtoV2AndRefs);
      expect((byIndex['result'] as Map)['icon'], {'index': '12'});

      await h.send('AddEntry', [
        _entry2(title: 'std', icon: {'base64': 'STD9'}),
        null,
        '',
      ], features: _dtoV2);
      final custom1 = await h.send('AddEntry', [
        _entry2(title: 'custom 1', icon: {'base64': _pngA}),
        null,
        '',
      ]);
      await h.send('AddEntry', [
        _entry2(title: 'custom 2', icon: {'base64': _pngA}),
        null,
        '',
      ]);
      final other = await h.send('AddEntry', [
        _entry2(title: 'custom 3', icon: {'base64': _pngB}),
        null,
        '',
      ]);

      expect(file.body.meta.customIcons.length, 2, reason: 'each distinct PNG is added once');
      expect((other['result'] as Map)['icon'], isNotNull);
      final icons = {
        for (final e in file.body.rootGroup.entries.values) e.getString(KdbxKeyCommon.TITLE)!.getText(): e,
      };
      expect(icons['index']!.icon.get(), KdbxIcon.values[12]);
      expect(icons['std']!.icon.get(), KdbxIcon.values[9]);
      expect(icons['custom 1']!.customIconUuid.get(), icons['custom 2']!.customIconUuid.get());
      expect(icons['custom 1']!.customIconUuid.get(), isNotNull);
      expect(icons['custom 3']!.customIconUuid.get(), isNot(icons['custom 1']!.customIconUuid.get()));
      expect(custom1['error'], isNull);
    });

    test('an undecodable base64 icon leaves the default icon, as C# does', () async {
      final file = _newVault();
      final h = _Harness(file);
      await h.send('AddEntry', [
        _entry2(title: 'bad', icon: {'base64': 'not a picture!!'}),
        null,
        '',
      ]);
      final entry = file.body.rootGroup.entries.values.single;
      expect(entry.icon.get(), KdbxIcon.Key);
      expect(entry.customIconUuid.get(), isNull);
      expect(file.body.meta.customIcons, isEmpty);
    });

    test('a refId is used as the custom icon, without a check that the icon exists (as C#)', () async {
      final file = _newVault();
      final h = _Harness(file);
      await h.send('AddEntry', [
        _entry2(title: 'ref', icon: {'refId': '9F262325474140815825C297F41EBDFB'}),
        null,
        '',
      ], features: _dtoV2AndRefs);
      final entry = file.body.rootGroup.entries.values.single;
      expect(kprpcUuidHex(entry.customIconUuid.get()!), '9F262325474140815825C297F41EBDFB');
    });

    test('a URL with an explicit port gets Hostname matching, a URL without one keeps the database default', () async {
      final file = _newVault();
      final h = _Harness(file);
      await h.send('AddEntry', [
        _entry2(title: 'port', urls: ['https://p.example.com:8443/']),
        null,
        '',
      ]);
      await h.send('AddEntry', [
        _entry2(title: 'plain', urls: ['https://q.example.com/']),
        null,
        '',
      ]);
      final byTitle = {
        for (final e in file.body.rootGroup.entries.values) e.getString(KdbxKeyCommon.TITLE)!.getText(): e,
      };
      expect(_v2ConfigOf(byTitle['port']!)['matcherConfigs'], [
        {'matcherType': 'Url', 'urlMatchMethod': 'Hostname'},
      ]);
      expect(_v2ConfigOf(byTitle['plain']!)['matcherConfigs'], [
        {'matcherType': 'Url'},
      ]);
    });

    test('a database that is locked asks for an unlock and gives null', () async {
      final file = _newVault();
      final h = _Harness(file);
      h.port.openFile = null;
      final reply = await h.send('AddEntry', [_entry2(title: 'x'), null, '']);
      expect(reply['result'], isNull);
      expect(h.port.unlockRequests, 1);
    });

    test('a home group that is missing is an error with C#\'s text', () async {
      final file = _newVault(settings: BrowserDbSettings(rootUUID: '00000000000000000000000000000001'));
      final h = _Harness(file);
      final message = await h.errorOf('AddEntry', [_entry2(title: 'x'), null, '']);
      expect(
        message,
        'Could not find requested group. Have you deleted your Kee home group? Set a new one and try again.',
      );
    });

    test('the DTO v2 feature is needed', () async {
      final h = _Harness(_newVault());
      final message = await h.errorOf('AddEntry', [_entry2(title: 'x'), null, ''], features: const []);
      expect(message, 'Client feature missing: KPRPC_FEATURE_DTO_V2');
    });
  });

  group('UpdateEntry', () {
    test('C#\'s argument checks come first, in C#\'s order, and are argument errors', () async {
      final file = _newVault();
      final entry = _entryIn(file, 'old');
      final h = _Harness(file);
      expect(
        await h.errorOf('UpdateEntry', [null, _hex(entry), 4, 'x']),
        '(new) entry was not passed to the updateEntry function',
      );
      expect(
        await h.errorOf('UpdateEntry', [_entry2(title: 'x'), '', 4, 'x']),
        'oldLoginUUID was not passed to the updateEntry function',
      );
      expect(
        await h.errorOf('UpdateEntry', [_entry2(title: 'x'), _hex(entry), 4, '']),
        'dbFileName was not passed to the updateEntry function',
      );
    });

    test('an unknown uuid is an error with C#\'s text', () async {
      final h = _Harness(_newVault());
      expect(
        await h.errorOf('UpdateEntry', [_entry2(title: 'x'), '00000000000000000000000000000001', 4, '/x.kdbx']),
        'oldLoginUUID could not be resolved to an existing entry.',
      );
    });

    test('one update takes one history snapshot, and a second update in the same session adds another', () async {
      final file = _newVault();
      final entry = _entryIn(file, 'before');
      expect(entry.history, isEmpty);
      final h = _Harness(file);

      await h.send('UpdateEntry', [
        _entry2(title: 'first', urls: ['https://example.com/login']),
        _hex(entry),
        4,
        '/x',
      ]);
      expect(entry.history.length, 1);
      expect(entry.history.single.getString(KdbxKeyCommon.TITLE)!.getText(), 'before');

      await h.send('UpdateEntry', [
        _entry2(title: 'second', urls: ['https://example.com/login']),
        _hex(entry),
        4,
        '/x',
      ]);
      expect(entry.history.length, 2);
      expect(entry.history.last.getString(KdbxKeyCommon.TITLE)!.getText(), 'first');
    });

    test(
      'the title and the username and password follow the request, and an absent icon leaves the icon alone',
      () async {
        // Golden updateentry-17 and -18: KeePassRPC gives MergeEntries the stored icon when the request has no usable icon
        final file = _newVault();
        final entry = _entryIn(file, 'before')..icon.set(KdbxIcon.Warning);
        final h = _Harness(file);
        await h.send('UpdateEntry', [
          _entry2(
            title: 'after',
            urls: ['https://example.com/login'],
            fields: [_field('UserName', 'alice'), _field('Password', 'secret-1')],
          ),
          _hex(entry),
          4,
          '/x',
        ]);
        expect(entry.getString(KdbxKeyCommon.TITLE)!.getText(), 'after');
        expect(entry.getString(KdbxKeyCommon.USER_NAME)!.getText(), 'alice');
        expect(entry.getString(KdbxKeyCommon.PASSWORD)!.getText(), 'secret-1');
        expect(entry.icon.get(), KdbxIcon.Warning);
        expect(entry.customIconUuid.get(), isNull);
      },
    );

    test('an explicit icon index 0 resets the icon to the default (golden updateentry-19)', () async {
      final file = _newVault();
      final entry = _entryIn(file, 'before')..icon.set(KdbxIcon.Warning);
      final h = _Harness(file);
      await h.send('UpdateEntry', [
        _entry2(title: 'after', urls: ['https://example.com/login'], icon: {'index': '0'}),
        _hex(entry),
        4,
        '/x',
      ]);
      expect(entry.icon.get(), KdbxIcon.Key);
      expect(entry.customIconUuid.get(), isNull);
    });

    test(
      'the stored behaviour, authentication methods, blocked and regular expression URLs, and unknown members stay',
      () async {
        final file = _newVault();
        final entry = _entryIn(file, 'kept');
        _storeConfig(entry, {
          'version': 2,
          'altUrls': ['https://alt.example.com/'],
          'blockedUrls': ['https://blocked.example.com/'],
          'regExUrls': [r'^https://rx\.example\.com/.*$'],
          'authenticationMethods': ['password', 'facebook'],
          'behaviour': 'AlwaysAutoFill',
          'matcherConfigs': [
            {'matcherType': 'Url', 'urlMatchMethod': 'Exact'},
            {'matcherType': 'Hide'},
          ],
          'fields': [],
          'futureMember': {'kept': true},
        });
        file.onSaved();
        final h = _Harness(file);
        await h.send('UpdateEntry', [
          _entry2(title: 'kept', urls: ['https://example.com/login', 'https://alt2.example.com/']),
          _hex(entry),
          3,
          '/x',
        ]);
        final config = _v2ConfigOf(entry);
        expect(config['behaviour'], 'AlwaysAutoFill');
        expect(config['authenticationMethods'], ['password', 'facebook']);
        expect(config['blockedUrls'], ['https://blocked.example.com/']);
        expect(config['regExUrls'], [r'^https://rx\.example\.com/.*$']);
        expect(config['futureMember'], {'kept': true});
        expect(config['matcherConfigs'], [
          {'matcherType': 'Url', 'urlMatchMethod': 'Exact'},
          {'matcherType': 'Hide'},
        ]);
        expect(config['altUrls'], ['https://alt.example.com/', 'https://alt2.example.com/']);
      },
    );

    test('a Hide matcher survives an update, because KeePassRPC copies no matchers', () async {
      final file = _newVault();
      final entry = _entryIn(file, 'hidden');
      _storeConfig(entry, {
        'version': 2,
        'matcherConfigs': [
          {'matcherType': 'Url'},
          {'matcherType': 'Hide'},
        ],
      });
      file.onSaved();
      final h = _Harness(file);
      await h.send('UpdateEntry', [
        _entry2(title: 'hidden', urls: ['https://example.com/']),
        _hex(entry),
        4,
        '/x',
      ]);
      expect((_v2ConfigOf(entry)['matcherConfigs'] as List).any((m) => (m as Map)['matcherType'] == 'Hide'), isTrue);
    });
  });

  group('UpdateEntry history', () {
    test('a clean entry takes one snapshot in the first change, as kdbx.dart does for any edit', () async {
      final file = _newVault();
      final entry = _entryIn(file, 'clean')..clean();
      final h = _Harness(file);
      await h.send('UpdateEntry', [
        _entry2(title: 'changed', urls: ['https://example.com/login']),
        _hex(entry),
        4,
        '/x',
      ]);
      expect(entry.history.length, 1);
      expect(entry.history.single.getString(KdbxKeyCommon.TITLE)!.getText(), 'clean');
    });

    test('an update of an entry that is already dirty still takes exactly one snapshot', () async {
      final file = _newVault();
      final entry = _entryIn(file, 'dirty');
      final h = _Harness(file);
      await h.send('UpdateEntry', [
        _entry2(title: 'one', urls: ['https://example.com/login']),
        _hex(entry),
        4,
        '/x',
      ]);
      await h.send('UpdateEntry', [
        _entry2(title: 'two', urls: ['https://example.com/login']),
        _hex(entry),
        4,
        '/x',
      ]);
      expect(entry.history.map((e) => e.getString(KdbxKeyCommon.TITLE)!.getText()), ['dirty', 'one']);
    });
  });

  group('UpdateAddonSettings (Kee Vault 1: updateAddonSettings)', () {
    test('merges the settings into the preferences, sets the version, and answers null', () async {
      final file = _newVault();
      file.body.meta.keeVaultSettings = file.body.meta.keeVaultSettings.copyWith(
        addon: {
          'prefs': {'a': 1, 'b': 2},
          'version': 1,
        },
      );
      final h = _Harness(file);
      final reply = await h.send('UpdateAddonSettings', [
        {'b': 3, 'c': 4},
        7,
      ]);
      expect(reply['result'], isNull);
      expect(file.body.meta.keeVaultSettings.addon, {
        'prefs': {'a': 1, 'b': 3, 'c': 4},
        'version': 7,
      });
    });

    test(
      'the same settings and version again write nothing (no new modification time, no SettingsChanged bump)',
      () async {
        final file = _newVault();
        final h = _Harness(file);
        await withClock(
          Clock.fixed(DateTime.utc(2030, 1, 1)),
          () => h.send('UpdateAddonSettings', [
            {'a': 1},
            3,
          ]),
        );
        final stored = file.body.meta.customData['KeeVault.Config'];
        final settingsChanged = file.body.meta.settingsChanged.get();
        expect(stored?.lastModified, DateTime.utc(2030, 1, 1));

        final reply = await withClock(
          Clock.fixed(DateTime.utc(2031, 1, 1)),
          () => h.send('UpdateAddonSettings', [
            {'a': 1},
            3,
          ]),
        );
        expect(reply['result'], isNull);
        expect(file.body.meta.customData['KeeVault.Config'], stored);
        expect(file.body.meta.settingsChanged.get(), settingsChanged);

        await withClock(
          Clock.fixed(DateTime.utc(2032, 1, 1)),
          () => h.send('UpdateAddonSettings', [
            {'a': 2},
            3,
          ]),
        );
        expect(file.body.meta.customData['KeeVault.Config']?.lastModified, DateTime.utc(2032, 1, 1));
      },
    );

    test('a configuration over 500,000 characters is refused and nothing changes', () async {
      final file = _newVault();
      file.body.meta.keeVaultSettings = file.body.meta.keeVaultSettings.copyWith(
        addon: {
          'prefs': {'keep': 'me'},
          'version': 1,
        },
      );
      final before = file.body.meta.keeVaultSettings.toJson();
      final h = _Harness(file);
      final message = await h.errorOf('UpdateAddonSettings', [
        {'big': 'x' * 500001},
        2,
      ]);
      expect(message, 'The Kee settings are too large to save, so they were not saved.');
      expect(file.body.meta.keeVaultSettings.toJson(), before);
    });

    test('the settings must be an object and the version a number', () async {
      final h = _Harness(_newVault());
      expect(await h.errorOf('UpdateAddonSettings', ['nope', 1]), 'The addon settings must be an object.');
      expect(await h.errorOf('UpdateAddonSettings', [null, 'one']), 'The addon settings version must be a number.');
    });

    test('a locked vault refuses the write', () async {
      final h = _Harness(_newVault());
      h.port.openFile = null;
      expect(await h.errorOf('UpdateAddonSettings', [null, 1]), kprpcNoDatabaseOpenMessage);
    });
  });

  group('log output', () {
    test('no field value, password or setting value is logged by the writes', () async {
      const secretTitle = 'SECRET-TITLE-5521';
      const secretPassword = 'SECRET-PASSWORD-5522';
      const secretUser = 'SECRET-USER-5523';
      const secretSetting = 'SECRET-SETTING-5524';
      const secretUrl = 'https://secret-host-5525.example.com/';

      final logs = <String>[];
      void capture(OutputEvent event) => logs.addAll(event.lines);
      Logger.addOutputListener(capture);
      addTearDown(() => Logger.removeOutputListener(capture));

      final file = _newVault();
      final entry = _entryIn(file, 'before');
      final h = _Harness(file);
      await h.send('AddEntry', [
        _entry2(
          title: secretTitle,
          urls: [secretUrl],
          fields: [_field('UserName', secretUser), _field('Password', secretPassword)],
        ),
        null,
        '',
      ]);
      await h.send('UpdateEntry', [
        _entry2(title: secretTitle, urls: [secretUrl], fields: [_field('Password', secretPassword)]),
        _hex(entry),
        1,
        '/x',
      ]);
      // Over the 250,000 character warning, so Kee Vault logs its warning line (with the length, never the values)
      await h.send('UpdateAddonSettings', [
        {'k': secretSetting, 'padding': 'x' * 260000},
        3,
      ]);
      await h.send('AddEntry', [_entry2(title: secretTitle), '00000000000000000000000000000001', '']);

      final joined = logs.join('\n');
      expect(joined, contains('characters'), reason: 'the warning about the size is logged, so the capture works');
      for (final secret in [secretTitle, secretPassword, secretUser, secretSetting, secretUrl]) {
        expect(joined.contains(secret), isFalse, reason: 'a log line contains a value');
      }
    });
  });

  group('the write queue error texts', () {
    test('the three messages are the ones the extension shows', () {
      expect(kprpcNoDatabaseOpenMessage, 'No database is open.');
      expect(kprpcVaultBusyMessage, 'Kee Vault is busy. Please try again.');
      expect(kprpcEntryBeingEditedMessage, 'Kee Vault is busy: the entry is being edited. Please try again.');
    });
  });
}
