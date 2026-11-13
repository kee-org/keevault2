import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_exceptions.dart';
import 'package:keevault/import/import_format.dart';
import 'package:keevault/import/formats/bitwarden.dart';
import 'package:keevault/import/input/import_input.dart';

final _format = BitwardenFormat();

ImportInput _fixture(String name) {
  final bytes = File('test/fixtures/import/bitwarden/$name').readAsBytesSync();
  return ImportInput(name, bytes);
}

ImportInput _text(String name, String text) => ImportInput(name, Uint8List.fromList(utf8.encode(text)));

ImportInput _otherFixture(String path) {
  final bytes = File('test/fixtures/import/$path').readAsBytesSync();
  return ImportInput(path.split('/').last, bytes);
}

ImportedField? _field(ImportedItem item, String name) {
  for (final field in item.fields) {
    if (field.name == name) return field;
  }
  return null;
}

void main() {
  group('detect', () {
    test('Bitwarden files are yes', () {
      expect(_format.detect(_fixture('bitwarden_export.json')), ImportDetection.yes);
      expect(_format.detect(_fixture('bitwarden_encrypted_pbkdf2.json')), ImportDetection.yes);
      expect(_format.detect(_fixture('bitwarden_export.csv')), ImportDetection.yes);
      expect(_format.detect(_fixture('bitwarden_org_export.csv')), ImportDetection.yes);
    });

    test('other formats are not yes', () {
      for (final path in [
        'generic_csv/basic.csv',
        'chrome/chrome_passwords.csv',
        'lastpass/lastpass_export.csv',
        'dashlane/legacy_export.json',
        'cxf/cxf_export.json',
      ]) {
        expect(_format.detect(_otherFixture(path)), isNot(ImportDetection.yes), reason: path);
      }
    });

    test('never throws on junk', () {
      expect(_format.detect(_text('x.json', '{ not json')), ImportDetection.no);
      expect(_format.detect(_text('x.csv', 'a,"unterminated\n1,2')), ImportDetection.no);
      expect(_format.detect(_text('x.csv', '')), ImportDetection.no);
    });
  });

  group('unencrypted JSON', () {
    late ImportBatch batch;

    setUpAll(() async {
      batch = await _format.parse(_fixture('bitwarden_export.json'));
    });

    test('imports the six live items and skips the trashed one', () {
      expect(batch.format, ImportFormatId.bitwarden);
      expect(batch.items.map((i) => i.title), [
        'Example Bank',
        'Router',
        'Wifi details',
        'Example Visa',
        'Alice identity',
        'Example SSH key',
      ]);
      expect(batch.skippedCount, 1);
      expect(batch.skippedReasons, {ImportIssueCodes.skippedTrashed: 1});
      expect(batch.issues, isEmpty);
    });

    test('the login with several URIs, folder, favourite, history and dates', () {
      final item = batch.items[0];
      expect(item.sourceId, 'item 1');
      expect(item.kind, ImportItemKind.login);
      expect(item.groupPath, ['Finance']);
      expect(item.favourite, isTrue);
      expect(item.notes, 'Branch: High Street');
      expect(item.username, 'alice@example.com');
      expect(item.password, 'Correct-Horse-1');
      expect(item.urls, ['https://bank.example.com/login', 'https://m.bank.example.com/']);
      expect(item.androidPackages, ['com.example.bank']);
      expect(item.otp, 'JBSWY3DPEHPK3PXP');
      expect(item.created, DateTime.utc(2021, 1, 1));
      expect(item.modified, DateTime.utc(2025, 1, 2, 3, 4, 5));
      expect(item.passwordHistory.length, 1);
      expect(item.passwordHistory.single.password, 'Old-Horse-0');
      expect(item.passwordHistory.single.time, DateTime.utc(2024, 3, 1, 10));
    });

    test('custom fields keep source order, protection and skip linked fields', () {
      final item = batch.items[0];
      expect(item.fields.map((f) => (f.name, f.value, f.protected)).toList(), [
        ('PIN', '4821', true),
        ('Branch code', '40-00-00', false),
        ('Paperless', 'true', false),
      ]);
    });

    test('a nested folder name is split on / and an unfiled item has no group', () {
      final router = batch.items[1];
      expect(router.groupPath, ['Home', 'Network']);
      expect(router.favourite, isFalse);
      expect(router.urls, ['http://192.168.1.1/']);
      expect(router.androidPackages, isEmpty);
      expect(router.otp, 'otpauth://totp/Router:admin?secret=KRSXG5CTMVRXEZLUKN2XAZLSKNSWG4TFOQ&digits=8');
      expect(router.passwordHistory, isEmpty);
      expect(router.fields, isEmpty);

      expect(batch.items[2].groupPath, isEmpty);
    });

    test('secure note keeps its text as notes', () {
      final note = batch.items[2];
      expect(note.kind, ImportItemKind.note);
      expect(note.notes, 'SSID: ExampleNet\nKey: wifi-secret');
      expect(note.username, isNull);
      expect(note.password, isNull);
      expect(note.urls, isEmpty);
    });

    test('card keeps number and code protected and composes the expiry', () {
      final card = batch.items[3];
      expect(card.kind, ImportItemKind.card);
      expect(card.groupPath, ['Finance']);
      expect(card.fields.map((f) => (f.name, f.value, f.protected)).toList(), [
        ('Cardholder', 'Alice Example', false),
        ('Brand', 'Visa', false),
        ('Card number', '4111111111111111', true),
        ('Expiry', '12/2027', false),
        ('Security code', '123', true),
      ]);
    });

    test('identity keeps each part, protects SSN, passport and licence and joins the address', () {
      final identity = batch.items[4];
      expect(identity.kind, ImportItemKind.identity);
      expect(identity.fields.map((f) => (f.name, f.value, f.protected)).toList(), [
        ('Title', 'Ms', false),
        ('First name', 'Alice', false),
        ('Last name', 'Example', false),
        ('Username', 'alice', false),
        ('Email', 'alice@example.com', false),
        ('Phone', '+44 20 0000 0000', false),
        ('Passport number', '123456789', true),
        ('Address', '1 Example Street\nLondon, EX1 1AA, GB', false),
      ]);
    });

    test('SSH key keeps the private key protected', () {
      final key = batch.items[5];
      expect(key.kind, ImportItemKind.sshKey);
      expect(key.fields.map((f) => (f.name, f.protected)).toList(), [
        ('Public key', false),
        ('Private key', true),
        ('Fingerprint', false),
      ]);
      expect(_field(key, 'Private key')!.value, startsWith('-----BEGIN OPENSSH PRIVATE KEY-----'));
    });
  });

  group('parseBitwardenJsonData', () {
    Map<String, dynamic> export(List<Map<String, dynamic>> items, {List<Map<String, dynamic>>? collections}) => {
      'folders': <Map<String, dynamic>>[],
      'collections': collections ?? <Map<String, dynamic>>[],
      'items': items,
    };

    Map<String, dynamic> login({Object? totp, List<String> uris = const [], Object? fido2}) => {
      'username': 'alice',
      'password': 'pw',
      'totp': totp,
      'uris': [
        for (final u in uris) {'uri': u, 'match': null},
      ],
      'fido2Credentials': fido2 ?? <Object>[],
    };

    Map<String, dynamic> loginItem(Map<String, dynamic> loginData, {String? folderId, List<String>? collectionIds}) => {
      'type': 1,
      'name': 'Item',
      'deletedDate': null,
      'folderId': folderId,
      'collectionIds': collectionIds,
      'login': loginData,
    };

    test('a Steam TOTP is kept as a protected field with an issue, not as the OTP', () {
      final batch = parseBitwardenJsonData(
        export([loginItem(login(totp: 'steam://HXDMVJECJJWSRB3HWIZR4IFUGFTMXBOZ'))]),
      );
      final item = batch.items.single;
      expect(item.otp, isNull);
      expect(_field(item, 'TOTP (Steam)')!.protected, isTrue);
      expect(batch.issues.single.code, ImportIssueCodes.steamOtp);
      expect(batch.issues.single.detail, 'item 1');
    });

    test('several iosapp URIs give one issue for the batch with the total', () {
      final batch = parseBitwardenJsonData(
        export([
          loginItem(login(uris: ['iosapp://id1', 'https://a.example.com'])),
          loginItem(login(uris: ['iosapp://id2', 'iosapp://id3'])),
        ]),
      );
      expect(batch.items[0].urls, ['https://a.example.com']);
      expect(batch.items[1].urls, isEmpty);
      final dropped = batch.issues.where((i) => i.code == ImportIssueCodes.iosAppDropped).toList();
      expect(dropped.length, 1);
      expect(dropped.single.detail, '3');
      expect(dropped.single.row, isNull);
    });

    test('a passkey becomes an ImportedPasskey; the parser adds no tag, field or issue for it', () {
      final batch = parseBitwardenJsonData(
        export([
          loginItem(
            login(
              uris: ['https://passkey.example.com'],
              fido2: [
                {
                  'credentialId': 'Y3JlZA',
                  'keyValue': 'cHJpdktleQ',
                  'rpId': 'passkey.example.com',
                  'userName': 'alice',
                  'userHandle': 'dXNlcg',
                },
              ],
            ),
          ),
        ]),
      );
      final item = batch.items.single;
      expect(item.tags, isEmpty);
      expect(item.fields, isEmpty);
      expect(item.passkeys, hasLength(1));
      final passkey = item.passkeys.single;
      expect(passkey.credentialId, 'Y3JlZA');
      expect(passkey.privateKeyPem, '-----BEGIN PRIVATE KEY-----\ncHJpdktleQ==\n-----END PRIVATE KEY-----');
      expect(passkey.relyingParty, 'passkey.example.com');
      expect(passkey.username, 'alice');
      expect(passkey.userHandle, 'dXNlcg');
      expect(batch.issues, isEmpty);
      expect(batch.skippedCount, 0);
    });

    test('a UUID credential id is converted to base64url, and every credential is kept', () {
      final batch = parseBitwardenJsonData(
        export([
          loginItem(
            login(
              fido2: [
                {
                  'credentialId': 'b0d4e1f1-2c3a-4d5e-8f60-718293a4b5c6',
                  'keyValue': 'cHJpdktleQ',
                  'rpId': 'one.example.com',
                },
                {'credentialId': 'Y3JlZA', 'keyValue': 'cHJpdktleQ', 'rpId': 'two.example.com'},
              ],
            ),
          ),
        ]),
      );
      final item = batch.items.single;
      expect(item.passkeys.map((p) => (p.credentialId, p.relyingParty)).toList(), [
        ('sNTh8Sw6TV6PYHGCk6S1xg', 'one.example.com'),
        ('Y3JlZA', 'two.example.com'),
      ]);
      expect(item.passkeys.first.username, isNull);
      expect(item.passkeys.first.userHandle, isNull);
    });

    test('a credential with no key, no credential id or no rpId is skipped with an issue, not counted', () {
      final batch = parseBitwardenJsonData(
        export([
          loginItem(
            login(
              fido2: [
                {'credentialId': 'Y3JlZA', 'keyValue': '', 'rpId': 'a.example.com'},
                {'credentialId': '', 'keyValue': 'cHJpdktleQ', 'rpId': 'b.example.com'},
                {'credentialId': 'Y3JlZA', 'keyValue': 'cHJpdktleQ'},
                {'credentialId': 'Y3JlZA', 'keyValue': 'cHJpdktleQ', 'rpId': 'c.example.com'},
              ],
            ),
          ),
        ]),
      );
      final item = batch.items.single;
      expect(item.passkeys.map((p) => p.relyingParty).toList(), ['c.example.com']);
      expect(batch.issues.map((i) => (i.code, i.detail)).toList(), [
        (ImportIssueCodes.skippedPasskey, 'item 1'),
        (ImportIssueCodes.skippedPasskey, 'item 1'),
        (ImportIssueCodes.skippedPasskey, 'item 1'),
      ]);
      expect(batch.skippedCount, 0);
    });

    test('folders and collections map to groups, folder first then the first known collection', () {
      final data = <String, dynamic>{
        'folders': [
          {'id': 'f1', 'name': ' Work / Projects/ '},
        ],
        'collections': [
          {'id': 'c1', 'name': 'Team'},
          {'id': 'c2', 'name': 'Other'},
        ],
        'items': [
          loginItem(login(), folderId: 'f1', collectionIds: ['c1']),
          loginItem(login(), folderId: 'missing', collectionIds: ['zz', 'c2', 'c1']),
          loginItem(login(), collectionIds: ['c1']),
          loginItem(login()),
        ],
      };
      final batch = parseBitwardenJsonData(data);
      expect(batch.items.map((i) => i.groupPath).toList(), [
        ['Work', 'Projects'],
        ['Other'],
        ['Team'],
        <String>[],
      ]);
    });

    test('an item without a password history and without fields is still complete', () {
      final batch = parseBitwardenJsonData(export([loginItem(login())]));
      final item = batch.items.single;
      expect(item.passwordHistory, isEmpty);
      expect(item.fields, isEmpty);
      expect(item.created, isNull);
      expect(item.notes, isNull);
    });

    test('a type 2 custom field is true or false and a type 1 field is protected', () {
      final batch = parseBitwardenJsonData(
        export([
          {
            'type': 1,
            'name': 'Fields',
            'deletedDate': null,
            'fields': [
              {'name': 'Flag', 'value': 'false', 'type': 2},
              {'name': 'Secret', 'value': 'shh', 'type': 1},
              {'name': 'Empty', 'value': '', 'type': 0},
            ],
            'login': login(),
          },
        ]),
      );
      final item = batch.items.single;
      expect(item.fields.map((f) => (f.name, f.value, f.protected)).toList(), [
        ('Flag', 'false', false),
        ('Secret', 'shh', true),
      ]);
    });
  });

  group('personal CSV', () {
    late ImportBatch batch;

    setUpAll(() async {
      batch = await _format.parse(_fixture('bitwarden_export.csv'));
    });

    test('items, groups and kinds', () {
      expect(batch.items.map((i) => i.title), ['Example Bank', 'Router', 'Wifi details']);
      expect(batch.items.map((i) => i.kind), [ImportItemKind.login, ImportItemKind.login, ImportItemKind.note]);
      expect(batch.items.map((i) => i.groupPath).toList(), [
        ['Finance'],
        ['Home', 'Network'],
        <String>[],
      ]);
      expect(batch.items.map((i) => i.sourceId), ['row 2', 'row 4', 'row 5']);
      expect(batch.skippedCount, 0);
      expect(batch.issues, isEmpty);
    });

    test('login values, URLs and OTP', () {
      final bank = batch.items[0];
      expect(bank.favourite, isTrue);
      expect(bank.notes, 'Branch: High Street');
      expect(bank.username, 'alice@example.com');
      expect(bank.password, 'Correct-Horse-1');
      expect(bank.urls, ['https://bank.example.com/login', 'https://m.bank.example.com/']);
      expect(bank.otp, 'JBSWY3DPEHPK3PXP');
      expect(bank.fields.map((f) => (f.name, f.value, f.protected)).toList(), [
        ('PIN', '4821', false),
        ('Branch code', '40-00-00', false),
      ]);

      final router = batch.items[1];
      expect(router.favourite, isFalse);
      expect(router.urls, ['http://192.168.1.1/']);
      expect(router.otp, isNull);
      expect(router.password, 'router-secret');
    });

    test('secure note has no login values and keeps its multi-line notes', () {
      final note = batch.items[2];
      expect(note.username, isNull);
      expect(note.password, isNull);
      expect(note.urls, isEmpty);
      expect(note.notes, 'SSID: ExampleNet\nKey: wifi-secret');
    });
  });

  group('organisation CSV', () {
    late ImportBatch batch;

    setUpAll(() async {
      batch = await _format.parse(_fixture('bitwarden_org_export.csv'));
    });

    test('the first collection is the group, and there is no favourite', () {
      expect(batch.items.map((i) => i.title), ['Build server', 'Social account']);
      expect(batch.items.map((i) => i.groupPath).toList(), [
        ['Engineering'],
        ['Marketing'],
      ]);
      expect(batch.items.map((i) => i.favourite), [false, false]);
      expect(batch.items[0].username, 'builder');
      expect(batch.items[0].password, 'ci-pw');
      expect(batch.items[0].urls, ['https://ci.example.com/']);
      expect(batch.items[1].notes, 'Shared login');
      expect(batch.items[1].otp, isNull);
    });
  });

  group('CSV details', () {
    test('fully empty rows are skipped silently, an empty `name:` line is dropped and a bare line is kept', () async {
      final batch = await _parseCsvText(
        'folder,favorite,type,name,notes,fields,reprompt,login_uri,login_username,login_password,login_totp\n'
        ',,,,,,,,,,\n'
        ',1,login,Thing,,"Kept: yes\nno value here\nBlank: \nPlain:  spaced  ",0,,,,\n',
      );
      expect(batch.items.length, 1);
      final item = batch.items.single;
      expect(item.sourceId, 'row 3');
      expect(item.favourite, isTrue);
      expect(item.fields.map((f) => (f.name, f.value)).toList(), [
        ('Kept', 'yes'),
        ('Field', 'no value here'),
        ('Plain', 'spaced'),
      ]);
      expect(batch.skippedCount, 0);
    });

    test('a CSV steam TOTP is kept as a protected field with an issue', () async {
      final batch = await _parseCsvText(
        'folder,favorite,type,name,notes,fields,reprompt,login_uri,login_username,login_password,login_totp\n'
        ',,login,Steam,,,0,,u,p,steam://ABCDEFGH\n',
      );
      final item = batch.items.single;
      expect(item.otp, isNull);
      expect(_field(item, 'TOTP (Steam)')!.protected, isTrue);
      expect(batch.issues.map((i) => (i.code, i.detail)).toList(), [(ImportIssueCodes.steamOtp, 'row 2')]);
    });

    test('an iosapp URI in a CSV gives the aggregated issue and android packages are extracted', () async {
      final batch = await _parseCsvText(
        'folder,favorite,type,name,notes,fields,reprompt,login_uri,login_username,login_password,login_totp\n'
        'A,,login,One,,,0,"iosapp://x,androidapp://com.example.app",u,p,\n'
        'A,,login,Two,,,0,iosapp://y,u,p,\n',
      );
      expect(batch.items[0].androidPackages, ['com.example.app']);
      expect(batch.items[0].urls, isEmpty);
      expect(batch.issues.where((i) => i.code == ImportIssueCodes.iosAppDropped).single.detail, '2');
    });

    test('a CSV with the bitwarden columns but no name is not detected as Bitwarden', () {
      expect(
        _format.detect(_text('x.csv', 'folder,type,login_uri\nA,login,https://a.example.com\n')),
        ImportDetection.no,
      );
    });
  });

  group('encrypted JSON', () {
    test('needsPassword is true, and parse without a password asks for one', () async {
      final input = _fixture('bitwarden_encrypted_pbkdf2.json');
      expect(_format.needsPassword(input), isTrue);
      expect(_format.detect(input), ImportDetection.yes);
      await expectLater(_format.parse(input), throwsA(isA<ImportPasswordRequired>()));
    });

    test('with the password it decrypts to the same batch as the unencrypted export', () async {
      final batch = await _format.parse(_fixture('bitwarden_encrypted_pbkdf2.json'), password: 'fixture-password');
      expect(batch.items.map((i) => i.title).toList(), [
        'Example Bank',
        'Router',
        'Wifi details',
        'Example Visa',
        'Alice identity',
        'Example SSH key',
      ]);
      expect(batch.skippedCount, 1);
      expect(batch.issues, isEmpty);
    });

    test('with the wrong password it is ImportWrongPassword', () async {
      await expectLater(
        _format.parse(_fixture('bitwarden_encrypted_pbkdf2.json'), password: 'wrong'),
        throwsA(isA<ImportWrongPassword>()),
      );
    });

    test('an account-restricted export is rejected from parse and does not need a password', () async {
      final json = jsonDecode(utf8.decode(_fixture('bitwarden_encrypted_pbkdf2.json').bytes)) as Map<String, dynamic>;
      json.remove('passwordProtected');
      json.remove('salt');
      final input = _text('restricted.json', jsonEncode(json));

      expect(_format.detect(input), ImportDetection.yes);
      expect(_format.needsPassword(input), isFalse);
      await expectLater(
        _format.parse(input),
        throwsA(
          isA<ImportFormatException>().having((e) => e.code, 'code', ImportErrorCodes.bitwardenAccountRestricted),
        ),
      );
      await expectLater(_format.parse(input, password: 'fixture-password'), throwsA(isA<ImportFormatException>()));
    });
  });
}

Future<ImportBatch> _parseCsvText(String text) => _format.parse(_text('inline.csv', text));
