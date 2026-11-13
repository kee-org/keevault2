import 'package:keevault/kprpc/dto/enums.dart';
import 'package:keevault/kprpc/dto/json_support.dart';

/// `Models/Shared/EntryMatcher.cs`. How an entry matches the current page, for matchers the client evaluates.
class EntryMatcher implements KprpcJsonObject {
  EntryMatcher({this.matchLogic, this.queries, this.pageTitles});

  factory EntryMatcher.fromJson(Map<String, dynamic> json) {
    final reader = KprpcJsonReader('EntryMatcher', json);
    return EntryMatcher(
      matchLogic: reader.enumValue('matchLogic', MatcherLogic.values),
      queries: reader.stringList('queries'),
      pageTitles: reader.stringList('pageTitles'),
    );
  }

  final MatcherLogic? matchLogic;

  /// HTML DOM select queries.
  final List<String>? queries;

  /// Page title substrings.
  final List<String>? pageTitles;

  @override
  Map<String, dynamic> toJson() =>
      kprpcJsonMap({'matchLogic': matchLogic?.wire, 'queries': queries, 'pageTitles': pageTitles});
}

/// `Models/Shared/EntryMatcherConfig.cs`. One matcher of an entry: a URL match, a custom matcher, or a hide rule.
class EntryMatcherConfig implements KprpcJsonObject {
  EntryMatcherConfig({
    this.matcherType,
    this.customMatcher,
    this.urlMatchMethod,
    this.weight,
    this.actionOnMatch,
    this.actionOnNoMatch,
  });

  factory EntryMatcherConfig.fromJson(Map<String, dynamic> json) {
    final reader = KprpcJsonReader('EntryMatcherConfig', json);
    return EntryMatcherConfig(
      matcherType: reader.enumValue('matcherType', EntryMatcherType.values),
      customMatcher: reader.object('customMatcher', EntryMatcher.fromJson),
      urlMatchMethod: reader.enumValue('urlMatchMethod', MatchAccuracyMethod.values),
      weight: reader.integer('weight'),
      actionOnMatch: reader.enumValue('actionOnMatch', MatchAction.values),
      actionOnNoMatch: reader.enumValue('actionOnNoMatch', MatchAction.values),
    );
  }

  final EntryMatcherType? matcherType;
  final EntryMatcher? customMatcher;
  final MatchAccuracyMethod? urlMatchMethod;

  /// 0 means the client decides, or ignores the matcher.
  final int? weight;

  final MatchAction? actionOnMatch;

  /// Critical to use TotalBlock here for a Url matcher.
  final MatchAction? actionOnNoMatch;

  @override
  Map<String, dynamic> toJson() => kprpcJsonMap({
    'matcherType': matcherType?.wire,
    'customMatcher': customMatcher?.toJson(),
    'urlMatchMethod': urlMatchMethod?.wire,
    'weight': weight,
    'actionOnMatch': actionOnMatch?.wire,
    'actionOnNoMatch': actionOnNoMatch?.wire,
  });
}
