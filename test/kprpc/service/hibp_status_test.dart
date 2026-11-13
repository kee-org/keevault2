import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart' as k;
import 'package:keevault/kprpc/service/hibp_status.dart';
import 'package:keevault/kprpc/service/kdbx_to_dto.dart';
import 'package:keevault/kprpc/service/vault_port.dart';

/// Ports of `KeePassRPCTest/HibpStatusTests.cs` (`HibpStatusParseTests` and `HibpStatusEntryTests`). The DTO cases
/// (`HibpStatusDtoTests`) are in `test/kprpc/dto/dto_test.dart`; the entries below go through the mapper.
void main() {
  group('HibpStatus.parse, plugin default values', () {
    const cases = <(String, bool?, int?)>[
      ('Pwned (password count: 12345)', true, 12345),
      ('Pwned (password count: 1)', true, 1),
      ('Pwned (password count: 0)', true, 0),
      ('Pwned (password count: 2147483647)', true, 2147483647),
      ('Pwned (password count: 2147483648)', true, null), // too big for an int: leaked, count unknown
      ('Pwned (password count: 99999999999)', true, null),
      ('Pwned (password count: 000000000000000000042)', true, 42),
      ('Pwned (password count: 99999999999999999999999)', true, null),
      ('Pwned', true, null), // BreachCountDetails turned off in the plugin
      ('Pwned (password count: abc)', true, null), // malformed count
      ('Pwned (password count: )', true, null),
      ('Pwned (password count: 12', true, null), // unterminated suffix
      ('Pwned (password count: -5)', true, null),
      ('Pwned (password count: +5)', true, null),
      ('Pwned (password count: 1 2)', true, null),
      ('Pwned (something else)', true, null),
      ('Secure', false, null),
      ('', null, null),
      ('   ', null, null),
      ('Excluded', null, null),
      ('HIBP API error', null, null),
      ('HIBP file not found', null, null),
      ('Pwnedxyz', null, null), // not the pwned text followed by a boundary
      ('Secure extra', null, null),
      ('Something else', null, null),
      ('  pwned  (PASSWORD COUNT:   42 )  ', true, 42), // case and whitespace tolerant
      ('PWNED', true, null),
      ('SECURE', false, null),
      ('  secure ', false, null),
    ];
    for (final (value, leaked, count) in cases) {
      test('"$value" gives leaked $leaked, count $count', () {
        final status = HibpStatus.parse(value);
        expect(status.leaked, leaked);
        expect(status.count, count);
      });
    }

    test('a null value gives no status', () {
      expect(HibpStatus.parse(null), HibpStatus.none);
    });
  });

  test('custom texts are used when configured', () {
    var status = HibpStatus.parse(
      'Kompromittiert (password count: 3)',
      pwnedText: 'Kompromittiert',
      secureText: 'Sicher',
    );
    expect(status.leaked, true);
    expect(status.count, 3);

    status = HibpStatus.parse('Sicher', pwnedText: 'Kompromittiert', secureText: 'Sicher');
    expect(status.leaked, false);
    expect(status.count, isNull);
  });

  test('default texts apply when custom texts are blank', () {
    var status = HibpStatus.parse('Pwned (password count: 7)', pwnedText: '', secureText: '   ');
    expect(status.leaked, true);
    expect(status.count, 7);

    status = HibpStatus.parse('Secure');
    expect(status.leaked, false);
  });

  test('the plugin default text does not match when a custom text is configured', () {
    final status = HibpStatus.parse('Pwned (password count: 7)', pwnedText: 'Kompromittiert', secureText: 'Sicher');
    expect(status.leaked, isNull);
    expect(status.count, isNull);
  });

  group('HibpStatus.readEntry', () {
    String? Function(String) fields(Map<String, String> values) =>
        (name) => values[name];

    test('reads a pwned status from the default column', () {
      final status = HibpStatus.readEntry(fields({'Have I been pwned?': 'Pwned (password count: 12345)'}));
      expect(status.leaked, true);
      expect(status.count, 12345);
    });

    test('reads a secure status from a configured column', () {
      final status = HibpStatus.readEntry(
        fields({'Breach status': 'Secure'}),
        columnName: 'Breach status',
        pwnedText: 'Pwned',
        secureText: 'Secure',
      );
      expect(status.leaked, false);
      expect(status.count, isNull);
    });

    test('a blank column name falls back to the plugin default', () {
      final status = HibpStatus.readEntry(fields({'Have I been pwned?': 'Pwned'}), columnName: '  ');
      expect(status.leaked, true);
      expect(status.count, isNull);
    });

    test('an absent field gives no status', () {
      expect(HibpStatus.readEntry(fields({})), HibpStatus.none);
    });

    test('a status in another column is not read', () {
      final status = HibpStatus.readEntry(
        fields({'Have I been pwned?': 'Pwned (password count: 5)'}),
        columnName: 'Breach status',
      );
      expect(status.leaked, isNull);
      expect(status.count, isNull);
    });
  });

  group('through the mapper', () {
    final file = k.KdbxFormat().create(k.Credentials(k.ProtectedValue.fromString('test')), 'test');
    var counter = 0;
    final mapper = KprpcVaultMapper(
      file: file,
      identity: const KprpcDatabaseIdentity(fileName: 'keevault:test', name: 'test'),
      standardIconsBase64: const [],
      iconCache: KprpcIconCache(),
      uuidGenerator: () => 'uuid-${counter++}',
      onEntryProblem: (entry, problem) {},
    );
    const options = KprpcDtoOptions(iconReferences: true, entryClientMatchers: false, iconSet1: true);

    k.KdbxEntry entryWithStatus(String? value, {String field = 'Have I been pwned?', bool protected = false}) {
      final entry = k.KdbxEntry.create(file, file.body.rootGroup);
      entry.setString(k.KdbxKeyCommon.URL, k.PlainValue('https://bank.example/login'));
      if (value != null) {
        entry.setString(k.KdbxKey(field), protected ? k.ProtectedValue.fromString(value) : k.PlainValue(value));
      }
      return entry;
    }

    void expectStatus(k.KdbxEntry entry, {required bool? leaked, required int? count}) {
      final light = mapper.lightEntry(entry, options: options);
      final full = mapper.fullEntry(entry, matchAccuracy: 0, options: options, abortIfHidden: false)!;
      expect(light.passwordLeaked, leaked);
      expect(light.passwordLeakCount, count);
      expect(full.passwordLeaked, leaked);
      expect(full.passwordLeakCount, count);
      // Absent members are omitted from the JSON.
      for (final json in [light.toJson(), full.toJson()]) {
        expect(json.containsKey('passwordLeaked'), leaked != null);
        expect(json.containsKey('passwordLeakCount'), count != null);
      }
    }

    test('a pwned status with a count', () {
      expectStatus(entryWithStatus('Pwned (password count: 42)'), leaked: true, count: 42);
    });

    test('a pwned status in a protected field', () {
      expectStatus(entryWithStatus('Pwned (password count: 42)', protected: true), leaked: true, count: 42);
    });

    test('a secure status has no count', () {
      expectStatus(entryWithStatus('Secure'), leaked: false, count: null);
    });

    test('an unrecognised status gives neither member', () {
      expectStatus(entryWithStatus('Excluded'), leaked: null, count: null);
    });

    test('an empty status gives neither member', () {
      expectStatus(entryWithStatus(''), leaked: null, count: null);
    });

    test('no field gives neither member', () {
      expectStatus(entryWithStatus(null), leaked: null, count: null);
    });

    test('a status in a field with another name gives neither member', () {
      expectStatus(entryWithStatus('Pwned', field: 'Breach status'), leaked: null, count: null);
    });

    test('reading does not modify the entry', () {
      final entry = entryWithStatus('Pwned (password count: 12345)');
      final modified = DateTime.utc(2020, 1, 2, 3, 4, 5);
      entry.times.lastModificationTime.set(modified);
      final stringCount = entry.stringEntries.length;
      final historyCount = entry.history.length;

      mapper.lightEntry(entry, options: options);
      mapper.fullEntry(entry, matchAccuracy: 0, options: options, abortIfHidden: false);

      expect(entry.times.lastModificationTime.get(), modified);
      expect(entry.stringEntries.length, stringCount);
      expect(entry.history.length, historyCount);
      expect(entry.getString(k.KdbxKey('Have I been pwned?'))?.getText(), 'Pwned (password count: 12345)');
    });
  });
}
