import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/kprpc/matching/kprpc_matcher.dart';
import 'package:keevault/kprpc/matching/match_accuracy.dart';

import 'test_suffix_rules.dart';

// Behaviour of KprpcMatcher.findEntries on small vaults built in memory. Each rule is one KeePassRPC behaviour, with the
// C# location in the comment.

class _Vault {
  _Vault({
    KprpcUrlMatchMethod defaultMethod = KprpcUrlMatchMethod.domain,
    String? rootUuid,
    Map<String, String> overrides = const {},
  }) {
    // Settings first: see the note in match_accuracy_test.dart about kdbx.dart's cache.
    file = KdbxFormat().create(Credentials(ProtectedValue.fromString('test')), 'test');
    file.body.meta.browserSettings = BrowserDbSettings(
      rootUUID: rootUuid,
      defaultMatchAccuracy: MatchAccuracy.values.byName(defaultMethod.wireName),
      matchedURLAccuracyOverrides: overrides,
    );
  }

  late final KdbxFile file;

  KdbxGroup get root => file.body.rootGroup;

  KdbxEntry add(
    String title, {
    String? url,
    String? user,
    String? password,
    String? notes,
    List<String> tags = const [],
    String? json,
    String? v1Json,
    Map<String, String> strings = const {},
    KdbxGroup? group,
  }) {
    final parent = group ?? root;
    final entry = KdbxEntry.create(file, parent);
    entry.setString(KdbxKeyCommon.TITLE, PlainValue(title));
    if (url != null) entry.setString(KdbxKeyCommon.URL, PlainValue(url));
    if (user != null) entry.setString(KdbxKeyCommon.USER_NAME, PlainValue(user));
    if (password != null) entry.setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString(password));
    if (notes != null) entry.setString(KdbxKeyCommon.NOTES, PlainValue(notes));
    if (tags.isNotEmpty) entry.tags.set(tags);
    if (json != null) entry.setCustomData('KPRPC JSON', json);
    if (v1Json != null) entry.setString(KdbxKey('KPRPC JSON'), ProtectedValue.fromString(v1Json));
    strings.forEach((key, value) => entry.setString(KdbxKey(key), PlainValue(value)));
    parent.addEntry(entry);
    return entry;
  }

  KdbxGroup group(String name, {bool? enableSearching}) {
    final g = file.createGroup(parent: root, name: name);
    if (enableSearching != null) g.enableSearching.set(enableSearching);
    return g;
  }

  /// A v2 configuration with a Url matcher of [method], and optionally a Hide matcher.
  static String v2({KprpcUrlMatchMethod? method, bool hide = false, Map<String, Object?> more = const {}}) {
    return jsonEncode({
      'version': 2,
      'matcherConfigs': [
        if (method != null) {'matcherType': 'Url', 'urlMatchMethod': method.wireName},
        if (method == null) {'matcherType': 'Url'},
        if (hide) {'matcherType': 'Hide'},
      ],
      ...more,
    });
  }
}

String _hex(KdbxEntry entry) {
  final out = StringBuffer();
  for (final b in entry.uuid.toBytes()) {
    out.write(b.toRadixString(16).padLeft(2, '0'));
  }
  return out.toString().toUpperCase();
}

List<String> _titles(List<KprpcMatch> matches) => [
  for (final m in matches) m.entry.getString(KdbxKeyCommon.TITLE)!.getText(),
];

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    KdbxFormat.dartWebWorkaround = kIsWeb;
  });

  KprpcMatcher matcherFor(
    KdbxFile file, {
    void Function(KdbxEntry, String)? onRegex,
    void Function(KdbxEntry)? onConfig,
  }) => KprpcMatcher(file, suffixRules: kTestSuffixRules, onInvalidRegex: onRegex, onEntryConfigError: onConfig);

  List<KprpcMatch> urlSearch(KdbxFile file, List<String> urls, {bool full = false, String? username}) =>
      matcherFor(file).findEntries(urls: urls, requireFullUrlMatches: full, username: username);

  group('uuid (FindEntries uuid branch)', () {
    test('returns the entry with accuracy Best', () {
      final v = _Vault();
      final e = v.add(
        'one',
        url: 'https://a.example.com/',
        json: _Vault.v2(method: KprpcUrlMatchMethod.domain),
      );
      final matches = matcherFor(v.file).findEntries(urls: [], uuid: _hex(e));
      expect(matches.single.entry, same(e));
      expect(matches.single.matchAccuracy, KprpcMatchAccuracy.best);
    });

    test('accepts lower-case hex', () {
      final v = _Vault();
      final e = v.add('one', url: 'https://a.example.com/');
      final matches = matcherFor(v.file).findEntries(urls: [], uuid: _hex(e).toLowerCase());
      expect(matches.single.entry, same(e));
    });

    test('a hidden entry is not returned, and the search goes on to URLs', () {
      final v = _Vault();
      final hidden = v.add(
        'hidden',
        url: 'https://hidden.example.com/',
        json: _Vault.v2(method: KprpcUrlMatchMethod.domain, hide: true),
      );
      expect(matcherFor(v.file).findEntries(urls: [], uuid: _hex(hidden)), isEmpty);
      expect(
        matcherFor(v.file).findEntries(urls: ['https://hidden.example.com/'], uuid: _hex(hidden)),
        isEmpty,
        reason: 'the URL search also skips hidden entries',
      );
    });

    test('an entry in the recycle bin is still returned by uuid', () {
      final v = _Vault();
      final bin = v.group('Recycle Bin');
      v.file.body.meta.recycleBinUUID.set(bin.uuid);
      final e = v.add('trashed', url: 'https://trash.example.com/', group: bin);
      expect(matcherFor(v.file).findEntries(urls: [], uuid: _hex(e)).single.entry, same(e));
    });

    test('a uuid that is not 32 characters throws', () {
      final v = _Vault();
      expect(() => matcherFor(v.file).findEntries(urls: [], uuid: 'ABC'), throwsA(isA<KprpcMatchException>()));
    });

    test('an unknown uuid falls through to the URL search', () {
      final v = _Vault();
      v.add('one', url: 'https://a.example.com/');
      final matches = matcherFor(v.file)
          .findEntries(urls: ['https://a.example.com/'], uuid: '00000000000000000000000000000001');
      expect(_titles(matches), ['one']);
    });
  });

  group('free text (FindEntries freeTextSearch branch and KeePassLib SearchEntries)', () {
    test('matches the title, ignoring case, with accuracy None', () {
      final v = _Vault();
      v.add('Bank login');
      v.add('Shop');
      final matches = matcherFor(v.file).findEntries(urls: [], freeTextSearch: 'BANK');
      expect(_titles(matches), ['Bank login']);
      expect(matches.single.matchAccuracy, KprpcMatchAccuracy.none);
    });

    test('matches the user name, the URL, notes, tags and other strings', () {
      final v = _Vault();
      v.add('u', user: 'alice');
      v.add('x', url: 'https://www.example.org/');
      v.add('n', notes: 'remember the code');
      v.add('t', tags: ['work', 'finance']);
      v.add('c', strings: {'Project': 'Zebra'});
      final m = matcherFor(v.file);
      expect(_titles(m.findEntries(urls: [], freeTextSearch: 'alice')), ['u']);
      expect(_titles(m.findEntries(urls: [], freeTextSearch: 'example.org')), ['x']);
      expect(_titles(m.findEntries(urls: [], freeTextSearch: 'remember')), ['n']);
      expect(_titles(m.findEntries(urls: [], freeTextSearch: 'finance')), ['t']);
      expect(_titles(m.findEntries(urls: [], freeTextSearch: 'zebra')), ['c']);
    });

    test('does not match the password', () {
      final v = _Vault();
      v.add('p', password: 'hunter2-unique');
      expect(matcherFor(v.file).findEntries(urls: [], freeTextSearch: 'hunter2-unique'), isEmpty);
    });

    test('a minus prefix excludes entries that contain the term', () {
      final v = _Vault();
      v.add('bank work');
      v.add('bank home');
      expect(_titles(matcherFor(v.file).findEntries(urls: [], freeTextSearch: 'bank -work')), ['bank home']);
    });

    test('a quoted phrase is one term, and a lone minus is a literal', () {
      final v = _Vault();
      v.add('bank login');
      v.add('login bank');
      v.add('a-b');
      final m = matcherFor(v.file);
      expect(_titles(m.findEntries(urls: [], freeTextSearch: '"bank login"')), ['bank login']);
      expect(_titles(m.findEntries(urls: [], freeTextSearch: 'a-b')), ['a-b']);
    });

    test('a hidden entry is not returned; the URL search then runs', () {
      final v = _Vault();
      v.add(
        'Hidden entry',
        url: 'https://h.example.com/',
        json: _Vault.v2(method: KprpcUrlMatchMethod.domain, hide: true),
      );
      expect(matcherFor(v.file).findEntries(urls: [], freeTextSearch: 'Hidden entry'), isEmpty);
    });

    test('an entry in a group with EnableSearching false is not found', () {
      final v = _Vault();
      final g = v.group('Private', enableSearching: false);
      v.add('secret title', group: g);
      v.add('public title');
      expect(_titles(matcherFor(v.file).findEntries(urls: [], freeTextSearch: 'title')), ['public title']);
    });

    test('an entry with no URL is found (urlRequired does not apply to free text)', () {
      final v = _Vault();
      v.add('nourl-user', user: 'nourl-user');
      expect(_titles(matcherFor(v.file).findEntries(urls: [], freeTextSearch: 'nourl-user')), ['nourl-user']);
    });

    test('a search of only spaces matches every searchable entry', () {
      final v = _Vault();
      v.add('a');
      v.add('b');
      expect(_titles(matcherFor(v.file).findEntries(urls: [], freeTextSearch: '   ')), ['a', 'b']);
    });

    test('when free text finds nothing, the URL search runs', () {
      final v = _Vault();
      v.add('a', url: 'https://a.example.com/');
      final matches = matcherFor(v.file)
          .findEntries(urls: ['https://a.example.com/'], freeTextSearch: 'nothing-matches-this');
      expect(_titles(matches), ['a']);
      expect(matches.single.matchAccuracy, KprpcMatchAccuracy.best);
    });
  });

  group('URL search (FindEntries URL branch)', () {
    test('data: URLs are dropped, and a first URL that is empty means no URL search', () {
      final v = _Vault();
      v.add('a', url: 'https://a.example.com/');
      expect(urlSearch(v.file, ['data:text/html,x']), isEmpty);
      expect(urlSearch(v.file, ['', 'https://a.example.com/']), isEmpty);
      expect(_titles(urlSearch(v.file, ['data:x', 'https://a.example.com/'])), ['a']);
    });

    test('a regex include match is Best, even for an unrelated URL', () {
      final v = _Vault();
      v.add(
        're',
        json: _Vault.v2(
          method: KprpcUrlMatchMethod.exact,
          more: {
            'regExUrls': [r'^https://regex\.example\.com/login'],
          },
        ),
      );
      final matches = urlSearch(v.file, ['https://regex.example.com/login'], full: true);
      expect(matches.single.matchAccuracy, KprpcMatchAccuracy.best);
    });

    test('an invalid regex is skipped, reported once with its entry, and the other patterns still apply', () {
      final v = _Vault();
      final e = v.add(
        'broken',
        json: _Vault.v2(
          method: KprpcUrlMatchMethod.exact,
          more: {
            'regExUrls': ['(unclosed', r'^https://ok\.example/'],
          },
        ),
      );
      final reports = <(KdbxEntry, String)>[];
      final matcher = matcherFor(v.file, onRegex: (entry, pattern) => reports.add((entry, pattern)));
      final first = matcher.findEntries(urls: ['https://ok.example/x']);
      final second = matcher.findEntries(urls: ['https://ok.example/y']);
      expect(_titles(first), ['broken']);
      expect(_titles(second), ['broken']);
      expect(reports, hasLength(1));
      expect(reports.single.$1, same(e));
      expect(reports.single.$2, '(unclosed');
    });

    test('a regex exclude that matches blocks an otherwise matching entry', () {
      final v = _Vault();
      v.add(
        'blocked',
        url: 'https://x.example.com/',
        json: _Vault.v2(
          method: KprpcUrlMatchMethod.domain,
          more: {
            'regExBlockedUrls': [r'/admin'],
          },
        ),
      );
      expect(urlSearch(v.file, ['https://x.example.com/admin']), isEmpty);
      expect(_titles(urlSearch(v.file, ['https://x.example.com/user'])), ['blocked']);
    });

    test('a blocked URL blocks when it contains the requested URL (C# Contains, in that direction)', () {
      final v = _Vault();
      v.add(
        'b',
        url: 'https://x.example.com/',
        json: _Vault.v2(
          method: KprpcUrlMatchMethod.domain,
          more: {
            'blockedUrls': ['https://x.example.com/blocked'],
          },
        ),
      );
      expect(urlSearch(v.file, ['https://x.example.com/blocked']), isEmpty);
      expect(urlSearch(v.file, ['https://x.example.com/blo']), isEmpty);
      expect(_titles(urlSearch(v.file, ['https://x.example.com/other'])), ['b']);
    });

    test('a username filter applies to accuracy matches but not to a regex include', () {
      final v = _Vault();
      v.add(
        'acc',
        url: 'https://u.example.com/',
        user: 'alice',
        json: _Vault.v2(method: KprpcUrlMatchMethod.domain),
      );
      v.add(
        're',
        user: 'alice',
        json: _Vault.v2(
          method: KprpcUrlMatchMethod.domain,
          more: {
            'regExUrls': [r'u\.example'],
          },
        ),
      );
      expect(_titles(urlSearch(v.file, ['https://u.example.com/'], username: 'bob')), ['re']);
      expect(_titles(urlSearch(v.file, ['https://u.example.com/'], username: 'alice')), ['acc', 're']);
      expect(_titles(urlSearch(v.file, ['https://u.example.com/'])), ['acc', 're']);
    });

    test('requireFullUrlMatches keeps only Best matches', () {
      final v = _Vault();
      v.add(
        'a',
        url: 'https://a.example.com/x',
        json: _Vault.v2(method: KprpcUrlMatchMethod.domain),
      );
      expect(urlSearch(v.file, ['https://a.example.com/y'], full: true), isEmpty);
      expect(urlSearch(v.file, ['https://a.example.com/y']).single.matchAccuracy, KprpcMatchAccuracy.hostnameAndPort);
    });

    test('recycle bin entries are excluded from URL matching', () {
      final v = _Vault();
      final bin = v.group('Recycle Bin');
      v.file.body.meta.recycleBinUUID.set(bin.uuid);
      v.add('trash', url: 'https://trash.example.com/', group: bin);
      expect(urlSearch(v.file, ['https://trash.example.com/']), isEmpty);
    });

    test('hidden entries are excluded from URL matching', () {
      final v = _Vault();
      v.add(
        'h',
        url: 'https://h.example.com/',
        json: _Vault.v2(method: KprpcUrlMatchMethod.domain, hide: true),
      );
      expect(urlSearch(v.file, ['https://h.example.com/']), isEmpty);
    });

    test('an entry whose configuration has no Url matcher is excluded', () {
      final v = _Vault();
      v.add(
        'nomatcher',
        url: 'https://n.example.com/',
        json: jsonEncode({
          'version': 2,
          'matcherConfigs': [
            {'matcherType': 'Custom'},
          ],
        }),
      );
      expect(urlSearch(v.file, ['https://n.example.com/']), isEmpty);
    });

    test('an entry with no configuration uses the database default method', () {
      final exact = _Vault(defaultMethod: KprpcUrlMatchMethod.exact);
      exact.add('e', url: 'https://d.example.com/a');
      expect(urlSearch(exact.file, ['https://d.example.com/b']), isEmpty);
      expect(urlSearch(exact.file, ['https://d.example.com/a']).single.matchAccuracy, KprpcMatchAccuracy.best);

      final domain = _Vault();
      domain.add('d', url: 'https://d.example.com/a');
      expect(urlSearch(domain.file, ['https://other.example.com/']).single.matchAccuracy, KprpcMatchAccuracy.domain);
    });

    test('a v1 configuration with blockDomainOnlyMatch is Hostname', () {
      final v = _Vault();
      v.add('v1', url: 'https://www1.example.com/', v1Json: '{"blockDomainOnlyMatch": true}');
      expect(urlSearch(v.file, ['https://www2.example.com/']), isEmpty);
      expect(
        urlSearch(v.file, ['https://www1.example.com/x']).single.matchAccuracy,
        KprpcMatchAccuracy.hostnameAndPort,
      );
    });

    test('a v1 configuration with no flags is Domain, whatever the database default', () {
      final v = _Vault(defaultMethod: KprpcUrlMatchMethod.exact);
      v.add('v1', url: 'https://www1.example.com/', v1Json: '{"hide": false}');
      expect(urlSearch(v.file, ['https://www2.example.com/']).single.matchAccuracy, KprpcMatchAccuracy.domain);
    });

    test('an unreadable v2 configuration is reported, and the entry falls back to the default', () {
      final v = _Vault();
      final e = v.add('broken', url: 'https://b.example.com/', json: '{not json');
      final reported = <KdbxEntry>[];
      final matches = matcherFor(v.file, onConfig: reported.add).findEntries(urls: ['https://b.example.com/x']);
      expect(_titles(matches), ['broken']);
      expect(matches.single.matchAccuracy, KprpcMatchAccuracy.hostnameAndPort);
      expect(reported.single, same(e));
    });

    test('the accuracy is the best over the entry URL and its alternative URLs', () {
      final v = _Vault();
      v.add(
        'alt',
        url: 'https://other.example.com/',
        json: jsonEncode({
          'version': 2,
          'altUrls': ['https://www.example.com/'],
          'matcherConfigs': [
            {'matcherType': 'Url', 'urlMatchMethod': 'Domain'},
          ],
        }),
      );
      expect(urlSearch(v.file, ['https://www.example.com/']).single.matchAccuracy, KprpcMatchAccuracy.best);
    });
  });

  group('IP literals only match at hostname level', () {
    test('the same IPv4 on another network never matches at Domain accuracy', () {
      final v = _Vault();
      v.add(
        'lan',
        url: 'http://192.168.1.10/',
        json: _Vault.v2(method: KprpcUrlMatchMethod.domain),
      );
      expect(urlSearch(v.file, ['http://10.0.1.10/']), isEmpty);
      expect(urlSearch(v.file, ['http://172.16.9.10/']), isEmpty);
      expect(urlSearch(v.file, ['http://x.y.1.10/']), isEmpty);
    });

    test('the same IP and port matches exactly, and the same IP on another port matches at hostname level', () {
      final v = _Vault();
      v.add(
        'lan',
        url: 'http://192.168.1.10:8080/admin',
        json: _Vault.v2(method: KprpcUrlMatchMethod.domain),
      );
      expect(urlSearch(v.file, ['http://192.168.1.10:8080/admin']).single.matchAccuracy, KprpcMatchAccuracy.best);
      expect(
        urlSearch(v.file, ['http://192.168.1.10:9090/']).single.matchAccuracy,
        KprpcMatchAccuracy.hostnameExcludingPort,
      );
      expect(urlSearch(v.file, ['http://192.168.1.10:9090/'], full: true), isEmpty);
    });

    test('an IPv6 literal does not match another IPv6 literal at Domain accuracy', () {
      final v = _Vault();
      v.add(
        'v6',
        url: 'https://[fedc:ba98::1]/',
        json: _Vault.v2(method: KprpcUrlMatchMethod.domain),
      );
      expect(urlSearch(v.file, ['https://[fedc:ba98::2]/']), isEmpty);
    });
  });

  group('results', () {
    test('results are sorted by title, ignoring case, with lower case first on a tie', () {
      final v = _Vault();
      for (final t in ['banana', 'Apple', 'cherry', 'apple']) {
        v.add(t, url: 'https://s.example.com/');
      }
      expect(_titles(urlSearch(v.file, ['https://s.example.com/'])), ['apple', 'Apple', 'banana', 'cherry']);
    });
  });

  group('home group (RootUUID)', () {
    test('only entries under the home group are searched', () {
      final v = _Vault();
      final home = v.group('Home');
      final sub = v.file.createGroup(parent: home, name: 'Sub');
      // The home group must exist before the setting that names it. No entry is created before the setting, so the
      // kdbx.dart settings cache is not populated (see match_accuracy_test.dart).
      v.file.body.meta.browserSettings = BrowserDbSettings(rootUUID: _groupHex(home));
      v.add('outside', url: 'https://o.example.com/');
      v.add('inside', url: 'https://o.example.com/', group: sub);
      v.add('inside direct', url: 'https://o.example.com/', group: home);
      expect(_titles(urlSearch(v.file, ['https://o.example.com/'])), ['inside', 'inside direct']);
    });

    test('the root group can be the home group, as Kee Vault 1 sets it', () {
      final v = _Vault();
      v.file.body.meta.browserSettings = BrowserDbSettings(rootUUID: _groupHex(v.root));
      final sub = v.group('Sub');
      v.add('top', url: 'https://r.example.com/');
      v.add('nested', url: 'https://r.example.com/', group: sub);
      expect(_titles(urlSearch(v.file, ['https://r.example.com/'])), ['nested', 'top']);
    });

    test('a home group that does not exist throws', () {
      final v = _Vault(rootUuid: '0123456789ABCDEF0123456789ABCDEF');
      v.add('a', url: 'https://a.example.com/');
      expect(() => urlSearch(v.file, ['https://a.example.com/']), throwsA(isA<KprpcMatchException>()));
    });
  });
}

String _groupHex(KdbxGroup g) {
  final out = StringBuffer();
  for (final b in g.uuid.toBytes()) {
    out.write(b.toRadixString(16).padLeft(2, '0'));
  }
  return out.toString().toUpperCase();
}
