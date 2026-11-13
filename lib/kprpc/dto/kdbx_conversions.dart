/// Conversions between the shared matcher and field DTOs and kdbx.dart's own model (`BrowserEntrySettings` and its
/// parts, in `kdbx/lib/src/kee_vault_model`). The vault stores the kdbx model; the DTOs are only the wire form.
///
/// Enums convert by their wire names, which are the same in both models (the kdbx enum members are the C# names).
///
/// What does not survive a round trip:
///
/// * Null and empty arrays. kdbx lists are never null, so DTO → kdbx turns null into `[]`, and kdbx → DTO turns an
///   empty `ids`, `names`, `types`, `queries`, `labels`, `autocompleteValues` or `pageTitles` into null
///   (the member is then omitted). KeePassRPC sometimes writes `[]` (for example `"queries":[]` after a v1 conversion),
///   and the browser treats an omitted array and an empty one alike.
/// * `weight` is a `num` in kdbx and an integer on the wire. kdbx → DTO truncates a fraction.
/// * `FieldType`, `PlaceholderHandling` and the other enum members that are null on the kdbx side become null on the
///   DTO side, or the DTO default when the DTO member is not nullable (`Field.type` is `FieldType.text`).
library;

import 'package:kdbx/kdbx.dart' as k;
import 'package:keevault/kprpc/dto/entry_matcher.dart' as dto;
import 'package:keevault/kprpc/dto/enums.dart' as dto_enums;
import 'package:keevault/kprpc/dto/field.dart' as dto;
import 'package:keevault/kprpc/dto/field_matcher.dart' as dto;
import 'package:keevault/kprpc/dto/json_support.dart';

T? _toEnum<T extends KprpcWireEnum>(Enum? value, List<T> values) {
  if (value == null) return null;
  return values.firstWhere((candidate) => candidate.wire == value.name);
}

U? _toKdbxEnum<U extends Enum>(KprpcWireEnum? value, List<U> values) {
  if (value == null) return null;
  return values.byName(value.wire);
}

List<String> _strings(List<String>? values) => values ?? <String>[];

/// kdbx lists cannot tell null from empty, so an empty list is written as null (omitted).
List<String>? _nullIfEmpty(List<String> values) => values.isEmpty ? null : List<String>.of(values);

// Field and its matchers.

k.FieldMatcher kdbxFieldMatcherFromDto(dto.FieldMatcher matcher) {
  return k.FieldMatcher(
    matchLogic: _toKdbxEnum(matcher.matchLogic, k.MatcherLogic.values),
    ids: _strings(matcher.ids),
    names: _strings(matcher.names),
    types: _strings(matcher.types),
    queries: _strings(matcher.queries),
    labels: _strings(matcher.labels),
    autocompleteValues: _strings(matcher.autocompleteValues),
    maxLength: matcher.maxLength,
    minLength: matcher.minLength,
  );
}

dto.FieldMatcher dtoFieldMatcherFromKdbx(k.FieldMatcher matcher) {
  return dto.FieldMatcher(
    matchLogic: _toEnum(matcher.matchLogic, dto_enums.MatcherLogic.values),
    ids: _nullIfEmpty(matcher.ids),
    names: _nullIfEmpty(matcher.names),
    types: _nullIfEmpty(matcher.types),
    queries: _nullIfEmpty(matcher.queries),
    labels: _nullIfEmpty(matcher.labels),
    autocompleteValues: _nullIfEmpty(matcher.autocompleteValues),
    maxLength: matcher.maxLength,
    minLength: matcher.minLength,
  );
}

k.FieldMatcherConfig kdbxFieldMatcherConfigFromDto(dto.FieldMatcherConfig config) {
  return k.FieldMatcherConfig(
    matcherType: _toKdbxEnum(config.matcherType, k.FieldMatcherType.values),
    customMatcher: config.customMatcher == null ? null : kdbxFieldMatcherFromDto(config.customMatcher!),
    weight: config.weight,
    actionOnMatch: _toKdbxEnum(config.actionOnMatch, k.MatchAction.values),
  );
}

dto.FieldMatcherConfig dtoFieldMatcherConfigFromKdbx(k.FieldMatcherConfig config) {
  return dto.FieldMatcherConfig(
    matcherType: _toEnum(config.matcherType, dto_enums.FieldMatcherType.values),
    customMatcher: config.customMatcher == null ? null : dtoFieldMatcherFromKdbx(config.customMatcher!),
    weight: config.weight?.toInt(),
    actionOnMatch: _toEnum(config.actionOnMatch, dto_enums.MatchAction.values),
  );
}

k.Field kdbxFieldFromDto(dto.Field field) {
  return k.Field(
    uuid: field.uuid,
    name: field.name,
    valuePath: field.valuePath,
    value: field.value,
    page: field.page,
    type: _toKdbxEnum(field.type, k.FieldType.values),
    placeholderHandling: _toKdbxEnum(field.placeholderHandling, k.PlaceholderHandling.values),
    matcherConfigs: field.matcherConfigs?.map(kdbxFieldMatcherConfigFromDto).toList(),
  );
}

/// The `resolvedValue` of a [dto.ResolvedField] is not kept: kdbx stores the unresolved value.
dto.Field dtoFieldFromKdbx(k.Field field) {
  return dto.Field(
    uuid: field.uuid,
    name: field.name,
    valuePath: field.valuePath,
    value: field.value,
    page: field.page,
    type: _toEnum(field.type, dto_enums.FieldType.values) ?? dto_enums.FieldType.text,
    placeholderHandling: _toEnum(field.placeholderHandling, dto_enums.PlaceholderHandling.values),
    matcherConfigs: field.matcherConfigs?.map(dtoFieldMatcherConfigFromKdbx).toList(),
  );
}

// Entry matchers.

k.EntryMatcher kdbxEntryMatcherFromDto(dto.EntryMatcher matcher) {
  return k.EntryMatcher(
    matchLogic: _toKdbxEnum(matcher.matchLogic, k.MatcherLogic.values),
    queries: _strings(matcher.queries),
    pageTitles: _strings(matcher.pageTitles),
  );
}

dto.EntryMatcher dtoEntryMatcherFromKdbx(k.EntryMatcher matcher) {
  return dto.EntryMatcher(
    matchLogic: _toEnum(matcher.matchLogic, dto_enums.MatcherLogic.values),
    queries: _nullIfEmpty(matcher.queries),
    pageTitles: _nullIfEmpty(matcher.pageTitles),
  );
}

k.EntryMatcherConfig kdbxEntryMatcherConfigFromDto(dto.EntryMatcherConfig config) {
  return k.EntryMatcherConfig(
    matcherType: _toKdbxEnum(config.matcherType, k.EntryMatcherType.values),
    customMatcher: config.customMatcher == null ? null : kdbxEntryMatcherFromDto(config.customMatcher!),
    urlMatchMethod: _toKdbxEnum(config.urlMatchMethod, k.MatchAccuracy.values),
    weight: config.weight,
    actionOnMatch: _toKdbxEnum(config.actionOnMatch, k.MatchAction.values),
    actionOnNoMatch: _toKdbxEnum(config.actionOnNoMatch, k.MatchAction.values),
  );
}

dto.EntryMatcherConfig dtoEntryMatcherConfigFromKdbx(k.EntryMatcherConfig config) {
  return dto.EntryMatcherConfig(
    matcherType: _toEnum(config.matcherType, dto_enums.EntryMatcherType.values),
    customMatcher: config.customMatcher == null ? null : dtoEntryMatcherFromKdbx(config.customMatcher!),
    urlMatchMethod: _toEnum(config.urlMatchMethod, dto_enums.MatchAccuracyMethod.values),
    weight: config.weight?.toInt(),
    actionOnMatch: _toEnum(config.actionOnMatch, dto_enums.MatchAction.values),
    actionOnNoMatch: _toEnum(config.actionOnNoMatch, dto_enums.MatchAction.values),
  );
}

// Entry behaviour (kdbx `BrowserAutoFillBehaviour`, DTO `EntryAutomationBehaviour`).

k.BrowserAutoFillBehaviour? kdbxBehaviourFromDto(dto_enums.EntryAutomationBehaviour? behaviour) {
  return _toKdbxEnum(behaviour, k.BrowserAutoFillBehaviour.values);
}

dto_enums.EntryAutomationBehaviour? dtoBehaviourFromKdbx(k.BrowserAutoFillBehaviour? behaviour) {
  return _toEnum(behaviour, dto_enums.EntryAutomationBehaviour.values);
}
