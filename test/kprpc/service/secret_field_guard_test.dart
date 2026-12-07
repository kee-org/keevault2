import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/kprpc/jsonrpc/dispatcher.dart';
import 'package:keevault/kprpc/placeholders/placeholder_resolver.dart';
import 'package:keevault/kprpc/service/kdbx_to_dto.dart';
import 'package:keevault/kprpc/service/kprpc_service.dart';
import 'package:keevault/kprpc/service/secret_field_guard.dart';
import 'package:keevault/kprpc/service/vault_port.dart';

import '../matching/test_suffix_rules.dart';
import 'fake_vault_port.dart';

// P1.2: a passkey private key (KPEX_PASSKEY_PRIVATE_KEY_PEM) is never sent to the browser extension, through any
// KeePassRPC method, on either transport, by any field configuration. The key below is random bytes, not a key.
// Run with: flutter test test/kprpc/service/secret_field_guard_test.dart

const _keyBody =
    'Ya6TRz8dqaPKRTgSMShKGfh2JPMsYKEtfEVeCLo0qunbwDvRAPIgLe12FoatQO+/UIUyH3RElatE0DGccx4Kn1YWExaXTnHQKctlxYb52aqyseHJJ0JZUoHkmSDsNyGZq003U4/6QfEgcRRGB8fKaBo+aOqg2hrZC7z/CKADnFhrfOSpWuao';

String _pemOf(String body) {
  final lines = <String>[];
  for (var i = 0; i < body.length; i += 64) {
    lines.add(body.substring(i, i + 64 < body.length ? i + 64 : body.length));
  }
  return ['-----BEGIN PRIVATE KEY-----', ...lines, '-----END PRIVATE KEY-----'].join('\n');
}

final String _pem = _pemOf(_keyBody);

/// A 40-character part of the key body, as a custom string might copy it.
final String _window = _keyBody.substring(60, 100);

const _url = 'https://example.com/login';
const _passkeyTitle = 'Passkey login';
const _ordinaryTitle = 'Ordinary login';
const _templatedTitle = 'Templated user';
const _dbIdentity = KprpcDatabaseIdentity(fileName: 'keevault:p12', name: 'P1.2 vault');
const _dtoV2WithIcons = ['KPRPC_FEATURE_DTO_V2', 'KPRPC_FEATURE_ICON_REFERENCES'];

/// A vault with a passkey entry, which holds the strings a KeePassXC passkey does, and an ordinary entry. Both have the
/// same URL, so FindEntries returns both. The configurations are set by the tests with [_configure].
KdbxFile _vault({Map<String, String> passkeyExtra = const {}, String passkeyPassword = 'pw-passkey'}) {
  final file = KdbxFormat(
    null,
    null,
  ).create(Credentials(ProtectedValue.fromString('pw')), 'P1.2 vault', header: KdbxHeader.createV3());
  _addEntry(file, _passkeyTitle, {
    'UserName': 'alice',
    'Password': passkeyPassword,
    'KPEX_PASSKEY_USERNAME': 'alice',
    'KPEX_PASSKEY_RELYING_PARTY': 'example.com',
    'KPEX_PASSKEY_CREDENTIAL_ID': 'Y3JlZGVudGlhbA',
    'KPEX_PASSKEY_PRIVATE_KEY_PEM': _pem,
    ...passkeyExtra,
  });
  _addEntry(file, _ordinaryTitle, {'UserName': 'alice', 'Password': 'hunter2', 'Note': 'hello'});
  file.onSaved();
  return file;
}

KdbxEntry _addEntry(KdbxFile file, String title, Map<String, String> strings) {
  final entry = KdbxEntry.create(file, file.body.rootGroup)
    ..setString(KdbxKeyCommon.TITLE, PlainValue(title))
    ..setString(KdbxKeyCommon.URL, PlainValue(_url));
  for (final kv in strings.entries) {
    entry.setString(KdbxKey(kv.key), ProtectedValue.fromString(kv.value));
  }
  file.body.rootGroup.addEntry(entry);
  return entry;
}

KdbxEntry _entryTitled(KdbxFile file, String title) =>
    file.body.rootGroup.entries.values.singleWhere((e) => e.getString(KdbxKeyCommon.TITLE)?.getText() == title);

/// Stores the field configuration [fields] on [entry] through kdbx.dart's setter, as the app does.
void _configure(KdbxEntry entry, List<Map<String, dynamic>> fields) {
  entry.browserSettings = BrowserEntrySettings.fromMap({
    'matcherConfigs': [
      {'matcherType': 'Url', 'urlMatchMethod': 'Domain'},
    ],
    'fields': fields,
  }, minimumMatchAccuracy: MatchAccuracy.Domain);
}

Map<String, dynamic> _field(String valuePath, {String? value, String handling = 'Enabled'}) => {
  'name': valuePath,
  'valuePath': valuePath,
  'value': value,
  'page': 1,
  'type': 'Text',
  'placeholderHandling': handling,
};

/// One dispatcher with the service registered on it.
class _Server {
  _Server(this.port) {
    service = KprpcService(
      port,
      standardIconsBase64: const <String>[],
      suffixRules: kTestSuffixRules,
      uuidGenerator: () => 'RND-${++_counter}',
    );
    service.registerOn(dispatcher);
  }

  final FakeKprpcVaultPort port;
  late final KprpcService service;
  final KprpcDispatcher dispatcher = KprpcDispatcher();
  int _counter = 0;

  /// The reply text for one request, on the given transport.
  Future<String> send(
    String method,
    List<Object?> params, {
    KprpcSessionKind session = KprpcSessionKind.websocket,
    List<String> features = _dtoV2WithIcons,
  }) async {
    final text = await dispatcher.handle(
      jsonEncode({'id': 1, 'method': method, 'params': params}),
      KprpcCallContext(features: features, sessionKind: session),
    );
    expect(text, isNotNull, reason: '$method was answered');
    return text!;
  }

  /// The parsed `result` of a request that must succeed.
  Future<Object?> result(
    String method,
    List<Object?> params, {
    KprpcSessionKind session = KprpcSessionKind.websocket,
  }) async {
    final reply = jsonDecode(await send(method, params, session: session)) as Map<String, dynamic>;
    expect(reply.containsKey('error'), isFalse, reason: '$method failed: ${jsonEncode(reply)}');
    return reply['result'];
  }
}

/// Fails when [text] holds a PEM armour line, or any 40-character part of the key body, with or without the line breaks
/// of a PEM copy. The text is what the transport would send.
void _expectNoKeyMaterial(String text) {
  expect(text.toUpperCase().contains('PRIVATE KEY'), isFalse, reason: 'a PEM header is in the reply');
  final compact = text.replaceAll(RegExp(r'\\n|\s'), '');
  for (var i = 0; i + 40 <= _keyBody.length; i++) {
    final part = _keyBody.substring(i, i + 40);
    expect(text.contains(part) || compact.contains(part), isFalse, reason: 'a part of the key is in the reply');
  }
}

/// Every map in a decoded reply, at any depth.
void _walk(Object? node, void Function(Map<String, dynamic> map) visit) {
  if (node is Map<String, dynamic>) {
    visit(node);
    for (final value in node.values) {
      _walk(value, visit);
    }
  } else if (node is List) {
    for (final item in node) {
      _walk(item, visit);
    }
  }
}

/// The entries of a FindEntries reply, by title.
Map<String, dynamic> _entryNamed(Object? entries, String title) {
  return (entries as List<dynamic>).cast<Map<String, dynamic>>().singleWhere((e) => e['title'] == title);
}

List<Map<String, dynamic>> _fieldsOf(Map<String, dynamic> entry) {
  return [for (final f in (entry['fields'] as List<dynamic>? ?? const <dynamic>[])) f as Map<String, dynamic>];
}

/// Every field of the passkey entries in the reply (the passkey and the templated username, which the tests configure to
/// reach the key) has an empty `resolvedValue`. A `value` that is a template for the key is empty too. Other fields,
/// such as Kee's default username field of an entry with no configuration, are not checked here.
void _expectKeyFieldsBlank(Object? reply) {
  var entries = 0;
  _walk(reply, (map) {
    final title = map['title'];
    if (title != _passkeyTitle && title != _templatedTitle) return;
    if (!map.containsKey('fields')) return;
    entries++;
    for (final field in _fieldsOf(map)) {
      expect(field['resolvedValue'] ?? '', '', reason: 'resolvedValue of ${field['valuePath']}');
      final raw = field['value'] as String?;
      if (raw != null && templateMentionsPrivateKey(raw)) {
        expect(raw, '', reason: 'value of ${field['valuePath']}');
      }
    }
  });
  expect(entries, greaterThan(0), reason: 'the reply has the passkey entry to check');
}

void main() {
  setUpAll(() => KdbxFormat.dartWebWorkaround = kIsWeb);

  group('secret_field_guard', () {
    test('names: the private key is recognised in any case, and only that string', () {
      expect(isPrivateKeyFieldName('KPEX_PASSKEY_PRIVATE_KEY_PEM'), isTrue);
      expect(isPrivateKeyFieldName('kpex_passkey_private_key_pem'), isTrue);
      expect(isPrivateKeyFieldName('KPEX_PASSKEY_USERNAME'), isFalse);
      expect(isPrivateKeyFieldName('Password'), isFalse);
      expect(isPasskeyFieldName('KPEX_PASSKEY_CREDENTIAL_ID'), isTrue);
      expect(isPasskeyFieldName('Passkey'), isFalse);
    });

    test('V2-C6: every KPEX_PASSKEY_PRIVATE name is a secret, in any case, with or without a separator', () {
      expect(isPrivateKeyFieldName('KPEX_PASSKEY_PRIVATE_PRF_SECRET'), isTrue);
      expect(isPrivateKeyFieldName('kpex_passkey_private_prf_secret'), isTrue);
      expect(isPrivateKeyFieldName('KPEX_PASSKEY_PRIVATEX'), isTrue);
      expect(isPrivateKeyFieldName('kpex_passkey_privatex'), isTrue);
      expect(isPrivateKeyFieldName('KPEX_PASSKEY_PRIVATE'), isTrue);
      expect(isPrivateKeyFieldName('KPEX_PASSKEY_PRIVATE_KEY_PEM'), isTrue);
      expect(isPrivateKeyFieldName('KPEX_PASSKEY_CREDENTIAL_ID'), isFalse);
      expect(isPrivateKeyFieldName('KPEX_PASSKEY_RELYING_PARTY'), isFalse);
      expect(isPrivateKeyFieldName('KPEX_PASSKEY_USERNAME'), isFalse);
      expect(isPrivateKeyFieldName('KPEX_PASSKEY_FLAG_BE'), isFalse);
      expect(templateMentionsPrivateKey('{S:KPEX_PASSKEY_PRIVATE_PRF_SECRET}'), isTrue);
      expect(templateMentionsPrivateKey('{s:kpex_passkey_privatex}'), isTrue);
    });

    test('V2-C6: the body of any KPEX_PASSKEY_PRIVATE string is withheld from an output, and no other string is', () {
      const otherBody = 'QUJDREVGR0hJSktMTU5PUFFSU1RVVldYWVphYmNkZWZnaGlqa2xtbm9wcXJzdHV2d3h5ejAxMjM0NTY3ODk';
      for (final name in [
        'KPEX_PASSKEY_PRIVATE_PRF_SECRET',
        'kpex_passkey_private_prf_secret',
        'KPEX_PASSKEY_PRIVATEX',
      ]) {
        final file = _vault(passkeyExtra: {name: _pemOf(otherBody)});
        final passkey = _entryTitled(file, _passkeyTitle);
        expect(withoutKeyMaterial(passkey, otherBody.substring(5, 45)), '', reason: '$name: a window');
        expect(filterOutput(passkey, 'copied ${otherBody.substring(0, 50)}'), '', reason: '$name: the whole body');
        expect(filterOutput(passkey, 'alice'), 'alice', reason: '$name: an ordinary value');
      }
      // A passkey string that is not a secret is not searched for key material: its value passes.
      final file = _vault(passkeyExtra: {'KPEX_PASSKEY_NOTE': otherBody});
      expect(filterOutput(_entryTitled(file, _passkeyTitle), otherBody.substring(5, 45)), otherBody.substring(5, 45));
    });

    test('templates: any reference to the private key, wrapped or not, in any case', () {
      expect(templateMentionsPrivateKey('{S:KPEX_PASSKEY_PRIVATE_KEY_PEM}'), isTrue);
      expect(templateMentionsPrivateKey('{s:kpex_passkey_private_key_pem}'), isTrue);
      expect(templateMentionsPrivateKey('{T-CONV:/{S:KPEX_PASSKEY_PRIVATE_KEY_PEM}/Base64/}'), isTrue);
      expect(templateMentionsPrivateKey('{S:Alias}'), isFalse);
      expect(templateMentionsPrivateKey('{USERNAME}'), isFalse);
    });

    test('pemBodyOf: the body without armour lines or whitespace', () {
      expect(pemBodyOf(_pem), _keyBody);
      expect(pemBodyOf('-----BEGIN PRIVATE KEY-----\r\nAAAA BBBB\r\n-----END PRIVATE KEY-----'), 'AAAABBBB');
    });

    test('filterOutput: ordinary values pass through unchanged', () {
      final file = _vault();
      final ordinary = _entryTitled(file, _ordinaryTitle);
      final passkey = _entryTitled(file, _passkeyTitle);
      expect(filterOutput(ordinary, 'hunter2'), 'hunter2');
      expect(filterOutput(ordinary, ''), '');
      // An entry with a key still passes values that do not contain any of it.
      expect(filterOutput(passkey, 'alice'), 'alice');
    });

    test('filterOutput: a PEM header, from any entry, gives an empty value', () {
      final file = _vault();
      final ordinary = _entryTitled(file, _ordinaryTitle);
      expect(filterOutput(ordinary, _pem), '');
      expect(filterOutput(ordinary, 'a private key is here'), '');
    });

    test(
      'filterOutput: a 40-character window of the entry\'s key gives an empty value, a key with line breaks too',
      () {
        final file = _vault();
        final passkey = _entryTitled(file, _passkeyTitle);
        expect(filterOutput(passkey, _window), '');
        expect(filterOutput(passkey, 'copied: $_window!'), '');
        expect(
          filterOutput(passkey, _keyBody.substring(10, 120).replaceAllMapped(RegExp(r'.{30}'), (m) => '${m[0]}\n')),
          '',
        );
      },
    );

    test('filterOutput: a key of another entry is not used, only the entry\'s own key is', () {
      final file = _vault();
      final ordinary = _entryTitled(file, _ordinaryTitle);
      expect(filterOutput(ordinary, _window), _window);
    });
  });

  group('P1.2 placeholders and field configurations', () {
    test('a field whose valuePath names the private key is not returned, in any case', () async {
      final file = _vault();
      _configure(_entryTitled(file, _passkeyTitle), [
        _field('KPEX_PASSKEY_PRIVATE_KEY_PEM'),
        _field('kpex_passkey_private_key_pem'),
      ]);
      final text = await _Server(FakeKprpcVaultPort(openFile: file, identity: _dbIdentity)).send('FindEntries', [
        [_url],
        false,
        '',
        '',
        '',
        '',
      ]);
      _expectNoKeyMaterial(text);
      final passkey = _entryNamed(jsonDecode(text)['result'], _passkeyTitle);
      expect(_fieldsOf(passkey), isEmpty, reason: 'the fields that name the key are left out');
    });

    test('{S:KPEX_PASSKEY_PRIVATE_KEY_PEM} and its mixed-case forms resolve to an empty value', () async {
      final file = _vault();
      _configure(_entryTitled(file, _passkeyTitle), [
        _field('.', value: '{S:KPEX_PASSKEY_PRIVATE_KEY_PEM}'),
        _field('.', value: '{s:kpex_passkey_private_key_pem}'),
        _field('.', value: '{S:Kpex_Passkey_Private_Key_Pem}', handling: 'Disabled'),
      ]);
      final text = await _Server(FakeKprpcVaultPort(openFile: file, identity: _dbIdentity)).send('FindEntries', [
        [_url],
        false,
        '',
        '',
        '',
        '',
      ]);
      _expectNoKeyMaterial(text);
      final passkey = _entryNamed(jsonDecode(text)['result'], _passkeyTitle);
      expect(_fieldsOf(passkey), hasLength(3));
      _expectKeyFieldsBlank(passkey);
    });

    test('an indirection through a custom string does not expand the key', () async {
      final file = _vault(passkeyExtra: {'Alias': '{S:KPEX_PASSKEY_PRIVATE_KEY_PEM}'});
      _configure(_entryTitled(file, _passkeyTitle), [_field('.', value: '{S:Alias}'), _field('Alias')]);
      final text = await _Server(FakeKprpcVaultPort(openFile: file, identity: _dbIdentity)).send('FindEntries', [
        [_url],
        false,
        '',
        '',
        '',
        '',
      ]);
      _expectNoKeyMaterial(text);
      final passkey = _entryNamed(jsonDecode(text)['result'], _passkeyTitle);
      expect(_fieldsOf(passkey), hasLength(2));
      _expectKeyFieldsBlank(passkey);
    });

    test('a REF to an entry whose Password is {S:KPEX_PASSKEY_PRIVATE_KEY_PEM} gives no key material', () async {
      final file = _vault(passkeyPassword: '{S:KPEX_PASSKEY_PRIVATE_KEY_PEM}');
      final passkey = _entryTitled(file, _passkeyTitle);
      _configure(_entryTitled(file, _ordinaryTitle), [_field('.', value: '{REF:P@I:${kprpcUuidHex(passkey.uuid)}}')]);
      final text = await _Server(FakeKprpcVaultPort(openFile: file, identity: _dbIdentity)).send('FindEntries', [
        [_url],
        false,
        '',
        '',
        '',
        '',
      ]);
      _expectNoKeyMaterial(text);
      final ordinary = _entryNamed(jsonDecode(text)['result'], _ordinaryTitle);
      expect(_fieldsOf(ordinary).single['resolvedValue'], '');
    });

    test('a REF to the key itself, through the custom string name, gives no key material', () async {
      final file = _vault();
      final passkey = _entryTitled(file, _passkeyTitle);
      _configure(passkey, [_field('.', value: '{REF:P@I:${kprpcUuidHex(passkey.uuid)}}')]);
      // The passkey entry's Password is a template for the key.
      passkey.setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('{S:KPEX_PASSKEY_PRIVATE_KEY_PEM}'));
      final text = await _Server(FakeKprpcVaultPort(openFile: file, identity: _dbIdentity)).send('FindEntries', [
        [_url],
        false,
        '',
        '',
        '',
        '',
      ]);
      _expectNoKeyMaterial(text);
      expect(_fieldsOf(_entryNamed(jsonDecode(text)['result'], _passkeyTitle)).single['resolvedValue'], '');
    });

    test('{T-CONV:/{S:KPEX_PASSKEY_PRIVATE_KEY_PEM}/Base64/} gives no key material (T-CONV is not expanded)', () async {
      final file = _vault();
      _configure(_entryTitled(file, _passkeyTitle), [
        _field('.', value: '{T-CONV:/{S:KPEX_PASSKEY_PRIVATE_KEY_PEM}/Base64/}'),
      ]);
      final text = await _Server(FakeKprpcVaultPort(openFile: file, identity: _dbIdentity)).send('FindEntries', [
        [_url],
        false,
        '',
        '',
        '',
        '',
      ]);
      _expectNoKeyMaterial(text);
      expect(_fieldsOf(_entryNamed(jsonDecode(text)['result'], _passkeyTitle)).single['resolvedValue'], '');
    });

    test('a custom string holding a 40-character part of the key, or the words PRIVATE KEY, is withheld', () async {
      final file = _vault(passkeyExtra: {'Backup': _window, 'Hint': 'The PRIVATE KEY is in this entry'});
      _configure(_entryTitled(file, _passkeyTitle), [_field('Backup'), _field('Hint')]);
      final text = await _Server(FakeKprpcVaultPort(openFile: file, identity: _dbIdentity)).send('FindEntries', [
        [_url],
        false,
        '',
        '',
        '',
        '',
      ]);
      _expectNoKeyMaterial(text);
      final passkey = _entryNamed(jsonDecode(text)['result'], _passkeyTitle);
      expect(_fieldsOf(passkey), hasLength(2));
      _expectKeyFieldsBlank(passkey);
    });

    test('a field whose literal value is the PEM is withheld, as the raw value and as the resolved value', () async {
      final file = _vault();
      _configure(_entryTitled(file, _passkeyTitle), [
        _field('.', value: _pem, handling: 'Disabled'),
        _field('.', value: _pem, handling: 'Enabled'),
      ]);
      final text = await _Server(FakeKprpcVaultPort(openFile: file, identity: _dbIdentity)).send('FindEntries', [
        [_url],
        false,
        '',
        '',
        '',
        '',
      ]);
      _expectNoKeyMaterial(text);
      _expectKeyFieldsBlank(_entryNamed(jsonDecode(text)['result'], _passkeyTitle));
    });

    test('ordinary fields and templates, and the other passkey strings, are unchanged', () async {
      final file = _vault();
      _configure(_entryTitled(file, _ordinaryTitle), [
        _field('.', value: '{USERNAME}'),
        _field('.', value: '{PASSWORD}'),
        _field('.', value: '{S:Note}'),
        _field('.', value: '{TITLE}'),
      ]);
      _configure(_entryTitled(file, _passkeyTitle), [
        _field('KPEX_PASSKEY_USERNAME'),
        _field('KPEX_PASSKEY_RELYING_PARTY'),
        _field('.', value: '{S:KPEX_PASSKEY_USERNAME}'),
      ]);
      final text = await _Server(FakeKprpcVaultPort(openFile: file, identity: _dbIdentity)).send('FindEntries', [
        [_url],
        false,
        '',
        '',
        '',
        '',
      ]);
      _expectNoKeyMaterial(text);
      final result = jsonDecode(text)['result'];
      expect(_fieldsOf(_entryNamed(result, _ordinaryTitle)).map((f) => f['resolvedValue']).toList(), [
        'alice',
        'hunter2',
        'hello',
        _ordinaryTitle,
      ]);
      expect(_fieldsOf(_entryNamed(result, _passkeyTitle)).map((f) => f['resolvedValue']).toList(), [
        'alice',
        'example.com',
        'alice',
      ]);
    });
  });

  group('V2-C6 other passkey secrets on FindEntries', () {
    test('a field that names or templates KPEX_PASSKEY_PRIVATE_PRF_SECRET gives no secret, in any case', () async {
      const prfSecret = 'prf-secret-value-7f3a9c';
      final file = _vault(passkeyExtra: {'KPEX_PASSKEY_PRIVATE_PRF_SECRET': prfSecret});
      _configure(_entryTitled(file, _passkeyTitle), [
        _field('KPEX_PASSKEY_PRIVATE_PRF_SECRET'),
        _field('kpex_passkey_privatex'),
        _field('.', value: '{S:KPEX_PASSKEY_PRIVATE_PRF_SECRET}'),
        _field('.', value: '{s:kpex_passkey_private_prf_secret}', handling: 'Disabled'),
      ]);
      final text = await _Server(FakeKprpcVaultPort(openFile: file, identity: _dbIdentity)).send('FindEntries', [
        [_url],
        false,
        '',
        '',
        '',
        '',
      ]);
      expect(text, isNot(contains(prfSecret)));
      _expectNoKeyMaterial(text);
      final passkey = _entryNamed(jsonDecode(text)['result'], _passkeyTitle);
      expect(_fieldsOf(passkey), hasLength(2), reason: 'the two fields that name a secret are left out');
      _expectKeyFieldsBlank(passkey);
    });
  });

  group('P1.2 every entry-returning method, on both transports', () {
    KdbxFile leakyVault() {
      final file = _vault(passkeyExtra: {'Alias': '{S:KPEX_PASSKEY_PRIVATE_KEY_PEM}', 'Backup': _window});
      final passkey = _entryTitled(file, _passkeyTitle);
      // The passkey's Password is a template for the key, so a REF to it is a way to reach the key.
      passkey.setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString('{S:KPEX_PASSKEY_PRIVATE_KEY_PEM}'));
      // Every way found to reach the key, plus the templated username used by the light form.
      _configure(passkey, [
        _field('KPEX_PASSKEY_PRIVATE_KEY_PEM'),
        _field('.', value: '{S:KPEX_PASSKEY_PRIVATE_KEY_PEM}'),
        _field('.', value: '{s:kpex_passkey_private_key_pem}', handling: 'Disabled'),
        _field('.', value: '{T-CONV:/{S:KPEX_PASSKEY_PRIVATE_KEY_PEM}/Base64/}'),
        _field('.', value: '{S:Alias}'),
        _field('Alias'),
        _field('Backup'),
        _field('.', value: _pem, handling: 'Disabled'),
        _field('.', value: '{REF:P@I:${kprpcUuidHex(passkey.uuid)}}'),
      ]);
      _addEntry(file, 'Templated user', {'UserName': '{S:KPEX_PASSKEY_PRIVATE_KEY_PEM}', 'Password': 'x'});
      _configure(_entryTitled(file, 'Templated user'), [_field('UserName')]);
      return file;
    }

    for (final session in [KprpcSessionKind.websocket, KprpcSessionKind.event]) {
      test('FindEntries (full), $session transport: no key material, no key field', () async {
        final server = _Server(FakeKprpcVaultPort(openFile: leakyVault(), identity: _dbIdentity));
        final text = await server.send('FindEntries', [
          [_url],
          false,
          '',
          '',
          '',
          '',
        ], session: session);
        _expectNoKeyMaterial(text);
        final result = jsonDecode(text)['result'];
        _expectKeyFieldsBlank(result);
        expect(
          _fieldsOf(_entryNamed(result, _passkeyTitle)).every((f) => f['valuePath'] != 'KPEX_PASSKEY_PRIVATE_KEY_PEM'),
          isTrue,
        );
      });

      test('AllDatabases with full details, $session transport: no key material', () async {
        final server = _Server(FakeKprpcVaultPort(openFile: leakyVault(), identity: _dbIdentity));
        final text = await server.send('AllDatabases', [true], session: session);
        _expectNoKeyMaterial(text);
        _expectKeyFieldsBlank(jsonDecode(text));
      });

      test('AllDatabases with light details, $session transport: no key material in usernames', () async {
        final server = _Server(FakeKprpcVaultPort(openFile: leakyVault(), identity: _dbIdentity));
        final text = await server.send('AllDatabases', [false], session: session);
        _expectNoKeyMaterial(text);
        var templatedUsername = 0;
        _walk(jsonDecode(text), (map) {
          if (map['title'] == 'Templated user') {
            templatedUsername++;
            expect(map['usernameValue'], '', reason: 'the templated username is empty');
          }
        });
        expect(templatedUsername, 1);
      });

      test('AllDatabasesAndIcons, $session transport: no key material', () async {
        final server = _Server(FakeKprpcVaultPort(openFile: leakyVault(), identity: _dbIdentity));
        final text = await server.send('AllDatabasesAndIcons', [true], session: session);
        _expectNoKeyMaterial(text);
      });
    }

    test('UpdateEntry replies with the entry, and that reply has no key material', () async {
      final file = _vault();
      final passkey = _entryTitled(file, _passkeyTitle);
      final server = _Server(FakeKprpcVaultPort(openFile: file, identity: _dbIdentity));
      final text = await server.send('UpdateEntry', [
        {
          'title': _passkeyTitle,
          'urls': [_url],
          'fields': [
            _field('KPEX_PASSKEY_PRIVATE_KEY_PEM'),
            _field('.', value: '{S:KPEX_PASSKEY_PRIVATE_KEY_PEM}'),
            _field('.', value: _pem, handling: 'Disabled'),
          ],
        },
        kprpcUuidHex(passkey.uuid),
        4,
        '/x',
      ]);
      _expectNoKeyMaterial(text);
      _expectKeyFieldsBlank(jsonDecode(text)['result']);
    });

    test('free-text search does not match on the private key', () async {
      final file = _vault();
      final server = _Server(FakeKprpcVaultPort(openFile: file, identity: _dbIdentity));
      // The only place this part of the key is stored is the passkey string, which the search leaves out.
      final found = await server.result('FindEntries', [<String>[], false, '', '', _window, '']);
      expect(found, isEmpty, reason: 'a part of the key does not find the entry');

      // The ordinary search still works.
      final ordinary = await server.result('FindEntries', [<String>[], false, '', '', 'Ordinary', '']);
      expect((ordinary as List<dynamic>).map((e) => (e as Map<String, dynamic>)['title']), [_ordinaryTitle]);
    });

    test('a REF search with @O does not test the private key', () {
      final file = _vault();
      final ordinary = _entryTitled(file, _ordinaryTitle);
      final template = '{REF:P@O:$_window}';
      expect(PlaceholderResolver(file).resolve(template, ordinary), template);
      // The same search for text that the passkey entry does hold, outside its key, still finds it.
      expect(PlaceholderResolver(file).resolve('{REF:P@O:pw-passkey}', ordinary), 'pw-passkey');
    });
  });

  group('P1.2 shared placeholder resolver', () {
    // The resolver also serves the SSH agent (passphrase lookup), so only key material is withheld there. The words
    // "private key" in an ordinary value are only withheld at the KeePassRPC output (filterOutput).
    test('a placeholder value that merely mentions "private key" still resolves', () {
      final file = _vault();
      final ordinary = _entryTitled(file, _ordinaryTitle);
      ordinary.setString(KdbxKey('Hint'), ProtectedValue.fromString('my Private Key passphrase'));
      expect(PlaceholderResolver(file).resolve('{S:Hint}', ordinary), 'my Private Key passphrase');
    });
  });
}
