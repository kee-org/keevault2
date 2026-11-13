import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart' as k;
import 'package:keevault/kprpc/jsonrpc/dispatcher.dart';
import 'package:keevault/kprpc/service/entry_expiry.dart';
import 'package:keevault/kprpc/service/kdbx_to_dto.dart';
import 'package:keevault/kprpc/service/vault_port.dart';

// Port of KeePassRPCTest/EntryExpiryTests.cs, `EntryExpiryWriteTests`, plus the cases of .NET's `DateTime.TryParseExact`
// for the two write formats that the C# tests do not list (checked against Mono's implementation of it). The read side
// (`EntryExpiry.ToDtoValue`) is covered by entry_expiry_dto_test.dart.

final _sample = DateTime.utc(2026, 12, 31, 23, 59, 58);
const _sampleIso = '2026-12-31T23:59:58Z';
final _oldModified = DateTime.utc(2020, 1, 2, 3, 4, 5);

KprpcMethodException _rejection(String value) {
  try {
    kprpcParseExpiryDtoValue(value);
  } on KprpcMethodException catch (e) {
    return e;
  }
  fail('expected "$value" to be rejected');
}

void main() {
  group('ParseDtoValue', () {
    test('AbsentValueLeavesExpiryUnchanged', () {
      final request = kprpcParseExpiryDtoValue(null);
      expect(request.change, KprpcExpiryChange.unchanged);
      expect(request.expiryUtc, isNull);
    });

    test('EmptyValueClearsExpiry', () {
      final request = kprpcParseExpiryDtoValue('');
      expect(request.change, KprpcExpiryChange.clear);
      expect(request.expiryUtc, isNull);
    });

    test('UtcTimeSetsExpiry', () {
      final request = kprpcParseExpiryDtoValue(_sampleIso);
      expect(request.change, KprpcExpiryChange.set);
      expect(request.expiryUtc, _sample);
      expect(request.expiryUtc!.isUtc, isTrue);
    });

    test('FractionalSecondsAreAccepted', () {
      final request = kprpcParseExpiryDtoValue('2026-12-31T23:59:58.250Z');
      expect(request.change, KprpcExpiryChange.set);
      expect(request.expiryUtc, _sample.add(const Duration(milliseconds: 250)));
    });

    for (final value in [
      '2026-12-31',
      '2026-12-31T23:59:58+01:00',
      '2026-12-31 23:59:58Z',
      'tomorrow',
      '2026-02-30T00:00:00Z',
      ' ',
    ]) {
      test('MalformedValueIsRejected: "$value"', () {
        final error = _rejection(value);
        expect(error.typeName, 'ArgumentException');
      });
    }

    test('the error message is the C# one, with the received value', () {
      final error = _rejection('tomorrow');
      expect(
        error.message,
        'expiryTime must be an ISO 8601 UTC time such as 2026-12-31T23:59:58Z, '
        'or an empty string to clear the expiry. Received: tomorrow',
      );
    });

    test('ParsedValueIsWrittenBackIdentically', () {
      // The read side formats as EntryExpiry.ToDtoValue does: a stored time goes out as it came in
      final file = k.KdbxFormat().create(k.Credentials(k.ProtectedValue.fromString('test')), 'test');
      final entry = k.KdbxEntry.create(file, file.body.rootGroup);
      entry.setString(k.KdbxKeyCommon.URL, k.PlainValue('https://bank.example/login'));
      kprpcApplyExpiryToEntry(entry, kprpcParseExpiryDtoValue(_sampleIso));
      final mapper = KprpcVaultMapper(
        file: file,
        identity: const KprpcDatabaseIdentity(fileName: 'keevault:test', name: 'test'),
        standardIconsBase64: const [],
        iconCache: KprpcIconCache(),
        uuidGenerator: () => 'u',
        onEntryProblem: (entry, problem) {},
      );
      const options = KprpcDtoOptions(iconReferences: true, entryClientMatchers: false, iconSet1: true);
      expect(mapper.lightEntry(entry, options: options).expiryTime, _sampleIso);
    });

    group('what .NET TryParseExact accepts', () {
      test('every boundary of the date and time fields', () {
        expect(kprpcParseExpiryDtoValue('0001-01-01T00:00:00Z').expiryUtc, DateTime.utc(1));
        expect(kprpcParseExpiryDtoValue('9999-12-31T23:59:59Z').expiryUtc, DateTime.utc(9999, 12, 31, 23, 59, 59));
        expect(kprpcParseExpiryDtoValue('2028-02-29T00:00:00Z').expiryUtc, DateTime.utc(2028, 2, 29));
        expect(kprpcParseExpiryDtoValue('2026-12-31T23:59:59Z').expiryUtc, DateTime.utc(2026, 12, 31, 23, 59, 59));
      });

      test('a fraction has 1 to 7 digits, and a bare dot is allowed', () {
        expect(
          kprpcParseExpiryDtoValue('2026-12-31T23:59:58.1Z').expiryUtc,
          _sample.add(const Duration(milliseconds: 100)),
        );
        expect(
          kprpcParseExpiryDtoValue('2026-12-31T23:59:58.25Z').expiryUtc,
          _sample.add(const Duration(milliseconds: 250)),
        );
        expect(
          kprpcParseExpiryDtoValue('2026-12-31T23:59:58.2500000Z').expiryUtc,
          _sample.add(const Duration(milliseconds: 250)),
        );
        expect(kprpcParseExpiryDtoValue('2026-12-31T23:59:58.Z').expiryUtc, _sample);
      });

      test('the seventh fraction digit (100 nanoseconds) is below Dart resolution and is dropped', () {
        expect(
          kprpcParseExpiryDtoValue('2026-12-31T23:59:58.1234567Z').expiryUtc,
          _sample.add(const Duration(microseconds: 123456)),
        );
        expect(kprpcParseExpiryDtoValue('2026-12-31T23:59:58.0000001Z').expiryUtc, _sample);
        expect(
          kprpcParseExpiryDtoValue('9999-12-31T23:59:59.9999999Z').expiryUtc,
          DateTime.utc(9999, 12, 31, 23, 59, 59, 999, 999),
        );
      });
    });

    group('what .NET TryParseExact rejects', () {
      for (final value in [
        ' 2026-12-31T23:59:58Z',
        '2026-12-31T23:59:58Z ',
        '2026-12-31T23:59:58Z\n',
        '2026-12-31T23:59:58Z\t',
        '2026-12-31T23:59:58z',
        '2026-12-31t23:59:58Z',
        '2026-12-31T23:59:58',
        '2026-12-31T23:59Z',
        'Z',
        '2026-12-31T23:59:58ZZ',
        '2026-12-31T23:59:58.250+01:00',
        '2026-12-31T23:59:58.12345678Z',
        '2026-12-31T23:59:58,250Z',
        '2026-12-31T23:59:58.250 Z',
        '2026-12-31T23:59:58.-1Z',
        '2026-12-31T23:59:58.+1Z',
        '2026-12-31T23:59:58.2e3Z',
        // out of range fields, which Dart would normalise
        '2026-13-01T00:00:00Z',
        '2026-00-10T00:00:00Z',
        '2026-12-00T00:00:00Z',
        '2026-04-31T00:00:00Z',
        '2027-02-29T00:00:00Z',
        '1900-02-29T00:00:00Z',
        '2026-12-31T24:00:00Z',
        '2026-12-31T23:60:00Z',
        '2026-12-31T23:59:60Z',
        '0000-01-01T00:00:00Z',
        // widths
        '26-12-31T23:59:58Z',
        '02026-12-31T23:59:58Z',
        '-2026-12-31T23:59:58Z',
        '2026-1-31T23:59:58Z',
        '2026-12-3T23:59:58Z',
        '2026-12-31T3:59:58Z',
        // digits that are not ASCII
        '٢٠٢٦-12-31T23:59:58Z',
      ]) {
        test('"${value.replaceAll('\n', r'\n').replaceAll('\t', r'\t')}"', () {
          expect(_rejection(value).typeName, 'ArgumentException');
        });
      }

      test('leap years are 29 February in 2000 and 2024, not in 1900 or 2100', () {
        expect(kprpcParseExpiryDtoValue('2000-02-29T00:00:00Z').expiryUtc, DateTime.utc(2000, 2, 29));
        expect(kprpcParseExpiryDtoValue('2024-02-29T00:00:00Z').expiryUtc, DateTime.utc(2024, 2, 29));
        expect(_rejection('2100-02-29T00:00:00Z').typeName, 'ArgumentException');
      });
    });
  });

  group('ApplyToEntry', () {
    late k.KdbxFile file;

    k.KdbxEntry newEntry() {
      final entry = k.KdbxEntry.create(file, file.body.rootGroup);
      entry.times.lastModificationTime.set(_oldModified);
      return entry;
    }

    setUp(() {
      file = k.KdbxFormat().create(k.Credentials(k.ProtectedValue.fromString('test')), 'test');
    });

    test('UnchangedKeepsExistingExpiry', () {
      final entry = newEntry();
      entry.times.expires.set(true);
      entry.times.expiryTime.set(_sample);
      entry.times.lastModificationTime.set(_oldModified);

      kprpcApplyExpiryToEntry(entry, const KprpcExpiryRequest.unchanged());

      expect(entry.times.expires.get(), isTrue);
      expect(entry.times.expiryTime.get(), _sample);
      expect(entry.times.lastModificationTime.get(), _oldModified);
    });

    test('SetMakesEntryExpireAtTheGivenTime', () {
      final entry = newEntry();

      kprpcApplyExpiryToEntry(entry, KprpcExpiryRequest.set(_sample));

      expect(entry.times.expires.get(), isTrue);
      expect(entry.times.expiryTime.get(), _sample);
      expect(entry.times.lastModificationTime.get(), isNot(_oldModified));
      expect(entry.times.lastModificationTime.get()!.isAfter(_oldModified), isTrue);
    });

    test('ClearMakesEntryNeverExpire', () {
      final entry = newEntry();
      entry.times.expires.set(true);
      entry.times.expiryTime.set(_sample);
      entry.times.lastModificationTime.set(_oldModified);

      kprpcApplyExpiryToEntry(entry, const KprpcExpiryRequest.clear());

      expect(entry.times.expires.get(), isFalse);
      expect(entry.times.lastModificationTime.get(), isNot(_oldModified));
    });
  });
}
