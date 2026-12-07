import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
// forceSetUuid is the only way to give an entry a fixed UUID; it is not exported.
import 'package:kdbx/src/kdbx_object.dart' show KdbxObjectInternal;
import 'package:keevault/kprpc/placeholders/placeholder_resolver.dart';

import 'placeholder_resolver_vectors.g.dart';

// The vectors are generated from kdbx-placeholders' main.ts by
// tool/kprpc_placeholders/generate_vectors.js (see that script for the exclusions).
// The explicit tests below cover what kdbx-placeholders' tests/main.test.ts checks
// that is not in the vectors, and the behaviour this port deliberately does not share.

// KDBX 3: the default KDBX 4.1 header writes a 64-bit integer, which dart2js cannot do.
const _refTargetUuid = '0F1E2D3C4B5A69788796A5B4C3D2E1F1';

KdbxFile _newFile() =>
    KdbxFormat().create(Credentials(ProtectedValue.fromString('test')), 'placeholders', header: KdbxHeader.createV3());

Uint8List _hexToBytes(String hex) {
  final bytes = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < bytes.length; i++) {
    bytes[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return bytes;
}

KdbxEntry _addEntry(
  KdbxFile file, {
  String? uuidHex,
  required Map<String, String> fields,
  Set<String> protectedFields = const {'Password'},
  KdbxGroup? group,
}) {
  final parent = group ?? file.body.rootGroup;
  final entry = KdbxEntry.create(file, parent);
  if (uuidHex != null) {
    entry.forceSetUuid(KdbxUuid.fromBytes(_hexToBytes(uuidHex)));
  }
  fields.forEach((name, value) {
    entry.setString(
      KdbxKey(name),
      protectedFields.contains(name) ? ProtectedValue.fromString(value) : PlainValue(value),
    );
  });
  parent.addEntry(entry);
  return entry;
}

void main() {
  setUpAll(() => KdbxFormat.dartWebWorkaround = kIsWeb);

  group('kdbx-placeholders vectors (generated)', () {
    late KdbxFile file;
    late List<KdbxEntry> entries;
    late PlaceholderResolver resolver;

    setUp(() {
      file = _newFile();
      entries = [
        for (final spec in placeholderVectorEntries)
          _addEntry(file, uuidHex: spec['uuid'] as String, fields: spec['fields'] as Map<String, String>),
      ];
      resolver = PlaceholderResolver(file);
    });

    for (var i = 0; i < placeholderVectors.length; i++) {
      final vector = placeholderVectors[i];
      final text = vector['text'] as String;
      final expected = vector['expected'] as String;
      final index = vector['entry'] as int;
      test('vector $i: ${text.replaceAll('\n', r'\n')} on entry $index', () {
        expect(resolver.resolve(text, entries[index]), expected);
        expect(resolver.dereference(text, entries[index]), expected);
      });
    }
  });

  group('kdbx-placeholders tests/main.test.ts (ported by hand)', () {
    late KdbxFile file;
    late List<KdbxEntry> entries;
    late PlaceholderResolver resolver;

    setUp(() {
      file = _newFile();
      entries = [
        _addEntry(
          file,
          uuidHex: 'A1B2C3D4E5F60718293A4B5C6D7E8F90',
          fields: {
            'Title': 'Sample Title',
            'UserName': 'UserX',
            'URL': 'http://keepass.info/',
            'Notes': 'Some notes',
            'Password': 'Some password',
            'emailAddress': 'something@keepass.info',
          },
        ),
        _addEntry(
          file,
          uuidHex: '0F1E2D3C4B5A69788796A5B4C3D2E1F0',
          fields: {
            'Title': 'Sample Title2',
            'UserName': 'UserX2',
            'URL': 'http://keepass.info/2',
            'Notes': 'Some notes2',
            'Password': 'Some password2',
            'emailAddress': 'something2@keepass.info',
          },
        ),
        _addEntry(
          file,
          uuidHex: '5E6F7A8B9C0D1E2F3A4B5C6D7E8F9A0B',
          fields: {
            'Title': 'Sample Title3',
            'UserName': 'UserX3',
            'URL': 'http://keepass.info:1234/3',
            'Notes': 'Some notes3',
            'Password': 'Some password3',
            'emailAddress': 'something3@keepass.info',
          },
        ),
        _addEntry(
          file,
          uuidHex: '9A8B7C6D5E4F30211FEDCBA098765432',
          fields: {
            'Title': 'Sample Title4',
            'UserName': '{REF:U@I:0F1E2D3C4B5A69788796A5B4C3D2E1F0}',
            'URL': 'https://urluser:urlpass@keepass.info/4?s=1',
            'Notes': 'Some notes4',
            'Password': '{REF:P@I:0F1E2D3C4B5A69788796A5B4C3D2E1F0}',
            'emailAddress': 'something4@keepass.info',
          },
        ),
      ];
      resolver = PlaceholderResolver(file);
    });

    test('resolve title, username, url, notes, password', () {
      expect(resolver.resolve('{TITLE}', entries[0]), 'Sample Title');
      expect(resolver.resolve('{USERNAME}', entries[0]), 'UserX');
      expect(resolver.resolve('{URL}', entries[0]), 'http://keepass.info/');
      expect(resolver.resolve('{NOTES}', entries[0]), 'Some notes');
      expect(resolver.resolve('{PASSWORD}', entries[0]), 'Some password');
    });

    test('resolve url without scheme name', () {
      expect(resolver.resolve('{URL:RMVSCM}', entries[3]), 'urluser:urlpass@keepass.info/4?s=1');
    });

    test('resolve url scheme, host, port (implicit and explicit), path, query, userinfo', () {
      expect(resolver.resolve('{URL:SCM}', entries[3]), 'https');
      expect(resolver.resolve('{URL:HOST}', entries[3]), 'keepass.info');
      expect(resolver.resolve('{URL:PORT}', entries[2]), '1234');
      expect(resolver.resolve('{URL:PORT}', entries[3]), '443');
      expect(resolver.resolve('{URL:PATH}', entries[3]), '/4');
      expect(resolver.resolve('{URL:QUERY}', entries[3]), '?s=1');
      expect(resolver.resolve('{URL:USERINFO}', entries[3]), 'urluser:urlpass');
      expect(resolver.resolve('{URL:USERNAME}', entries[3]), 'urluser');
      expect(resolver.resolve('{URL:PASSWORD}', entries[3]), 'urlpass');
    });

    test('not be case-sensitive for local names', () {
      expect(resolver.resolve('{noTes}', entries[0]), 'Some notes');
    });

    test('return the expression back if not able to evaluate', () {
      expect(resolver.resolve('{sdaads}', entries[0]), '{sdaads}');
    });

    test('support a custom field name', () {
      expect(resolver.resolve('{S:EmailAddress}', entries[0]), 'something@keepass.info');
    });

    test('resolve wanted fields by UUID in upper, lower and mixed case', () {
      const id = '0F1E2D3C4B5A69788796A5B4C3D2E1F0';
      expect(resolver.resolve('{REF:T@I:$id}', entries[0]), 'Sample Title2');
      expect(resolver.resolve('{REF:T@I:${id.toLowerCase()}}', entries[0]), 'Sample Title2');
      expect(resolver.resolve('{REF:T@I:0f1E2d3C4b5A69788796a5B4c3D2e1F0}', entries[0]), 'Sample Title2');
      expect(resolver.resolve('{REF:I@I:$id}', entries[0]), id);
    });

    test('search in title, username, url, notes, custom strings and id', () {
      expect(resolver.resolve('{REF:I@T:Sample Title2}', entries[0]), '0F1E2D3C4B5A69788796A5B4C3D2E1F0');
      expect(resolver.resolve('{REF:I@U:UserX2}', entries[0]), '0F1E2D3C4B5A69788796A5B4C3D2E1F0');
      expect(resolver.resolve('{REF:I@A:keepass.info/2}', entries[0]), '0F1E2D3C4B5A69788796A5B4C3D2E1F0');
      expect(resolver.resolve('{REF:I@N:Some notes2}', entries[0]), '0F1E2D3C4B5A69788796A5B4C3D2E1F0');
      expect(resolver.resolve('{REF:I@O:something2@keepass.info}', entries[0]), '0F1E2D3C4B5A69788796A5B4C3D2E1F0');
      // @I: is an exact UUID match, so a partial UUID finds nothing.
      expect(resolver.resolve('{REF:I@I:0F1E2D3C}', entries[0]), '{REF:I@I:0F1E2D3C}');
      expect(
        resolver.resolve('{REF:I@I:0F1E2D3C4B5A69788796A5B4C3D2E1F', entries[0]),
        '{REF:I@I:0F1E2D3C4B5A69788796A5B4C3D2E1F',
      );
      expect(
        resolver.resolve('{REF:I@I:not-a-uuid-at-all-not-a-uuid!!}', entries[0]),
        '{REF:I@I:not-a-uuid-at-all-not-a-uuid!!}',
      );
      expect(resolver.resolve('{REF:T@I:0F1E2D3C}', entries[0]), '{REF:T@I:0F1E2D3C}');
    });

    test('return expression back when unknown wanted field or search field', () {
      expect(
        resolver.resolve('{REF:Z@I:0F1E2D3C4B5A69788796A5B4C3D2E1F0}', entries[0]),
        '{REF:Z@I:0F1E2D3C4B5A69788796A5B4C3D2E1F0}',
      );
      expect(resolver.resolve('{REF:I@Z:2}', entries[0]), '{REF:I@Z:2}');
      expect(resolver.resolve('{REF:I@I:3333}', entries[0]), '{REF:I@I:3333}');
    });

    test('interpolate several references in one value', () {
      expect(resolver.resolve(' {USERNAME} {PASSWORD} ', entries[3]), ' UserX2 Some password2 ');
      expect(resolver.resolve('something', entries[0]), 'something');
      expect(resolver.resolve(' {TITLE} {nothing} ', entries[0]), ' Sample Title {nothing} ');
    });
  });

  group('unsafe placeholders are left exactly as written', () {
    late KdbxFile file;
    late KdbxEntry entry;
    late PlaceholderResolver resolver;

    setUp(() {
      file = _newFile();
      entry = _addEntry(file, fields: {'Title': 'T', 'UserName': 'U', 'URL': 'https://example.com/a', 'Password': 'P'});
      resolver = PlaceholderResolver(file);
    });

    const unsafe = [
      '{CMD:calc}',
      '{CMD:/bin/sh -c id}',
      '{C:a comment}',
      '%PATH%',
      '%USERNAME%',
      '{CLIPBOARD}',
      '{DT_SIMPLE}',
      '{DT_UTC_YEAR}',
      '{NEWPASSWORD}',
      '{APPDIR}',
      '{DB_NAME}',
      '{GROUP}',
      '{ENV_DIRSEP}',
      '{T-CONV:/abc/Raw/}',
      '{T-REPLACE-RX:/a/b/}',
      '{HMACOTP}',
      '{TIMEOTP}',
      '{PICKCHARS}',
      '{CLEARFIELD}',
      '{BASE}',
      '{RANDOM}',
      '{APP:TEST}',
    ];

    test('each one is returned unchanged', () {
      for (final text in unsafe) {
        expect(resolver.resolve(text, entry), text, reason: text);
        expect(resolver.dereference(text, entry), text, reason: text);
      }
    });

    test('they are kept when mixed with supported placeholders', () {
      expect(
        resolver.resolve('x {CMD:whoami} {TITLE} %PATH% {C:note} {USERNAME}', entry),
        'x {CMD:whoami} T %PATH% {C:note} U',
      );
    });
  });

  group('text that is not a placeholder', () {
    late KdbxFile file;
    late KdbxEntry entry;
    late PlaceholderResolver resolver;

    setUp(() {
      file = _newFile();
      entry = _addEntry(file, fields: {'Title': 'T', 'Password': 'P'});
      resolver = PlaceholderResolver(file);
    });

    test('text without braces is returned as the same string', () {
      const text = 'plain text with %TITLE% and \$USERNAME';
      expect(identical(resolver.resolve(text, entry), text), isTrue);
    });

    test('empty text', () {
      expect(resolver.resolve('', entry), '');
    });

    test('braces that do not form a placeholder are kept', () {
      for (final text in ['{}', '{ }', 'a}b{c', '{', 'x{y', '{TITLE', 'TITLE}', '{{}}', '{ TITLE }']) {
        expect(resolver.resolve(text, entry), text, reason: text);
      }
    });

    test('nested braces resolve the inner placeholder only', () {
      expect(resolver.resolve('{{TITLE}}', entry), '{T}');
    });
  });

  group('deliberate differences from kdbx-placeholders', () {
    late KdbxFile file;
    late PlaceholderResolver resolver;

    setUp(() {
      file = _newFile();
      resolver = PlaceholderResolver(file);
    });

    test('missing custom string is left unchanged (kdbx gives "undefined")', () {
      final entry = _addEntry(file, fields: {'Title': 'T'});
      expect(resolver.resolve('{S:Missing}', entry), '{S:Missing}');
    });

    test('custom string names may contain spaces and are case-insensitive', () {
      final entry = _addEntry(file, fields: {'Title': 'T', 'My Field': 'custom value'});
      expect(resolver.resolve('{S:my field}', entry), 'custom value');
      expect(resolver.resolve('{S:MY FIELD}', entry), 'custom value');
    });

    test('unknown URL kinds are left unchanged (kdbx gives an empty string)', () {
      final entry = _addEntry(file, fields: {'URL': 'https://example.com/'});
      expect(resolver.resolve('{URL:XYZ}', entry), '{URL:XYZ}');
    });

    test('URL kinds are case-insensitive', () {
      final entry = _addEntry(file, fields: {'URL': 'https://example.com/'});
      expect(resolver.resolve('{url:host}', entry), 'example.com');
    });

    test('a URL that is not absolute leaves the URL placeholders unchanged', () {
      final entry = _addEntry(file, fields: {'URL': 'example.com/path'});
      expect(resolver.resolve('{URL:HOST}', entry), '{URL:HOST}');
      expect(resolver.resolve('{URL:PATH}', entry), '{URL:PATH}');
      // RMVSCM is string based in kdbx-placeholders too, so it does not need a parse.
      expect(resolver.resolve('{URL:RMVSCM}', entry), 'example.com/path');
    });

    test('an empty URL gives empty URL placeholders', () {
      final entry = _addEntry(file, fields: {'URL': ''});
      expect(resolver.resolve('[{URL:HOST}|{URL:RMVSCM}|{URL:PORT}]', entry), '[||]');
    });

    test('a protected title is resolved to its text', () {
      final entry = _addEntry(
        file,
        fields: {'Title': 'Secret Title', 'UserName': '{TITLE}'},
        protectedFields: {'Title'},
      );
      expect(resolver.resolve('{USERNAME}', entry), 'Secret Title');
    });

    test('REF searches decrypted text of protected fields', () {
      final entry = _addEntry(
        file,
        uuidHex: '00112233445566778899AABBCCDDEEFF',
        fields: {'Title': 'Holder', 'Password': 'hidden-value'},
      );
      expect(resolver.resolve('{REF:I@P:hidden-value}', entry), '00112233445566778899AABBCCDDEEFF');
    });
  });

  group('REF semantics', () {
    late KdbxFile file;
    late PlaceholderResolver resolver;

    setUp(() {
      file = _newFile();
      resolver = PlaceholderResolver(file);
    });

    test('the first matching entry wins, root group entries before sub-groups', () {
      final group = file.createGroup(parent: file.body.rootGroup, name: 'Sub');
      final context = _addEntry(file, fields: {'Title': 'context'});
      _addEntry(file, fields: {'Title': 'Shared', 'UserName': 'root user'});
      _addEntry(file, fields: {'Title': 'Shared', 'UserName': 'sub user'}, group: group);
      _addEntry(file, fields: {'Title': 'Only In Sub', 'UserName': 'sub only'}, group: group);

      expect(resolver.resolve('{REF:U@T:Shared}', context), 'root user');
      expect(resolver.resolve('{REF:U@T:Only In Sub}', context), 'sub only');
    });

    test('a search text matches when the field contains it, ignoring case', () {
      final context = _addEntry(file, fields: {'Title': 'context'});
      _addEntry(file, fields: {'Title': 'Example Bank Login', 'UserName': 'bank user'});
      expect(resolver.resolve('{REF:U@T:bank login}', context), 'bank user');
    });

    test('a REF to a missing entry is left unchanged', () {
      final context = _addEntry(file, fields: {'Title': 'context'});
      expect(resolver.resolve('{REF:P@T:Nobody Has This Title}', context), '{REF:P@T:Nobody Has This Title}');
    });

    test('REF letters are case-insensitive, as in KeePass', () {
      final context = _addEntry(file, fields: {'Title': 'context'});
      _addEntry(file, fields: {'Title': 'Target', 'UserName': 'target user'});
      expect(resolver.resolve('{ref:u@t:target}', context), 'target user');
      expect(resolver.resolve('{REF:U@O:target user}', context), 'target user');
    });
  });

  group('recursion', () {
    late KdbxFile file;
    late PlaceholderResolver resolver;

    setUp(() {
      file = _newFile();
      resolver = PlaceholderResolver(file);
    });

    /// Builds a chain start -> n001 -> n002 -> ... -> n(length) and returns the start entry.
    /// Each node's password references the next; the last one's password is 'end'.
    KdbxEntry buildChain(int length) {
      String name(int i) => 'n${i.toString().padLeft(3, '0')}';
      for (var i = 1; i <= length; i++) {
        final password = i == length ? 'end' : '{REF:P@T:${name(i + 1)}}';
        _addEntry(file, fields: {'Title': name(i), 'Password': password});
      }
      return _addEntry(file, fields: {'Title': 'start', 'Password': '{REF:P@T:${name(1)}}'});
    }

    test('a chain that resolves within the depth limit is fully expanded', () {
      final start = buildChain(11);
      expect(resolver.resolve(start.getString(KdbxKeyCommon.PASSWORD)!.getText(), start), 'end');
    });

    test('a chain longer than the depth limit leaves the first placeholder past it literal', () {
      final start = buildChain(13);
      expect(PlaceholderResolver.maxDepth, 12);
      // The reference to n(k) is expanded at depth k-1, so the one to n013 (depth 12) stays.
      expect(resolver.resolve(start.getString(KdbxKeyCommon.PASSWORD)!.getText(), start), '{REF:P@T:n013}');
    });

    test('a chain of exactly the depth limit still resolves', () {
      final start = buildChain(12);
      expect(resolver.resolve(start.getString(KdbxKeyCommon.PASSWORD)!.getText(), start), 'end');
    });

    test('a value is expanded in the context of the entry it came from (KeePass), not the outer one', () {
      final outer = _addEntry(file, fields: {'Title': 'Outer', 'Password': '{REF:P@I:$_refTargetUuid}'});
      _addEntry(
        file,
        uuidHex: _refTargetUuid,
        fields: {'Title': 'Ref', 'UserName': 'ref-user', 'Password': 'x{TITLE}{USERNAME}'},
      );
      expect(resolver.resolve(outer.getString(KdbxKeyCommon.PASSWORD)!.getText(), outer), 'xRefref-user');
    });

    test('a placeholder in the outer text and one in the referenced value resolve in their own entries', () {
      final outer = _addEntry(file, fields: {'Title': 'Outer', 'Password': 'unused'});
      _addEntry(file, uuidHex: _refTargetUuid, fields: {'Title': 'Ref', 'Password': 'x{TITLE}'});
      // Regression: the same token must expand in each entry, not be dropped as a repeat.
      expect(resolver.resolve('{TITLE} {REF:P@I:$_refTargetUuid}', outer), 'Outer xRef');
    });

    test('sibling placeholders that expand the same token each get expanded', () {
      final outer = _addEntry(file, fields: {'Title': 'Outer', 'Password': '{REF:U@T:b-entry} {REF:U@T:c-entry}'});
      _addEntry(file, fields: {'Title': 'b-entry', 'UserName': '{TITLE}'});
      _addEntry(file, fields: {'Title': 'c-entry', 'UserName': '{TITLE}'});
      expect(resolver.resolve(outer.getString(KdbxKeyCommon.PASSWORD)!.getText(), outer), 'b-entry c-entry');
    });

    test('each placeholder in a referenced value expands in that value\'s own entry', () {
      final a = _addEntry(file, fields: {'Title': 'a-title', 'UserName': '{TITLE}|{REF:U@T:b-entry}'});
      _addEntry(file, fields: {'Title': 'b-entry', 'UserName': '{TITLE}'});
      expect(resolver.resolve('{USERNAME}', a), 'a-title|b-entry');
    });

    test('a two-entry cycle terminates with the reference that repeats left in place', () {
      final a = _addEntry(file, fields: {'Title': 'cyc-a', 'Password': '{REF:P@T:cyc-b}'});
      _addEntry(file, fields: {'Title': 'cyc-b', 'Password': '{REF:P@T:cyc-a}'});
      expect(resolver.resolve('{REF:P@T:cyc-b}', a), '{REF:P@T:cyc-b}');
      expect(resolver.resolve(a.getString(KdbxKeyCommon.PASSWORD)!.getText(), a), '{REF:P@T:cyc-b}');
    });

    test('a self-referencing field terminates', () {
      final a = _addEntry(file, fields: {'Title': 'self', 'Password': '{PASSWORD}'});
      expect(resolver.resolve('{PASSWORD}', a), '{PASSWORD}');
    });

    test('a value that leads back to a placeholder already being expanded is cut where it repeats', () {
      // {USERNAME} -> '{TITLE}' -> 'x {USERNAME} y'; the second {USERNAME} is the repeat.
      final a = _addEntry(file, fields: {'Title': 'x {USERNAME} y', 'UserName': '{TITLE}'});
      expect(resolver.resolve('{USERNAME}', a), 'x {USERNAME} y');
    });
  });

  group('dereference', () {
    test('resolves the same supported placeholders as resolve, not only REF', () {
      final file = _newFile();
      final target = _addEntry(
        file,
        uuidHex: '0F1E2D3C4B5A69788796A5B4C3D2E1F0',
        fields: {'Title': 'Target', 'UserName': 'target-user', 'URL': 'https://target.example:8443/x?y=1'},
      );
      final context = _addEntry(file, fields: {'Title': 'Ctx', 'UserName': 'ctx-user', 'URL': 'https://ctx.example/'});
      final resolver = PlaceholderResolver(file);

      const text = '{USERNAME}|{URL:HOST}|{REF:U@I:0F1E2D3C4B5A69788796A5B4C3D2E1F0}|{CMD:x}|{DT_SIMPLE}';
      expect(resolver.dereference(text, context), resolver.resolve(text, context));
      expect(resolver.dereference(text, context), 'ctx-user|ctx.example|target-user|{CMD:x}|{DT_SIMPLE}');
      expect(resolver.dereference('{TITLE}', target), 'Target');
    });
  });

  group('URL components', () {
    late KdbxFile file;
    late PlaceholderResolver resolver;

    setUp(() {
      file = _newFile();
      resolver = PlaceholderResolver(file);
    });

    String component(String url, String placeholder) {
      final entry = _addEntry(file, fields: {'URL': url});
      return resolver.resolve(placeholder, entry);
    }

    test('default ports are dropped from HOST and reported as the scheme default in PORT', () {
      expect(component('https://x.example:443/p?q', '{URL:HOST}'), 'x.example');
      expect(component('https://x.example:443/p?q', '{URL:PORT}'), '443');
      expect(component('http://x.example:80/', '{URL:HOST}'), 'x.example');
      expect(component('http://x.example:80/', '{URL:PORT}'), '80');
    });

    test('a non-default port is kept in HOST, even when it equals the other scheme default', () {
      expect(component('http://x.example:443/', '{URL:HOST}'), 'x.example:443');
      expect(component('http://x.example:443/', '{URL:PORT}'), '443');
    });

    test('an empty path becomes / for special schemes', () {
      expect(component('http://x.example', '{URL:PATH}'), '/');
      expect(component('https://x.example?a=1', '{URL:PATH}'), '/');
    });

    test('an empty query gives an empty QUERY', () {
      expect(component('https://x.example/?', '{URL:QUERY}'), '');
      expect(component('https://x.example/?a=b', '{URL:QUERY}'), '?a=b');
    });

    test('scheme and host are lower-cased for special schemes', () {
      expect(component('HTTPS://X.EXAMPLE/', '{URL:SCM}'), 'https');
      expect(component('HTTPS://X.EXAMPLE/', '{URL:HOST}'), 'x.example');
    });

    test('characters the WHATWG sets encode are percent-encoded in PATH and QUERY', () {
      expect(component('https://x.example/a b', '{URL:PATH}'), '/a%20b');
      expect(component('https://x.example/ü', '{URL:PATH}'), '/%C3%BC');
      expect(component('https://x.example/?a b', '{URL:QUERY}'), '?a%20b');
    });

    test('an IPv6 host keeps its brackets', () {
      expect(component('https://[::1]/', '{URL:HOST}'), '[::1]');
      expect(component('https://[::1]:9443/', '{URL:HOST}'), '[::1]:9443');
    });

    test('user info is percent-encoded as it was written', () {
      expect(component('https://user:p%40ss@x.example/', '{URL:PASSWORD}'), 'p%40ss');
      expect(component('https://user:p%40ss@x.example/', '{URL:USERNAME}'), 'user');
    });

    test('user info with no user is the colon joined pair, as kdbx-placeholders does', () {
      expect(component('https://x.example/', '{URL:USERINFO}'), ':');
    });
  });

  group('V2-C6 passkey secrets are never expanded', () {
    test(
      '{S:} of any KPEX_PASSKEY_PRIVATE name gives an empty value, and an ordinary passkey string still resolves',
      () {
        final file = _newFile();
        final entry = _addEntry(
          file,
          fields: {'Title': 'T', 'KPEX_PASSKEY_PRIVATE_PRF_SECRET': 'prf-secret', 'KPEX_PASSKEY_USERNAME': 'alice'},
          protectedFields: {'KPEX_PASSKEY_PRIVATE_PRF_SECRET'},
        );
        final resolver = PlaceholderResolver(file);
        expect(resolver.resolve('{S:KPEX_PASSKEY_PRIVATE_PRF_SECRET}', entry), '');
        expect(
          resolver.resolve('{s:kpex_passkey_privatex}', entry),
          '',
          reason: 'a name with no string is still a secret',
        );
        expect(resolver.resolve('{S:KPEX_PASSKEY_USERNAME}', entry), 'alice');
      },
    );
  });
}
