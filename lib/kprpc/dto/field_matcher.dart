import 'package:keevault/kprpc/dto/enums.dart';
import 'package:keevault/kprpc/dto/json_support.dart';

/// `Models/Shared/FieldMatcher.cs`. How to locate a form field. At least one property is set; an array matches
/// when any of its items matches. Null and empty arrays are different on the wire (`[]` is written as `[]`).
class FieldMatcher implements KprpcJsonObject {
  FieldMatcher({
    this.matchLogic,
    this.ids,
    this.names,
    this.types,
    this.queries,
    this.labels,
    this.autocompleteValues,
    this.maxLength,
    this.minLength,
  });

  factory FieldMatcher.fromJson(Map<String, dynamic> json) {
    final reader = KprpcJsonReader('FieldMatcher', json);
    return FieldMatcher(
      matchLogic: reader.enumValue('matchLogic', MatcherLogic.values),
      ids: reader.stringList('ids'),
      names: reader.stringList('names'),
      types: reader.stringList('types'),
      queries: reader.stringList('queries'),
      labels: reader.stringList('labels'),
      autocompleteValues: reader.stringList('autocompleteValues'),
      maxLength: reader.integer('maxLength'),
      minLength: reader.integer('minLength'),
    );
  }

  final MatcherLogic? matchLogic;

  /// HTML id attribute.
  final List<String>? ids;

  /// HTML name attribute.
  final List<String>? names;

  /// HTML input type.
  final List<String>? types;

  /// HTML DOM select query.
  final List<String>? queries;

  /// Label or visible UI label.
  final List<String>? labels;

  /// HTML autocomplete attribute values.
  final List<String>? autocompleteValues;

  /// Maximum length of a candidate field for this to match.
  final int? maxLength;

  /// Minimum length of a candidate field for this to match.
  final int? minLength;

  @override
  Map<String, dynamic> toJson() => kprpcJsonMap({
    'matchLogic': matchLogic?.wire,
    'ids': ids,
    'names': names,
    'types': types,
    'queries': queries,
    'labels': labels,
    'autocompleteValues': autocompleteValues,
    'maxLength': maxLength,
    'minLength': minLength,
  });
}

/// `Models/Shared/FieldMatcherConfig.cs`. One way of matching a field: a built-in heuristic or a custom matcher.
class FieldMatcherConfig implements KprpcJsonObject {
  FieldMatcherConfig({this.matcherType, this.customMatcher, this.weight, this.actionOnMatch});

  factory FieldMatcherConfig.fromJson(Map<String, dynamic> json) {
    final reader = KprpcJsonReader('FieldMatcherConfig', json);
    return FieldMatcherConfig(
      matcherType: reader.enumValue('matcherType', FieldMatcherType.values),
      customMatcher: reader.object('customMatcher', FieldMatcher.fromJson),
      weight: reader.integer('weight'),
      actionOnMatch: reader.enumValue('actionOnMatch', MatchAction.values),
    );
  }

  final FieldMatcherType? matcherType;
  final FieldMatcher? customMatcher;

  /// 0 means the client decides, or ignores the locator.
  final int? weight;

  final MatchAction? actionOnMatch;

  @override
  Map<String, dynamic> toJson() => kprpcJsonMap({
    'matcherType': matcherType?.wire,
    'customMatcher': customMatcher?.toJson(),
    'weight': weight,
    'actionOnMatch': actionOnMatch?.wire,
  });
}
