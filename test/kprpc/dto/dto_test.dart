import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kprpc/dto/configuration.dart';
import 'package:keevault/kprpc/dto/database2.dart';
import 'package:keevault/kprpc/dto/entry2.dart';
import 'package:keevault/kprpc/dto/enums.dart';
import 'package:keevault/kprpc/dto/field.dart';
import 'package:keevault/kprpc/dto/field_matcher.dart';
import 'package:keevault/kprpc/dto/group2.dart';
import 'package:keevault/kprpc/dto/icon.dart';
import 'package:keevault/kprpc/dto/light_entry2.dart';

import '../kprpc_fixtures.g.dart';
import '../test_helpers.dart';
import 'golden_write_params.dart';

/// Which DTO a golden result is, from the case file name (the prefixes are unambiguous).
Object? _parseGoldenResult(String caseFile, Object? result) {
  if (result == null) return null;
  if (caseFile.startsWith('alldatabasesandicons-')) {
    return (result as List).map((item) => DatabaseAndIcons.fromJson(item as Map<String, dynamic>)).toList();
  }
  if (caseFile.startsWith('alldatabases-')) {
    return (result as List).map((item) => Database2.fromJson(item as Map<String, dynamic>)).toList();
  }
  if (caseFile.startsWith('allicons-')) {
    return IconCollection.fromJson(result as Map<String, dynamic>);
  }
  if (caseFile.startsWith('find-')) {
    return (result as List).map((item) => Entry2.fromJson(item as Map<String, dynamic>)).toList();
  }
  if (caseFile.startsWith('addentry-') || caseFile.startsWith('updateentry-')) {
    return Entry2.fromJson(result as Map<String, dynamic>);
  }
  fail('No DTO is known for $caseFile');
}

Object? _serialise(Object? parsed) {
  if (parsed == null) return null;
  if (parsed is List) return parsed.map((item) => (item as dynamic).toJson()).toList();
  return (parsed as dynamic).toJson();
}

/// C# value-type members are always written, even when the request left them out. The requests in
/// `golden_write_params.dart` leave out `matchAccuracy` (which AddEntry and UpdateEntry ignore on input), and some
/// leave out `page` or `type`. The serialised form is compared with those defaults removed where the request
/// did not send them, so that anything else that differs still fails.
const _omittableDefaults = {'matchAccuracy': 0, 'active': false, 'page': 1, 'type': 'Text', 'isMono': false};

Object? _withoutOmittedDefaults(Object? serialised, Object? original) {
  if (serialised is Map && original is Map) {
    final out = <String, Object?>{};
    for (final entry in serialised.entries) {
      final key = entry.key as String;
      if (!original.containsKey(key)) {
        if (_omittableDefaults[key] == entry.value) continue;
        out[key] = entry.value;
      } else {
        out[key] = _withoutOmittedDefaults(entry.value, original[key]);
      }
    }
    return out;
  }
  if (serialised is List && original is List) {
    final count = serialised.length < original.length ? serialised.length : original.length;
    return [
      for (var i = 0; i < serialised.length; i++)
        i < count ? _withoutOmittedDefaults(serialised[i], original[i]) : serialised[i],
    ];
  }
  return serialised;
}

void main() {
  group('golden results', () {
    for (final entry in kprpcGolden.entries) {
      final caseFile = entry.key;
      if (caseFile.endsWith('.state.json') || !caseFile.endsWith('.json')) continue;
      // GeneratePasswordFromProfile answers with a bare string, which is not a DTO (its result is redacted too)
      if (caseFile.startsWith('genprofile-')) continue;
      // The passkey replies are checked by golden_passkey_test.dart, which replays them through the service
      if (caseFile.startsWith('passkey-')) continue;
      final response = jsonDecode(entry.value) as Map<String, dynamic>;
      if (!response.containsKey('result')) continue; // error replies are covered by the dispatcher tests

      test('$caseFile parses and serialises back to the same JSON', () {
        final result = response['result'];
        final parsed = _parseGoldenResult(caseFile, result);
        final again = _serialise(parsed);
        expect(jsonDifference(again, result), isNull);
      });
    }
  });

  group('golden write requests', () {
    for (final entry in kprpcGoldenWriteParams.entries) {
      test('${entry.key} params parse and serialise back to the same JSON', () {
        final params = jsonDecode(entry.value) as List;
        final entryJson = params.first as Map<String, dynamic>;
        final again = _withoutOmittedDefaults(Entry2.fromJson(entryJson).toJson(), entryJson);
        expect(jsonDifference(again, stripNullMembers(entryJson)), isNull);
      });
    }
  });

  group('password leak status export', () {
    test('the members are omitted when null (HibpStatusDtoTests.StatusMembersAreOmittedWhenNull)', () {
      expect(jsonEncode(LightEntry2(title: 't').toJson()), '{"title":"t"}');
    });

    test('a pwned status is written with its count', () {
      final json = LightEntry2(title: 't', passwordLeaked: true, passwordLeakCount: 12345).toJson();
      expect(json['passwordLeaked'], true);
      expect(json['passwordLeakCount'], 12345);
    });

    test('a secure status is written without a count, on a full entry too', () {
      final json = Entry2(title: 't', passwordLeaked: false).toJson();
      expect(json['passwordLeaked'], false);
      expect(json.containsKey('passwordLeakCount'), isFalse);
    });

    test('a full entry inherits the members, and they read back', () {
      final json = Entry2(title: 't', passwordLeaked: true, passwordLeakCount: 2).toJson();
      expect(json.containsKey('passwordLeaked'), isTrue);
      expect(json.containsKey('passwordLeakCount'), isTrue);
      final back = Entry2.fromJson(jsonDecode(jsonEncode(json)) as Map<String, dynamic>);
      expect(back.passwordLeaked, true);
      expect(back.passwordLeakCount, 2);
    });
  });

  group('import', () {
    test('member names match case-insensitively', () {
      final entry = LightEntry2.fromJson({
        'UNIQUEID': 'ABC',
        'Title': 'T',
        'urls': ['https://x.example/'],
      });
      expect(entry.uniqueID, 'ABC');
      expect(entry.title, 'T');
      expect(entry.urls, ['https://x.example/']);
    });

    test('unknown members are ignored, at any depth', () {
      final field = Field.fromJson({
        'uuid': 'u',
        'bogus': {
          'deep': [1, 2, 3],
        },
        'value': 'v',
        'matcherConfigs': [
          {
            'matcherType': 'Custom',
            'futureThing': true,
            'customMatcher': {
              'ids': ['password'],
              'somethingNew': 4,
            },
          },
        ],
      });
      expect(field.uuid, 'u');
      expect(field.value, 'v');
      expect(field.matcherConfigs!.single.customMatcher!.ids, ['password']);
    });

    test('a JSON null is the same as an absent member', () {
      final field = Field.fromJson({'name': null, 'placeholderHandling': null, 'type': null, 'page': null});
      expect(field.name, isNull);
      expect(field.placeholderHandling, isNull);
      expect(field.type, FieldType.text);
      expect(field.page, 1);
    });

    test('enum names are accepted in any case and with surrounding white space', () {
      expect(Field.fromJson({'type': 'password'}).type, FieldType.password);
      expect(Field.fromJson({'type': 'PASSWORD'}).type, FieldType.password);
      expect(Field.fromJson({'type': ' Otp '}).type, FieldType.otp);
      final entry = Entry2.fromJson({'behaviour': 'alwaysautofill'});
      expect(entry.behaviour, EntryAutomationBehaviour.alwaysAutoFill);
    });

    test('an unknown enum name is rejected', () {
      expect(() => Field.fromJson({'type': 'Bogus'}), throwsFormatException);
      expect(() => Entry2.fromJson({'behaviour': 'NeverAutoFill'}), throwsFormatException);
    });

    test('a number where an enum is expected is rejected, as Jayrock rejects it', () {
      expect(() => Field.fromJson({'type': 1}), throwsFormatException);
      expect(() => Entry2.fromJson({'behaviour': 0}), throwsFormatException);
      expect(() => FieldMatcherConfig.fromJson({'matcherType': '2'}), throwsFormatException);
    });

    test('a wrongly typed member is rejected without echoing the value', () {
      final error = _formatExceptionOf(() => Entry2.fromJson({'title': 'hunter2-secret', 'matchAccuracy': 'x'}));
      expect(error.message, contains('matchAccuracy'));
      expect(error.message, isNot(contains('hunter2')));
      expect(() => LightEntry2.fromJson({'title': 42}), throwsFormatException);
      expect(() => LightEntry2.fromJson({'urls': 'https://x.example/'}), throwsFormatException);
    });

    test('the password leak status members are read, and absent or null ones are null', () {
      final entry = LightEntry2.fromJson({'title': 't', 'passwordLeaked': true, 'passwordLeakCount': 12345});
      expect(entry.passwordLeaked, true);
      expect(entry.passwordLeakCount, 12345);
      final full = Entry2.fromJson({'title': 't', 'passwordLeaked': false});
      expect(full.passwordLeaked, false);
      expect(full.passwordLeakCount, isNull);
      final absent = LightEntry2.fromJson({'title': 't'});
      expect(absent.passwordLeaked, isNull);
      expect(absent.passwordLeakCount, isNull);
      final nulls = Entry2.fromJson({'passwordLeaked': null, 'passwordLeakCount': null});
      expect(nulls.passwordLeaked, isNull);
      expect(nulls.passwordLeakCount, isNull);
    });

    test('wrongly typed password leak status members are rejected', () {
      expect(() => LightEntry2.fromJson({'passwordLeaked': 'yes'}), throwsFormatException);
      expect(() => Entry2.fromJson({'passwordLeakCount': 'many'}), throwsFormatException);
    });

    test('an integer member accepts a whole number written as a double', () {
      expect(FieldMatcher.fromJson({'maxLength': 3.0}).maxLength, 3);
    });

    test('a C# default is used when the member is missing', () {
      final database = Database2.fromJson({'name': 'db'});
      expect(database.active, isFalse);
      final entry = Entry2.fromJson({'title': 'x'});
      expect(entry.matchAccuracy, 0);
      expect(entry.fields, isNull);
    });
  });

  group('export', () {
    test('null members are omitted, and the C# value defaults are written', () {
      expect(Entry2(title: 'x').toJson(), {'title': 'x', 'matchAccuracy': 0});
      expect(Field(uuid: 'u').toJson(), {'uuid': 'u', 'page': 1, 'type': 'Text'});
      expect(Database2(name: 'n').toJson(), {'name': 'n', 'active': false});
    });

    test('enums are written as their C# names', () {
      final config = FieldMatcherConfig(
        matcherType: FieldMatcherType.usernameDefaultHeuristic,
        actionOnMatch: MatchAction.weightedBlock,
      );
      expect(config.toJson(), {'matcherType': 'UsernameDefaultHeuristic', 'actionOnMatch': 'WeightedBlock'});
    });

    test('an empty list is written as an empty array and a null list is omitted', () {
      expect(FieldMatcher(ids: const []).toJson(), {'ids': <String>[]});
      expect(FieldMatcher().toJson(), <String, dynamic>{});
    });

    test('the child lists of a group are omitted when null, and an empty list is written', () {
      expect(Group2(title: 'g', childEntries: const []).toJson(), {'title': 'g', 'childEntries': <dynamic>[]});
      expect(Group2(title: 'g').toJson(), {'title': 'g'});
    });

    test('ApplicationMetadata keeps the Jayrock names of the NET members', () {
      final metadata = ApplicationMetadata(keePassVersion: '2.61', nETCLR: '4', nETversion: '4.0');
      expect(metadata.toJson(), {'keePassVersion': '2.61', 'isMono': false, 'nETCLR': '4', 'nETversion': '4.0'});
      final parsed = ApplicationMetadata.fromJson({'NETCLR': '4', 'netversion': '4.0', 'KeePassVersion': '2.61'});
      expect(parsed.nETCLR, '4');
      expect(parsed.nETversion, '4.0');
      expect(parsed.keePassVersion, '2.61');
    });

    test('Configuration round trips', () {
      final json = {
        'knownDatabases': ['/a.kdbx', '/b.kdbx'],
        'autoCommit': true,
      };
      expect(jsonDifference(Configuration.fromJson(json).toJson(), json), isNull);
      expect(Configuration.fromJson({}).toJson(), {'autoCommit': false});
    });

    test('Icon, IconCollection and IconData round trip', () {
      final json = {
        'databaseFilename': 'keevault:abc',
        'databaseIcon': '',
        'customIcons': [
          {'id': '41E734FA71E576FBF00CD8818CA86116', 'icon': 'iVBOR'},
        ],
        'standardIcons': <dynamic>[],
      };
      expect(jsonDifference(IconCollection.fromJson(json).toJson(), json), isNull);
    });
  });

  group('constants', () {
    test('MatchAccuracyEnum has the C# values', () {
      expect(
        {for (final v in MatchAccuracyEnum.values) v.name: v.value},
        {'best': 50, 'close': 40, 'hostnameAndPort': 30, 'hostnameExcludingPort': 20, 'domain': 10, 'none': 0},
      );
      expect(MatchAccuracyEnum.fromValue(40), MatchAccuracyEnum.close);
      expect(MatchAccuracyEnum.fromValue(41), isNull);
    });
  });
}

FormatException _formatExceptionOf(void Function() body) {
  try {
    body();
  } on FormatException catch (e) {
    return e;
  }
  fail('Expected a FormatException');
}
