import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/import/formats/bitwarden.dart';
import 'package:keevault/import/formats/onepassword_1pux.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/input/import_input.dart';
import 'package:keevault/import/kdbx_builder.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_settings.dart';
import 'package:keevault/ssh_agent/keeagent/ssh_key_entry.dart';
import 'package:keevault/ssh_agent/keys/key_file.dart';
import 'package:xml/xml.dart';

const _sourceTag = 'Imported from Test';

/// A destination Meta read from XML, so the memory protection and history settings can be chosen.
KdbxMeta _meta({
  bool protectTitle = false,
  bool protectUserName = false,
  bool protectUrl = false,
  bool protectNotes = false,
  int? historyMaxItems,
}) {
  String flag(bool v) => v ? 'True' : 'False';
  final file = KdbxFormat(null, null).create(Credentials(ProtectedValue.fromString('x')), 'scratch');
  final xml = XmlDocument.parse(
    '<Meta>'
    '<MemoryProtection>'
    '<ProtectTitle>${flag(protectTitle)}</ProtectTitle>'
    '<ProtectUserName>${flag(protectUserName)}</ProtectUserName>'
    '<ProtectPassword>True</ProtectPassword>'
    '<ProtectURL>${flag(protectUrl)}</ProtectURL>'
    '<ProtectNotes>${flag(protectNotes)}</ProtectNotes>'
    '</MemoryProtection>'
    '${historyMaxItems == null ? '' : '<HistoryMaxItems>$historyMaxItems</HistoryMaxItems>'}'
    '</Meta>',
  );
  return KdbxMeta.read(xml.rootElement, file.ctx);
}

List<KdbxEntry> _allEntries(KdbxFile file) => file.body.rootGroup.getAllEntries().values.toList();

KdbxEntry _titled(KdbxFile file, String title) =>
    _allEntries(file).firstWhere((e) => e.getString(KdbxKeyCommon.TITLE)?.getText() == title);

String? _text(KdbxEntry e, KdbxKey key) => e.getString(key)?.getText();

String? _str(KdbxEntry e, String key) => _text(e, KdbxKey(key));

KdbxGroup _group(KdbxGroup parent, String name) => parent.groups.values.firstWhere((g) => g.name.get() == name);

ImportedItem _fullItem() => ImportedItem(
  title: 'Bank\u0007',
  username: 'alice',
  password: 'p@ss\u0001word',
  notes: 'line one\r\nline two\rline three\u0000',
  urls: [
    'https://bank.example.com/login',
    'android://abc123@com.bank.app/',
    'https://m.bank.example.com',
    'https://bank.example.com/login',
    'iosapp://12345',
  ],
  androidPackages: ['com.other'],
  otp: 'JBSWY3DPEHPK3PXP',
  groupPath: ['Work', 'Banks'],
  tags: ['finance', 'finance', 'a:b'],
  favourite: true,
  created: DateTime.utc(2020, 1, 2, 3, 4, 5),
  modified: DateTime.utc(2021, 6, 7, 8, 9, 10),
  fields: [
    const ImportedField('PIN', '1234'),
    const ImportedField('Notes', 'second notes'),
    const ImportedField('password', 'hunter2'),
    const ImportedField('Empty', ''),
    const ImportedField('Hidden', 'shh', protected: true),
    const ImportedField('Plain', 'visible'),
  ],
  passwordHistory: [
    ImportedPasswordHistory('old2', time: DateTime.utc(2019, 3, 1, 10)),
    ImportedPasswordHistory('old1', time: DateTime.utc(2018, 1, 1, 10)),
  ],
  attachments: [
    ImportedAttachment('../docs/statement.pdf', Uint8List.fromList([1, 2, 3])),
  ],
  kind: ImportItemKind.login,
  sourceId: 'row 2',
);

ImportBatch _batch(List<ImportedItem> items, {List<ImportIssue>? issues}) =>
    ImportBatch(ImportFormatId.csv, items: items, issues: issues);

BuildResult _build(ImportBatch batch, {KdbxMeta? meta}) =>
    ImportBatchToKdbx.build(batch, destinationMeta: meta ?? _meta(), sourceName: 'Test source', sourceTag: _sourceTag);

void _expectFullEntry(KdbxEntry e, {required bool notesProtected}) {
  expect(_str(e, 'Title'), 'Bank');
  expect(_str(e, 'UserName'), 'alice');
  expect(_str(e, 'URL'), 'https://bank.example.com/login');

  final password = e.getString(KdbxKeyCommon.PASSWORD);
  expect(password, isA<ProtectedValue>());
  expect(password!.getText(), 'p@ssword');

  expect(e.getString(KdbxKeyCommon.NOTES), notesProtected ? isA<ProtectedValue>() : isA<PlainValue>());
  expect(_str(e, 'Notes'), 'line one\nline two\nline three');
  expect(e.getString(KdbxKey('Notes (2)')), isA<PlainValue>());
  expect(_str(e, 'Notes (2)'), 'second notes');

  expect(e.browserSettings.includeUrls.map((p) => p.toString()), ['https://m.bank.example.com']);
  expect(e.androidPackageNames, ['com.other', 'com.bank.app']);

  final otp = e.getString(KdbxKeyCommon.OTP);
  expect(otp, isA<ProtectedValue>());
  expect(otp!.getText(), startsWith('otpauth://totp/'));
  expect(otp.getText(), contains('secret=JBSWY3DPEHPK3PXP'));

  expect(e.tags.get(), ['finance', 'a b', 'Favourite', _sourceTag]);

  expect(e.times.creationTime.get(), DateTime.utc(2020, 1, 2, 3, 4, 5));
  expect(e.times.lastModificationTime.get(), DateTime.utc(2021, 6, 7, 8, 9, 10));
  expect(e.icon.get(), KdbxIcon.Key);
}

void main() {
  group('title fallback', () {
    test('title, then host of the primary URL, then Android package, then username, then (untitled)', () {
      final result = _build(
        _batch([
          ImportedItem(urls: ['https://www.shop.example.org/cart']),
          ImportedItem(androidPackages: ['com.app.only']),
          ImportedItem(username: 'bob'),
          ImportedItem(title: '   '),
          ImportedItem(title: 'Given', urls: ['https://ignored.example.com']),
        ]),
      );
      final titles = _allEntries(result.file).map((e) => _str(e, 'Title')).toList();
      expect(titles, ['www.shop.example.org', 'com.app.only', 'bob', '(untitled)', 'Given']);
    });
  });

  group('field mapping and protection', () {
    test('protects Password always, and Notes only when the destination says so', () {
      for (final protectNotes in [false, true]) {
        final result = _build(_batch([_fullItem()]), meta: _meta(protectNotes: protectNotes));
        final e = _titled(result.file, 'Bank');
        _expectFullEntry(e, notesProtected: protectNotes);
      }
    });

    test('Title, UserName and URL follow the destination flags', () {
      final result = _build(
        _batch([
          ImportedItem(title: 'T', username: 'u', urls: ['https://a.example.com'], password: 'x'),
        ]),
        meta: _meta(protectTitle: true, protectUserName: true, protectUrl: true),
      );
      final e = _allEntries(result.file).single;
      expect(e.getString(KdbxKeyCommon.TITLE), isA<ProtectedValue>());
      expect(e.getString(KdbxKeyCommon.USER_NAME), isA<ProtectedValue>());
      expect(e.getString(KdbxKeyCommon.URL), isA<ProtectedValue>());
      expect(e.getString(KdbxKeyCommon.PASSWORD), isA<ProtectedValue>());

      final plain = _build(_batch([ImportedItem(title: 'T', username: 'u', password: 'x')])).file;
      final p = _allEntries(plain).single;
      expect(p.getString(KdbxKeyCommon.TITLE), isA<PlainValue>());
      expect(p.getString(KdbxKeyCommon.USER_NAME), isA<PlainValue>());
    });

    test('custom fields: protection by flag or name, empty values skipped, collisions numbered', () {
      final result = _build(_batch([_fullItem()]));
      final e = _titled(result.file, 'Bank');

      expect(e.getString(KdbxKey('PIN')), isA<ProtectedValue>());
      expect(_str(e, 'PIN'), '1234');
      expect(e.getString(KdbxKey('Notes (2)')), isA<PlainValue>(), reason: 'Notes collides, case-insensitively');
      expect(e.getString(KdbxKey('password (2)')), isA<ProtectedValue>(), reason: 'Password collides and is secret');
      expect(_str(e, 'password (2)'), 'hunter2');
      expect(e.getString(KdbxKey('Hidden')), isA<ProtectedValue>());
      expect(e.getString(KdbxKey('Plain')), isA<PlainValue>());
      expect(e.getString(KdbxKey('Empty')), isNull);
      // The password is never overwritten by a custom field.
      expect(_text(e, KdbxKeyCommon.PASSWORD), 'p@ssword');
    });

    test('a field that collides with an earlier custom field is numbered', () {
      final result = _build(
        _batch([
          ImportedItem(
            title: 'T',
            fields: [
              const ImportedField('Code', 'a'),
              const ImportedField('code', 'b'),
              const ImportedField('CODE', 'c'),
            ],
          ),
        ]),
      );
      final e = _allEntries(result.file).single;
      expect(_str(e, 'Code'), 'a');
      expect(_str(e, 'code (2)'), 'b');
      expect(_str(e, 'CODE (3)'), 'c');
    });

    test('control characters are removed and reported once for the batch', () {
      final result = _build(
        _batch([
          ImportedItem(title: 'A\u0001', notes: 'x\u0002y', password: 'p\u0003'),
          ImportedItem(title: 'B\u0004'),
        ]),
      );
      expect(_str(_titled(result.file, 'A'), 'Notes'), 'xy');
      expect(_text(_titled(result.file, 'A'), KdbxKeyCommon.PASSWORD), 'p');
      expect(_titled(result.file, 'B'), isNotNull);
      final codes = result.issues.map((i) => i.code).where((c) => c == ImportIssueCodes.controlCharsRemoved);
      expect(codes.length, 1);
    });

    test('clean batches report no control characters', () {
      final result = _build(_batch([ImportedItem(title: 'Clean', notes: 'a\r\nb')]));
      expect(result.issues.where((i) => i.code == ImportIssueCodes.controlCharsRemoved), isEmpty);
    });
  });

  group('URLs, Android packages and browser settings', () {
    test('URL, extra URLs, Android packages and iOS apps', () {
      final result = _build(_batch([_fullItem()]));
      final e = _titled(result.file, 'Bank');
      expect(e.browserSettings.includeUrls.map((p) => p.toString()), ['https://m.bank.example.com']);
      expect(e.androidPackageNames, ['com.other', 'com.bank.app']);
      expect(_str(e, 'URL'), 'https://bank.example.com/login');

      final ios = result.issues.where((i) => i.code == ImportIssueCodes.iosAppDropped).toList();
      expect(ios.length, 1);
      expect(ios.single.detail, '1');
    });

    test('match accuracy follows the destination default', () {
      MatchAccuracy? accuracyOf(KdbxEntry e) =>
          e.browserSettings.matcherConfigs.singleWhere((m) => m.matcherType == EntryMatcherType.Url).urlMatchMethod;

      // The fork leaves Domain out of the stored JSON, so a missing value means Domain.
      final domain = _build(
        _batch([
          ImportedItem(title: 'T', urls: ['https://a.example.com']),
        ]),
      );
      expect(accuracyOf(_allEntries(domain.file).single) ?? MatchAccuracy.Domain, MatchAccuracy.Domain);
    });

    test('an entry with no URLs has no extra URLs and no Android packages', () {
      final result = _build(_batch([ImportedItem(title: 'Bare', password: 'x')]));
      final e = _allEntries(result.file).single;
      expect(e.browserSettings.includeUrls, isEmpty);
      expect(e.androidPackageNames, isEmpty);
    });
  });

  group('OTP', () {
    test('a recognised secret becomes a protected otpauth URI', () {
      final result = _build(_batch([ImportedItem(title: 'T', otp: 'jbsw y3dp ehpk 3pxp')]));
      final e = _allEntries(result.file).single;
      expect(e.getString(KdbxKeyCommon.OTP), isA<ProtectedValue>());
      expect(_text(e, KdbxKeyCommon.OTP), contains('secret=JBSWY3DPEHPK3PXP'));
      expect(result.issues, isEmpty);
    });

    test('an unrecognised value is kept in a protected field and reported without the secret', () {
      const raw = 'not base32 !!';
      final result = _build(_batch([ImportedItem(title: 'Odd', otp: raw, sourceId: 'row 7')]));
      final e = _allEntries(result.file).single;
      expect(e.getString(KdbxKeyCommon.OTP), isNull);
      expect(e.getString(KdbxKey('TOTP (not recognised)')), isA<ProtectedValue>());
      expect(_str(e, 'TOTP (not recognised)'), raw);

      expect(result.issues.single.code, ImportIssueCodes.otpNotRecognised);
      expect(result.issues.single.row, isNull);
      expect(result.issues.single.detail, 'row 7');
    });

    test('steam values are reported with the steam code and never stored as the OTP', () {
      final result = _build(_batch([ImportedItem(title: 'Steam', otp: 'steam://HIDDENSECRET')]));
      final e = _allEntries(result.file).single;
      expect(e.getString(KdbxKeyCommon.OTP), isNull);
      expect(_str(e, 'TOTP (not recognised)'), 'steam://HIDDENSECRET');
      expect(result.issues.single.code, ImportIssueCodes.steamOtp);
      expect(result.issues.single.detail?.contains('HIDDENSECRET') ?? false, isFalse);
    });
  });

  group('groups, tags and times', () {
    test('nested groups are created once per path and reused', () {
      final result = _build(
        _batch([
          ImportedItem(title: 'One', groupPath: ['Work', 'Banks']),
          ImportedItem(title: 'Two', groupPath: ['Work', 'Banks']),
          ImportedItem(title: 'Three', groupPath: ['Work']),
          ImportedItem(title: 'Four'),
        ]),
      );
      final root = result.file.body.rootGroup;
      expect(root.groups.keys.length, 1, reason: 'only Work at the top');
      final work = _group(root, 'Work');
      expect(work.groups.keys.length, 1);
      final banks = _group(work, 'Banks');
      expect(banks.getAllEntries().values.map((e) => _str(e, 'Title')), ['One', 'Two']);
      expect(work.entries.values.map((e) => _str(e, 'Title')), ['Three']);
      expect(root.entries.values.map((e) => _str(e, 'Title')), ['Four']);
    });

    test('tags include the item tags, Favourite, Archived and the source tag, without duplicates', () {
      final result = _build(
        _batch([
          ImportedItem(title: 'T', tags: ['x', 'x', 'y'], favourite: true, archived: true),
          ImportedItem(title: 'U'),
        ]),
      );
      final t = _titled(result.file, 'T');
      expect(t.tags.get(), ['x', 'y', 'Favourite', 'Archived', _sourceTag]);
      final u = _titled(result.file, 'U');
      expect(u.tags.get(), [_sourceTag]);
    });

    test('missing times default to now, and explicit times are kept', () {
      final before = DateTime.now().toUtc();
      final result = _build(
        _batch([ImportedItem(title: 'Now'), ImportedItem(title: 'Given', created: DateTime.utc(2000))]),
      );
      final after = DateTime.now().toUtc();

      final now = _titled(result.file, 'Now');
      final created = now.times.creationTime.get()!;
      expect(created.isBefore(before.subtract(const Duration(seconds: 1))), isFalse);
      expect(created.isAfter(after.add(const Duration(seconds: 1))), isFalse);
      expect(now.times.lastModificationTime.get(), created);

      final given = _titled(result.file, 'Given');
      expect(given.times.creationTime.get(), DateTime.utc(2000));
      expect(
        given.times.lastModificationTime.get()!.isAfter(DateTime.utc(2000)),
        isTrue,
        reason: 'modified defaults to now',
      );
    });
  });

  group('kind to icon', () {
    test('each kind gets its icon', () {
      final expected = {
        ImportItemKind.login: KdbxIcon.Key,
        ImportItemKind.note: KdbxIcon.Note,
        ImportItemKind.card: KdbxIcon.Money,
        ImportItemKind.bankAccount: KdbxIcon.Money,
        ImportItemKind.identity: KdbxIcon.Identity,
        ImportItemKind.sshKey: KdbxIcon.TerminalEncrypted,
        ImportItemKind.wifi: KdbxIcon.NetworkServer,
        ImportItemKind.document: KdbxIcon.Package,
        ImportItemKind.other: KdbxIcon.Key,
      };
      final result = _build(_batch([for (final kind in expected.keys) ImportedItem(title: kind.name, kind: kind)]));
      for (final entry in expected.entries) {
        expect(_titled(result.file, entry.key.name).icon.get(), entry.value, reason: entry.key.name);
      }
    });
  });

  group('password history', () {
    test('history is oldest first, each copy has its own password and time, and the entry keeps its password', () {
      final result = _build(_batch([_fullItem()]));
      final e = _titled(result.file, 'Bank');
      expect(e.history.map((h) => h.getString(KdbxKeyCommon.PASSWORD)?.getText()), ['old1', 'old2']);
      expect(e.history.map((h) => h.times.lastModificationTime.get()), [
        DateTime.utc(2018, 1, 1, 10),
        DateTime.utc(2019, 3, 1, 10),
      ]);
      expect(e.history.every((h) => h.getString(KdbxKeyCommon.PASSWORD) is ProtectedValue), isTrue);
      expect(_text(e, KdbxKeyCommon.PASSWORD), 'p@ssword');
      expect(e.history.every((h) => h.history.isEmpty), isTrue);
    });

    test('keeps source order when some times are missing', () {
      final result = _build(
        _batch([
          ImportedItem(
            title: 'H',
            modified: DateTime.utc(2022),
            passwordHistory: [
              ImportedPasswordHistory('second'),
              ImportedPasswordHistory('first', time: DateTime.utc(2001)),
            ],
          ),
        ]),
      );
      final e = _allEntries(result.file).single;
      expect(e.history.map((h) => h.getString(KdbxKeyCommon.PASSWORD)?.getText()), ['second', 'first']);
      expect(e.history.first.times.lastModificationTime.get(), DateTime.utc(2022));
    });

    test('capped at the destination historyMaxItems, keeping the most recent', () {
      final result = _build(
        _batch([
          ImportedItem(
            title: 'Capped',
            passwordHistory: [
              ImportedPasswordHistory('a', time: DateTime.utc(2001)),
              ImportedPasswordHistory('b', time: DateTime.utc(2002)),
              ImportedPasswordHistory('c', time: DateTime.utc(2003)),
            ],
          ),
        ]),
        meta: _meta(historyMaxItems: 2),
      );
      final e = _allEntries(result.file).single;
      expect(e.history.map((h) => h.getString(KdbxKeyCommon.PASSWORD)?.getText()), ['b', 'c']);
    });
  });

  group('attachments', () {
    test('attachments become unprotected binaries under their base name', () {
      final result = _build(_batch([_fullItem()]));
      final e = _titled(result.file, 'Bank');
      final binary = e.getBinary(KdbxKey('statement.pdf'));
      expect(binary, isNotNull);
      expect(binary!.isProtected, isFalse);
      expect(binary.value, [1, 2, 3]);
      expect(result.issues.where((i) => i.code == ImportIssueCodes.largeAttachments), isEmpty);
    });

    test('more than 10 MiB in total gives one warning and does not fail', () {
      final big = Uint8List(6 * 1024 * 1024);
      final result = _build(
        _batch([
          ImportedItem(title: 'A', attachments: [ImportedAttachment('a.bin', big)]),
          ImportedItem(title: 'B', attachments: [ImportedAttachment('b.bin', big)]),
        ]),
      );
      expect(result.issues.where((i) => i.code == ImportIssueCodes.largeAttachments).length, 1);
      expect(_titled(result.file, 'B').getBinary(KdbxKey('b.bin')), isNotNull);
    });
  });

  test('batch issues are not repeated and no items are de-duplicated', () {
    final result = _build(
      _batch([
        ImportedItem(title: 'Same', username: 'u', password: 'p'),
        ImportedItem(title: 'Same', username: 'u', password: 'p'),
      ]),
    );
    expect(_allEntries(result.file).where((e) => _str(e, 'Title') == 'Same').length, 2);
    expect(result.issues, isEmpty);
  });

  group('import into a destination', () {
    test('survives import, save and re-read, with group name, nesting and protection', () async {
      final built = _build(
        _batch([_fullItem(), ImportedItem(title: 'Note', kind: ImportItemKind.note, notes: 'n')]),
        meta: _meta(protectNotes: true),
      );

      final destination = KdbxFormat(
        null,
        null,
      ).create(Credentials(ProtectedValue.fromString('pw')), 'dest', header: KdbxHeader.createV3());
      final importedGroup = destination.import(built.file, groupName: 'Imported from Test');
      expect(importedGroup.name.get(), 'Imported from Test');
      expect(importedGroup.parent, destination.body.rootGroup);

      final bytes = await destination.save();
      final reread = await KdbxFormat(null, null).read(bytes, Credentials(ProtectedValue.fromString('pw')));

      final group = _group(reread.body.rootGroup, 'Imported from Test');
      final work = _group(group, 'Work');
      final banks = _group(work, 'Banks');
      final e = banks.entries.values.single;

      _expectFullEntry(e, notesProtected: true);
      expect(e.getString(KdbxKeyCommon.TITLE), isA<PlainValue>());
      expect(e.getString(KdbxKey('password (2)')), isA<ProtectedValue>());
      expect(e.getString(KdbxKey('PIN')), isA<ProtectedValue>());
      expect(e.history.map((h) => h.getString(KdbxKeyCommon.PASSWORD)?.getText()), ['old1', 'old2']);
      expect(e.getBinary(KdbxKey('statement.pdf'))!.value, [1, 2, 3]);
      expect(e.tags.get(), contains('Favourite'));

      final note = group.entries.values.single;
      expect(_str(note, 'Title'), 'Note');
      expect(note.getString(KdbxKeyCommon.NOTES), isA<ProtectedValue>());
      expect(note.icon.get(), KdbxIcon.Note);
    });

    test('unprotected notes stay plain after re-read when the destination does not protect them', () async {
      final built = _build(
        _batch([ImportedItem(title: 'Plain', notes: 'hello')]),
        meta: _meta(),
      );
      final destination = KdbxFormat(
        null,
        null,
      ).create(Credentials(ProtectedValue.fromString('pw')), 'dest', header: KdbxHeader.createV3());
      destination.import(built.file, groupName: 'G');
      final bytes = await destination.save();
      final reread = await KdbxFormat(null, null).read(bytes, Credentials(ProtectedValue.fromString('pw')));
      final e = _group(reread.body.rootGroup, 'G').entries.values.single;
      expect(e.getString(KdbxKeyCommon.NOTES), isA<PlainValue>());
      expect(_str(e, 'Notes'), 'hello');
    });
  });

  group('HTTP realm', () {
    test('httpRealm is stored in the browser settings, not as a field, and survives save and re-read', () async {
      final built = _build(
        _batch([ImportedItem(title: 'Intranet', httpRealm: 'Example Intranet'), ImportedItem(title: 'Plain')]),
      );
      expect(_str(_titled(built.file, 'Intranet'), 'HTTP realm'), isNull);
      expect(_titled(built.file, 'Intranet').browserSettings.realm, 'Example Intranet');

      final destination = KdbxFormat(
        null,
        null,
      ).create(Credentials(ProtectedValue.fromString('pw')), 'dest', header: KdbxHeader.createV3());
      destination.import(built.file, groupName: 'G');
      final bytes = await destination.save();
      final reread = await KdbxFormat(null, null).read(bytes, Credentials(ProtectedValue.fromString('pw')));

      expect(_titled(reread, 'Intranet').browserSettings.realm, 'Example Intranet');
      expect(_titled(reread, 'Plain').browserSettings.realm, isNull);
    });
  });

  group('passkeys', () {
    const id = 'sNTh8Sw6TV6PYHGCk6S1xg';
    const pem = '-----BEGIN PRIVATE KEY-----\ncHJpdktleQ==\n-----END PRIVATE KEY-----';

    ImportedPasskey passkey(String relyingParty, {String credentialId = id, String? username, String? userHandle}) =>
        ImportedPasskey(
          credentialId: credentialId,
          privateKeyPem: pem,
          relyingParty: relyingParty,
          username: username,
          userHandle: userHandle,
        );

    test(
      'the first passkey is written as KeePassXC attributes with the right protection, plus the tag and an issue',
      () {
        final built = _build(
          _batch([
            ImportedItem(
              title: 'Site',
              sourceId: 'item 7',
              passkeys: [passkey('site.example.com', username: 'alice', userHandle: 'dXNlcg')],
            ),
          ]),
        );
        final e = _titled(built.file, 'Site');
        expect(e.getString(KdbxKey('KPEX_PASSKEY_USERNAME')), isA<PlainValue>());
        expect(_str(e, 'KPEX_PASSKEY_USERNAME'), 'alice');
        expect(e.getString(KdbxKey('KPEX_PASSKEY_CREDENTIAL_ID')), isA<ProtectedValue>());
        expect(_str(e, 'KPEX_PASSKEY_CREDENTIAL_ID'), id);
        expect(e.getString(KdbxKey('KPEX_PASSKEY_PRIVATE_KEY_PEM')), isA<ProtectedValue>());
        expect(_str(e, 'KPEX_PASSKEY_PRIVATE_KEY_PEM'), pem);
        expect(e.getString(KdbxKey('KPEX_PASSKEY_RELYING_PARTY')), isA<PlainValue>());
        expect(_str(e, 'KPEX_PASSKEY_RELYING_PARTY'), 'site.example.com');
        expect(e.getString(KdbxKey('KPEX_PASSKEY_USER_HANDLE')), isA<ProtectedValue>());
        expect(_str(e, 'KPEX_PASSKEY_USER_HANDLE'), 'dXNlcg');
        expect(e.tags.get(), contains('Passkey'));

        // The preview reports kept passkeys (ImportCubit adds the issue after parsing), not the builder.
        expect(built.issues.where((i) => i.code == ImportIssueCodes.passkeyKept), isEmpty);
      },
    );

    test('empty passkey values are not written', () {
      final built = _build(
        _batch([
          ImportedItem(title: 'Bare', passkeys: [passkey('bare.example.com')]),
        ]),
      );
      final e = _titled(built.file, 'Bare');
      expect(e.getString(KdbxKey('KPEX_PASSKEY_USERNAME')), isNull);
      expect(e.getString(KdbxKey('KPEX_PASSKEY_USER_HANDLE')), isNull);
      expect(_str(e, 'KPEX_PASSKEY_RELYING_PARTY'), 'bare.example.com');
    });

    test('each further passkey gets its own entry with the item title, URL and tags, and nothing else', () {
      final built = _build(
        _batch([
          ImportedItem(
            title: 'Site',
            username: 'alice',
            password: 'pw',
            notes: 'notes',
            urls: ['https://site.example.com'],
            tags: ['work'],
            fields: [const ImportedField('PIN', '1234')],
            attachments: [
              ImportedAttachment('a.txt', Uint8List.fromList([1])),
            ],
            passwordHistory: [const ImportedPasswordHistory('old')],
            passkeys: [
              passkey('site.example.com', credentialId: 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
              passkey('site.example.com', credentialId: 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', username: 'bob'),
              passkey('site.example.com', credentialId: 'cccccccc-cccc-4ccc-8ccc-cccccccccccc'),
            ],
          ),
        ]),
      );
      final all = _allEntries(built.file);
      expect(all.map((e) => _str(e, 'Title')).toList(), ['Site', 'Site (passkey 2)', 'Site (passkey 3)']);

      final second = _titled(built.file, 'Site (passkey 2)');
      expect(_str(second, 'UserName'), 'alice', reason: 'the item username is kept, the passkey one is separate');
      expect(_str(second, 'URL'), 'https://site.example.com');
      expect(second.getString(KdbxKeyCommon.PASSWORD), isNull);
      expect(_str(second, 'Notes'), isNull);
      expect(_str(second, 'PIN'), isNull);
      expect(second.history, isEmpty);
      expect(second.getBinary(KdbxKey('a.txt')), isNull);
      expect(second.tags.get(), containsAll(['work', 'Passkey']));
      expect(_str(second, 'KPEX_PASSKEY_CREDENTIAL_ID'), 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
      expect(_str(second, 'KPEX_PASSKEY_USERNAME'), 'bob');
      expect(_str(second, 'KPEX_PASSKEY_RELYING_PARTY'), 'site.example.com');

      expect(
        _str(_titled(built.file, 'Site (passkey 3)'), 'KPEX_PASSKEY_CREDENTIAL_ID'),
        'cccccccc-cccc-4ccc-8ccc-cccccccccccc',
      );
      final main = _titled(built.file, 'Site');
      expect(_text(main, KdbxKeyCommon.PASSWORD), 'pw');
      expect(_str(main, 'KPEX_PASSKEY_CREDENTIAL_ID'), 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
    });

    test('a source custom field with a KPEX_PASSKEY name is replaced by the passkey attribute', () {
      final built = _build(
        _batch([
          ImportedItem(
            title: 'Clash',
            fields: [const ImportedField('KPEX_PASSKEY_USERNAME', 'from the field')],
            passkeys: [passkey('clash.example.com', username: 'real')],
          ),
          ImportedItem(title: 'NoPasskey', fields: [const ImportedField('KPEX_PASSKEY_USERNAME', 'kept')]),
        ]),
      );
      expect(_str(_titled(built.file, 'Clash'), 'KPEX_PASSKEY_USERNAME'), 'real');
      expect(_str(_titled(built.file, 'NoPasskey'), 'KPEX_PASSKEY_USERNAME'), 'kept');
    });

    test('passkeys and their extra entries survive save and re-read', () async {
      final built = _build(
        _batch([
          ImportedItem(
            title: 'Site',
            urls: ['https://site.example.com'],
            passkeys: [
              passkey('site.example.com', username: 'alice', userHandle: 'dXNlcg'),
              passkey('site.example.com', credentialId: 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'),
            ],
          ),
        ]),
      );
      final destination = KdbxFormat(
        null,
        null,
      ).create(Credentials(ProtectedValue.fromString('pw')), 'dest', header: KdbxHeader.createV3());
      destination.import(built.file, groupName: 'G');
      final bytes = await destination.save();
      final reread = await KdbxFormat(null, null).read(bytes, Credentials(ProtectedValue.fromString('pw')));

      final first = _titled(reread, 'Site');
      expect(_str(first, 'KPEX_PASSKEY_USERNAME'), 'alice');
      expect(first.getString(KdbxKey('KPEX_PASSKEY_CREDENTIAL_ID')), isA<ProtectedValue>());
      expect(first.getString(KdbxKey('KPEX_PASSKEY_USER_HANDLE')), isA<ProtectedValue>());
      expect(first.tags.get(), contains('Passkey'));

      final second = _titled(reread, 'Site (passkey 2)');
      expect(_str(second, 'KPEX_PASSKEY_CREDENTIAL_ID'), 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
      expect(second.getString(KdbxKey('KPEX_PASSKEY_USER_HANDLE')), isNull);
      expect(second.browserSettings.includeUrls, isEmpty);
      expect(_str(second, 'URL'), 'https://site.example.com');
    });
  });

  group('SSH keys from Bitwarden and 1Password', () {
    const vectors = 'test/ssh_agent/vectors';

    String vectorText(String relative) => File('$vectors/$relative').readAsStringSync();

    Uint8List vectorBytes(String relative) => File('$vectors/$relative').readAsBytesSync();

    /// The manifest fingerprint of one vector file.
    String manifestFingerprint(String file) {
      final manifest = jsonDecode(File('$vectors/manifest.json').readAsStringSync()) as Map<String, dynamic>;
      final files = (manifest['files'] as List).cast<Map<String, dynamic>>();
      return files.singleWhere((f) => f['file'] == file)['fingerprint'] as String;
    }

    ImportedItem bitwardenSshItem({required String privateKey, String? publicKey, String name = 'Deploy key'}) {
      final batch = parseBitwardenJsonData({
        'folders': <Map<String, dynamic>>[],
        'collections': <Map<String, dynamic>>[],
        'items': [
          {
            'type': 5,
            'name': name,
            'notes': null,
            'favorite': false,
            'deletedDate': null,
            'folderId': null,
            'collectionIds': null,
            'sshKey': {'privateKey': privateKey, 'publicKey': publicKey, 'keyFingerprint': null},
          },
        ],
      });
      expect(batch.items, hasLength(1));
      return batch.items.single;
    }

    Future<ImportBatch> onePasswordSshBatch(String privateKey) {
      final archive = Archive();
      final data = {
        'accounts': [
          {
            'attrs': {'accountName': 'Test'},
            'vaults': [
              {
                'attrs': {'name': 'Personal'},
                'items': [
                  {
                    'uuid': 'ssh-1',
                    'categoryUuid': '114',
                    'overview': {'title': 'Deploy key'},
                    'details': {
                      'sections': [
                        {
                          'title': '',
                          'fields': [
                            {
                              'title': 'private key',
                              'id': 'private_key',
                              'value': {
                                'sshKey': {
                                  'metadata': {'privateKey': privateKey, 'publicKey': 'ssh-ed25519 AAAA'},
                                },
                              },
                            },
                          ],
                        },
                      ],
                    },
                  },
                ],
              },
            ],
          },
        ],
      };
      final json = utf8.encode(jsonEncode(data));
      archive.addFile(ArchiveFile('export.data', json.length, json));
      final bytes = Uint8List.fromList(ZipEncoder().encode(archive));
      return parse1pux(ImportInput('export.1pux', bytes));
    }

    /// The `KeeAgent.settings` of [entry], read back.
    KeeAgentSettings settingsOf(KdbxEntry entry) =>
        KeeAgentSettings.fromBytes(entry.getBinary(KdbxKey(keeAgentSettingsAttachmentName))!.value);

    test('an OpenSSH key from Bitwarden becomes id_ed25519, its .pub and not-yet-allowed settings', () {
      const file = 'openssh/ed25519-256_plain';
      final privateKey = vectorText(file);
      final item = bitwardenSshItem(privateKey: privateKey, publicKey: 'ssh-ed25519 AAAA alice@example');
      final result = _build(_batch([item]));
      expect(result.issues, isEmpty);
      final entry = _titled(result.file, 'Deploy key');

      // The string fields are unchanged: the private key stays protected in its string field.
      expect(_str(entry, 'Public key'), 'ssh-ed25519 AAAA alice@example');
      expect(entry.getString(KdbxKey('Private key')), isA<ProtectedValue>());
      expect(_str(entry, 'Private key'), privateKey);

      final key = entry.getBinary(KdbxKey('id_ed25519'))!;
      expect(key.isProtected, isTrue);
      expect(key.value, vectorBytes(file), reason: 'an OpenSSH key is kept byte for byte');

      final pub = entry.getBinary(KdbxKey('id_ed25519.pub'))!;
      expect(pub.isProtected, isFalse);
      final pubText = utf8.decode(pub.value);
      expect(pubText, endsWith('\n'));
      // The .pub line is `type base64-blob comment`; its fingerprint is SHA-256 of the blob, as ssh-keygen -lf shows.
      final blob = base64.decode(pubText.trim().split(' ')[1]);
      final fingerprint = 'SHA256:${base64.encode(sha256.convert(blob).bytes).replaceAll('=', '')}';
      expect(fingerprint, manifestFingerprint(file));

      final settingsBinary = entry.getBinary(KdbxKey(keeAgentSettingsAttachmentName))!;
      expect(settingsBinary.isProtected, isFalse);
      final settings = settingsOf(entry);
      expect(settings.allowUseOfSshKey, isFalse);
      expect(settings.addAtDatabaseOpen, isTrue);
      expect(settings.location.selectedType, KeeAgentLocationType.attachment);
      expect(settings.location.attachmentName, 'id_ed25519');
    });

    test('the imported entry reads as an SSH key entry: not allowed yet, with its key and .pub found', () {
      final item = bitwardenSshItem(privateKey: vectorText('openssh/ed25519-256_plain'));
      final entry = _titled(_build(_batch([item])).file, 'Deploy key');
      final info = SshKeyEntryInfo.read(entry);
      expect(info.status, SshKeyEntryStatus.notAllowed);
      expect(info.keyAttachmentName, 'id_ed25519');
      expect(info.keyBytes, isNotNull);
      expect(info.publicKeySource, SshPublicKeySource.publicKeyFile);
      expect(info.publicKeyBytes, isNotNull);
    });

    test('a PKCS#8 RSA key from 1Password is converted to OpenSSH, with the same public key', () async {
      const file = 'pkcs8/rsa-2048_plain.pem';
      final source = vectorText(file);
      final batch = await onePasswordSshBatch(source);
      expect(batch.items, hasLength(1));
      expect(batch.issues, isEmpty);
      final item = batch.items.single;
      expect(item.kind, ImportItemKind.sshKey);

      final result = _build(_batch([item]));
      expect(result.issues, isEmpty);
      final entry = _titled(result.file, 'Deploy key');
      expect(_str(entry, 'private key'), source);
      expect(entry.getString(KdbxKey('private key')), isA<ProtectedValue>());

      final key = entry.getBinary(KdbxKey('id_rsa'))!;
      expect(key.isProtected, isTrue);
      final converted = utf8.decode(key.value);
      expect(converted, startsWith('-----BEGIN OPENSSH PRIVATE KEY-----'));

      final sourceParsed = parseSshKeyFile(Uint8List.fromList(utf8.encode(source)));
      final convertedParsed = parseSshKeyFile(Uint8List.fromList(key.value));
      expect(sourceParsed, isA<SshKeyParsed>());
      expect(convertedParsed, isA<SshKeyParsed>());
      final sourceKey = (sourceParsed as SshKeyParsed).key;
      final convertedKey = (convertedParsed as SshKeyParsed).key;
      expect(convertedParsed.format, SshKeyFileFormat.openssh);
      expect(convertedKey.publicKey.authorizedKeysLine(), sourceKey.publicKey.authorizedKeysLine());
      expect(
        utf8.decode(entry.getBinary(KdbxKey('id_rsa.pub'))!.value),
        '${sourceKey.publicKey.authorizedKeysLine()}\n',
      );
      expect(settingsOf(entry).location.attachmentName, 'id_rsa');
      expect(settingsOf(entry).allowUseOfSshKey, isFalse);
      expect(SshKeyEntryInfo.read(entry).status, SshKeyEntryStatus.notAllowed);
    });

    test('a key that does not parse leaves the string field alone and adds an issue, without key attachments', () {
      final item = bitwardenSshItem(
        privateKey: '-----BEGIN OPENSSH PRIVATE KEY-----\nTHIS-IS-NOT-A-REAL-KEY\n-----END OPENSSH PRIVATE KEY-----\n',
        name: 'Broken key',
      );
      item.sourceId = 'item 9';
      final result = _build(_batch([item]));
      expect(result.issues.map((i) => (i.code, i.detail)), [(ImportIssueCodes.sshKeyNotConverted, 'item 9')]);
      final entry = _titled(result.file, 'Broken key');
      expect(entry.getString(KdbxKey('Private key')), isA<ProtectedValue>());
      expect(entry.getBinary(KdbxKey('id_ed25519')), isNull);
      expect(entry.getBinary(KdbxKey('id_ed25519.pub')), isNull);
      expect(entry.getBinary(KdbxKey(keeAgentSettingsAttachmentName)), isNull);
    });

    test('an encrypted key needs a passphrase, so it is not converted and gets an issue', () {
      final item = bitwardenSshItem(privateKey: vectorText('openssh/ed25519-256_aes256-ctr'));
      final result = _build(_batch([item]));
      expect(result.issues.map((i) => i.code), [ImportIssueCodes.sshKeyNotConverted]);
      final entry = _titled(result.file, 'Deploy key');
      expect(entry.getBinary(KdbxKey('id_ed25519')), isNull);
      expect(entry.getBinary(KdbxKey(keeAgentSettingsAttachmentName)), isNull);
    });

    test('an Ed25519 PKCS#8 key needs async reading, so it is not converted and gets an issue', () {
      final item = bitwardenSshItem(privateKey: vectorText('pkcs8/ed25519-256_plain.pem'));
      final result = _build(_batch([item]));
      expect(result.issues.map((i) => i.code), [ImportIssueCodes.sshKeyNotConverted]);
      expect(_titled(result.file, 'Deploy key').getBinary(KdbxKey('id_ed25519')), isNull);
    });

    test('an sshKey item without a private key gets no conversion and no issue', () {
      final item = bitwardenSshItem(privateKey: '', publicKey: 'ssh-ed25519 AAAA');
      final result = _build(_batch([item]));
      expect(result.issues, isEmpty);
      final entry = _titled(result.file, 'Deploy key');
      expect(entry.getBinary(KdbxKey(keeAgentSettingsAttachmentName)), isNull);
    });
  });
}
