import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_exceptions.dart';
import 'package:keevault/import/formats/onepassword.dart';
import 'package:keevault/import/input/import_input.dart';

const _fixtureRoot = 'test/fixtures/import/onepassword/1pux_contents';

final _format = OnePasswordFormat();

/// Every file of the fixture folder, keyed by its path inside the zip (forward slashes).
Map<String, List<int>> _fixtureFiles() {
  final root = Directory(_fixtureRoot);
  final files = <String, List<int>>{};
  for (final entity in root.listSync(recursive: true)) {
    if (entity is! File) continue;
    final relative = entity.path.substring(root.path.length + 1).replaceAll(r'\', '/');
    files[relative] = entity.readAsBytesSync();
  }
  return files;
}

Map<String, Object?> _fixtureData() =>
    jsonDecode(utf8.decode(File('$_fixtureRoot/export.data').readAsBytesSync())) as Map<String, Object?>;

ImportInput _zipOf(Map<String, List<int>> files) {
  final archive = Archive();
  files.forEach((name, bytes) => archive.addFile(ArchiveFile(name, bytes.length, bytes)));
  return ImportInput('export.1pux', Uint8List.fromList(ZipEncoder().encode(archive)));
}

Map<String, List<int>> _withData(Map<String, List<int>> files, Map<String, Object?> data) => {
  ...files,
  'export.data': utf8.encode(jsonEncode(data)),
};

ImportedItem _item(ImportBatch batch, String title) => batch.items.singleWhere((i) => i.title == title);

List<(String, String, bool)> _fields(ImportedItem item) => [
  for (final f in item.fields) (f.name, f.value, f.protected),
];

DateTime _seconds(int s) => DateTime.fromMillisecondsSinceEpoch(s * 1000, isUtc: true);

void main() {
  group('parse 1PUX fixture', () {
    late ImportBatch batch;

    setUp(() async {
      batch = await _format.parse(_zipOf(_fixtureFiles()));
    });

    test('items, groups and skip counts', () {
      expect(batch.format, ImportFormatId.onepassword);
      expect(batch.issues, isEmpty);
      expect(batch.skippedCount, 0);
      expect(batch.items.map((i) => i.title), [
        'Example Bank',
        'Wifi details',
        'Old Forum',
        'Example Visa',
        'Recovery codes',
      ]);
      expect(batch.items.map((i) => i.groupPath), [
        ['Personal'],
        ['Personal'],
        ['Personal', 'Archive'],
        ['Family Shared'],
        ['Family Shared'],
      ]);
    });

    test('login with TOTP, guarded field, date, email, password history and times', () {
      final bank = _item(batch, 'Example Bank');
      expect(bank.kind, ImportItemKind.login);
      expect(bank.urls, ['https://bank.example.com/login', 'https://m.bank.example.com/']);
      expect(bank.androidPackages, isEmpty);
      expect(bank.username, 'alice@example.com');
      expect(bank.password, 'Correct-Horse-1');
      expect(bank.otp, 'otpauth://totp/Example%20Bank:alice?secret=JBSWY3DPEHPK3PXP&issuer=Example%20Bank');
      expect(bank.notes, 'Branch: High Street');
      expect(bank.favourite, isTrue);
      expect(bank.archived, isFalse);
      expect(bank.tags, ['Finance', 'important']);
      expect(bank.created, _seconds(1609459200));
      expect(bank.modified, _seconds(1700000000));
      expect(bank.sourceId, 'ITEMLOGIN00000000000000001');

      // The checkbox 'remember' is ticked, so it is kept. The TOTP is the OTP and not a field.
      expect(_fields(bank), [
        ('remember', '✓', false),
        ('Security – PIN', '4821', true),
        ('Security – account opened', '2010-01-01', false),
        ('Security – recovery email', 'recovery@example.com', false),
      ]);

      expect(bank.passwordHistory.map((h) => (h.password, h.time)), [
        ('Old-Horse-0', _seconds(1650000000)),
        ('Older-Horse-00', _seconds(1600000000)),
      ]);
    });

    test('secure note with notes only', () {
      final wifi = _item(batch, 'Wifi details');
      expect(wifi.kind, ImportItemKind.note);
      expect(wifi.notes, 'SSID: ExampleNet\nKey: wifi-secret');
      expect(wifi.username, isNull);
      expect(wifi.password, isNull);
      expect(wifi.urls, isEmpty);
      expect(wifi.fields, isEmpty);
      expect(wifi.favourite, isFalse);
    });

    test('archived login goes to the Archive subgroup and keeps its times', () {
      final old = _item(batch, 'Old Forum');
      expect(old.archived, isTrue);
      expect(old.groupPath, ['Personal', 'Archive']);
      expect(old.kind, ImportItemKind.login);
      expect(old.username, 'alice');
      expect(old.password, 'old-forum-pw');
      expect(old.urls, ['https://forum.example.com/']);
      expect(old.created, _seconds(1500000000));
      expect(old.modified, _seconds(1550000000));
      expect(old.fields, isEmpty);
    });

    test('credit card names and protection', () {
      final visa = _item(batch, 'Example Visa');
      expect(visa.kind, ImportItemKind.card);
      expect(visa.groupPath, ['Family Shared']);
      expect(_fields(visa), [
        ('Cardholder', 'Alice Example', false),
        ('Brand', 'visa', false),
        ('Card number', '4111111111111111', true),
        ('Security code', '123', true),
        ('Expiry', '12/2027', false),
      ]);
      expect(visa.created, _seconds(1620000000));
    });

    test('Document with its attachment bytes', () {
      final doc = _item(batch, 'Recovery codes');
      expect(doc.kind, ImportItemKind.document);
      expect(doc.notes, 'Printed copy is in the safe');
      expect(doc.created, _seconds(1630000000));
      expect(doc.attachments, hasLength(1));
      expect(doc.attachments.single.name, 'recovery-codes.txt');
      expect(
        doc.attachments.single.bytes,
        File('$_fixtureRoot/files/doc1abcdefghijklmnopqrstuv__recovery-codes.txt').readAsBytesSync(),
      );
      expect(doc.fields, isEmpty);
    });

    test('item kinds', () {
      expect(
        {for (final i in batch.items) i.title: i.kind},
        {
          'Example Bank': ImportItemKind.login,
          'Wifi details': ImportItemKind.note,
          'Old Forum': ImportItemKind.login,
          'Example Visa': ImportItemKind.card,
          'Recovery codes': ImportItemKind.document,
        },
      );
    });
  });

  group('parse 1PUX variants', () {
    test('every account is read, and with several the account name is the outer group', () async {
      final data = _fixtureData();
      final accounts = (data['accounts'] as List).cast<Map<String, Object?>>();
      final second = jsonDecode(jsonEncode(accounts.single)) as Map<String, Object?>;
      final secondAttrs = Map<String, Object?>.from(second['attrs'] as Map)..remove('accountName');
      second['attrs'] = {...secondAttrs, 'name': 'Bob Example'};
      accounts.add(second);

      final batch = await _format.parse(_zipOf(_withData(_fixtureFiles(), data)));
      expect(batch.issues, isEmpty);
      expect(batch.items, hasLength(10));
      expect(batch.items.take(5).map((i) => i.groupPath.first).toSet(), {'Example Family'});
      expect(batch.items.skip(5).map((i) => i.groupPath.first).toSet(), {'Bob Example'});
      expect(batch.items.skip(5).map((i) => i.title), batch.items.take(5).map((i) => i.title));
      final oldForum = batch.items.where((i) => i.title == 'Old Forum').map((i) => i.groupPath);
      expect(oldForum, [
        ['Example Family', 'Personal', 'Archive'],
        ['Bob Example', 'Personal', 'Archive'],
      ]);
    });

    test('a trashed item is skipped and counted', () async {
      final data = _fixtureData();
      final vault = ((data['accounts'] as List).single as Map)['vaults'] as List;
      final items = ((vault.first as Map)['items'] as List).cast<Map<String, Object?>>();
      items[1]['trashed'] = true;

      final batch = await _format.parse(_zipOf(_withData(_fixtureFiles(), data)));
      expect(batch.items.map((i) => i.title), isNot(contains('Wifi details')));
      expect(batch.items, hasLength(4));
      expect(batch.skippedCount, 1);
      expect(batch.skippedReasons, {ImportIssueCodes.skippedTrashed: 1});
    });

    test('a field over 1 MiB is skipped with an issue, and the rest of the item is kept', () async {
      final data = _fixtureData();
      final vault = ((data['accounts'] as List).single as Map)['vaults'] as List;
      final items = ((vault.first as Map)['items'] as List).cast<Map<String, Object?>>();
      final section = ((items[0]['details'] as Map)['sections'] as List).single as Map<String, Object?>;
      (section['fields'] as List).add({
        'title': 'Huge',
        'id': 'huge',
        'value': {'string': 'x' * (1024 * 1024 + 1)},
        'guarded': false,
      });

      final batch = await _format.parse(_zipOf(_withData(_fixtureFiles(), data)));
      final bank = _item(batch, 'Example Bank');
      expect(bank.fields.map((f) => f.name), isNot(contains('Security – Huge')));
      expect(bank.fields, hasLength(4));
      expect(batch.issues.map((i) => i.code), [ImportIssueCodes.skippedUnsupported]);
      expect(batch.issues.single.detail, 'field too large');
    });

    test('a missing attachment is an issue and the item is kept without it', () async {
      final files = _fixtureFiles()..removeWhere((name, _) => name.startsWith('files/'));
      final batch = await _format.parse(_zipOf(files));
      final doc = _item(batch, 'Recovery codes');
      expect(doc.attachments, isEmpty);
      expect(batch.items, hasLength(5));
      expect(batch.issues.map((i) => i.code), [ImportIssueCodes.skippedUnsupported]);
      expect(batch.issues.single.detail, 'attachment missing');
    });

    test('a zip without export.data is unrecognised', () async {
      await expectLater(
        _format.parse(_zipOf({'other.txt': utf8.encode('x')})),
        throwsA(
          isA<ImportFormatException>()
              .having((e) => e.code, 'code', ImportErrorCodes.unrecognised)
              .having((e) => e.detail, 'detail', 'export.data'),
        ),
      );
    });

    test('export.data that is not JSON is unrecognised', () async {
      await expectLater(
        _format.parse(_zipOf({'export.data': utf8.encode('not json {')})),
        throwsA(isA<ImportFormatException>().having((e) => e.code, 'code', ImportErrorCodes.unrecognised)),
      );
    });
  });
}
