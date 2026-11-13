import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart' as k;
import 'package:keevault/kprpc/dto/entry2.dart';
import 'package:keevault/kprpc/dto/enums.dart' as dto;
import 'package:keevault/kprpc/dto/field.dart' as dto;
import 'package:keevault/kprpc/dto/field_matcher.dart' as dto;
import 'package:keevault/kprpc/dto/entry_matcher.dart' as dto;
import 'package:keevault/kprpc/dto/kdbx_conversions.dart';

import '../kprpc_fixtures.g.dart';
import '../test_helpers.dart';

/// kdbx lists cannot tell null from empty, so the conversion writes no member for an empty array. The expected
/// JSON is compared with the empty arrays removed.
Object? _withoutEmptyArrays(Object? value) {
  if (value is Map) {
    final out = <String, Object?>{};
    for (final entry in value.entries) {
      final child = _withoutEmptyArrays(entry.value);
      if (child is List && child.isEmpty) continue;
      out[entry.key as String] = child;
    }
    return out;
  }
  if (value is List) return value.map(_withoutEmptyArrays).toList();
  return value;
}

void main() {
  test('every golden field matcher config survives DTO -> kdbx -> DTO', () {
    final response = jsonDecode(kprpcGolden['find-31-client-matchers-exact.json']!) as Map<String, dynamic>;
    final entries = (response['result'] as List).map((e) => Entry2.fromJson(e as Map<String, dynamic>));
    var checked = 0;
    for (final entry in entries) {
      for (final field in entry.fields ?? const <dto.ResolvedField>[]) {
        for (final config in field.matcherConfigs ?? const <dto.FieldMatcherConfig>[]) {
          final back = dtoFieldMatcherConfigFromKdbx(kdbxFieldMatcherConfigFromDto(config));
          expect(jsonDifference(back.toJson(), _withoutEmptyArrays(config.toJson())), isNull);
          checked++;
        }
      }
      for (final config in entry.matcherConfigs ?? const <dto.EntryMatcherConfig>[]) {
        final back = dtoEntryMatcherConfigFromKdbx(kdbxEntryMatcherConfigFromDto(config));
        expect(jsonDifference(back.toJson(), _withoutEmptyArrays(config.toJson())), isNull);
        checked++;
      }
    }
    expect(checked, greaterThan(0));
  });

  test('a kdbx field matcher config exports the DTO shape', () {
    final config = k.FieldMatcherConfig(
      matcherType: k.FieldMatcherType.Custom,
      customMatcher: k.FieldMatcher(
        matchLogic: k.MatcherLogic.Any,
        ids: ['pw'],
        names: ['password'],
        types: ['password'],
        minLength: 1,
      ),
      weight: 2,
      actionOnMatch: k.MatchAction.TotalMatch,
    );
    expect(dtoFieldMatcherConfigFromKdbx(config).toJson(), {
      'matcherType': 'Custom',
      'customMatcher': {
        'matchLogic': 'Any',
        'ids': ['pw'],
        'names': ['password'],
        'types': ['password'],
        'minLength': 1,
      },
      'weight': 2,
      'actionOnMatch': 'TotalMatch',
    });
  });

  test('a DTO field matcher config converts to kdbx lists, with empty ones where the DTO has none', () {
    final config = dto.FieldMatcherConfig(
      matcherType: dto.FieldMatcherType.custom,
      customMatcher: dto.FieldMatcher(ids: ['user'], queries: const []),
    );
    final converted = kdbxFieldMatcherConfigFromDto(config);
    expect(converted.matcherType, k.FieldMatcherType.Custom);
    expect(converted.customMatcher!.ids, ['user']);
    expect(converted.customMatcher!.names, isEmpty);
    expect(converted.customMatcher!.queries, isEmpty);
  });

  test('a URL matcher from the default behaviour exports as the DTO shape', () {
    final config = k.EntryMatcherConfig.forDefaultUrlMatchBehaviour(k.MatchAccuracy.Hostname);
    expect(dtoEntryMatcherConfigFromKdbx(config).toJson(), {'matcherType': 'Url', 'urlMatchMethod': 'Hostname'});
    expect(
      kdbxEntryMatcherConfigFromDto(dto.EntryMatcherConfig(urlMatchMethod: dto.MatchAccuracyMethod.exact))
          .urlMatchMethod,
      k.MatchAccuracy.Exact,
    );
  });

  test('every kdbx enum member maps to the DTO member with the same wire name, and back', () {
    for (final value in k.FieldType.values) {
      expect(dtoFieldFromKdbx(k.Field(type: value)).type.wire, value.name);
      expect(kdbxFieldFromDto(dtoFieldFromKdbx(k.Field(type: value))).type, value);
    }
    for (final value in k.PlaceholderHandling.values) {
      final field = dtoFieldFromKdbx(k.Field(placeholderHandling: value));
      expect(field.placeholderHandling!.wire, value.name);
      expect(kdbxFieldFromDto(field).placeholderHandling, value);
    }
    for (final value in k.BrowserAutoFillBehaviour.values) {
      final behaviour = dtoBehaviourFromKdbx(value);
      expect(behaviour!.wire, value.name);
      expect(kdbxBehaviourFromDto(behaviour), value);
    }
    for (final value in k.MatchAccuracy.values) {
      final method = dtoEntryMatcherConfigFromKdbx(k.EntryMatcherConfig(urlMatchMethod: value)).urlMatchMethod;
      expect(method!.wire, value.name);
    }
    for (final value in k.FieldMatcherType.values) {
      expect(dtoFieldMatcherConfigFromKdbx(k.FieldMatcherConfig(matcherType: value)).matcherType!.wire, value.name);
    }
    for (final value in k.EntryMatcherType.values) {
      expect(dtoEntryMatcherConfigFromKdbx(k.EntryMatcherConfig(matcherType: value)).matcherType!.wire, value.name);
    }
    for (final value in k.MatcherLogic.values) {
      expect(dtoEntryMatcherFromKdbx(k.EntryMatcher(matchLogic: value)).matchLogic!.wire, value.name);
    }
    for (final value in k.MatchAction.values) {
      expect(dtoFieldMatcherConfigFromKdbx(k.FieldMatcherConfig(actionOnMatch: value)).actionOnMatch!.wire, value.name);
    }
  });

  test('a kdbx field with no type is a Text field on the wire', () {
    final field = dtoFieldFromKdbx(k.Field(uuid: 'u', valuePath: 'UserName'));
    expect(field.toJson(), {'uuid': 'u', 'valuePath': 'UserName', 'page': 1, 'type': 'Text'});
  });

  test('a weight that is a fraction in kdbx is truncated on the wire', () {
    final config = dtoFieldMatcherConfigFromKdbx(k.FieldMatcherConfig(weight: 1.5));
    expect(config.weight, 1);
  });
}
