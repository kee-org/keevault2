/// The KeePassRPC enums that appear in DTO v2 messages.
///
/// Each value keeps its C# member name in [KprpcWireEnum.wire]; that is the only form written on the wire.
/// Enums are written as names and read from names, case-insensitively. [MatchAccuracyEnum] is the exception,
/// because `matchAccuracy` is a number.
library;

import 'package:keevault/kprpc/dto/json_support.dart';

/// `Models/Shared/FieldType.cs`.
enum FieldType implements KprpcWireEnum {
  text('Text'),
  password('Password'),
  existing('Existing'),
  toggle('Toggle'),
  otp('Otp'),
  someChars('SomeChars');

  const FieldType(this.wire);
  @override
  final String wire;
}

/// `Models/Shared/FieldMatcherType.cs`.
enum FieldMatcherType implements KprpcWireEnum {
  custom('Custom'),
  usernameDefaultHeuristic('UsernameDefaultHeuristic'),
  passwordDefaultHeuristic('PasswordDefaultHeuristic');

  const FieldMatcherType(this.wire);
  @override
  final String wire;
}

/// `Models/Shared/EntryMatcherType.cs`.
enum EntryMatcherType implements KprpcWireEnum {
  custom('Custom'),
  hide('Hide'),
  url('Url');

  const EntryMatcherType(this.wire);
  @override
  final String wire;
}

/// `Models/Shared/MatchAction.cs`.
enum MatchAction implements KprpcWireEnum {
  totalMatch('TotalMatch'),
  totalBlock('TotalBlock'),
  weightedMatch('WeightedMatch'),
  weightedBlock('WeightedBlock');

  const MatchAction(this.wire);
  @override
  final String wire;
}

/// `Models/Shared/MatcherLogic.cs`.
enum MatcherLogic implements KprpcWireEnum {
  client('Client'),
  all('All'),
  any('Any');

  const MatcherLogic(this.wire);
  @override
  final String wire;
}

/// `Models/Shared/PlaceholderHandling.cs`.
enum PlaceholderHandling implements KprpcWireEnum {
  defaultHandling('Default'),
  enabled('Enabled'),
  disabled('Disabled');

  const PlaceholderHandling(this.wire);
  @override
  final String wire;
}

/// `Models/Shared/EntryAutomationBehaviour.cs`.
enum EntryAutomationBehaviour implements KprpcWireEnum {
  defaultBehaviour('Default'),
  neverAutoFillNeverAutoSubmit('NeverAutoFillNeverAutoSubmit'),
  neverAutoSubmit('NeverAutoSubmit'),
  alwaysAutoFillAlwaysAutoSubmit('AlwaysAutoFillAlwaysAutoSubmit'),
  alwaysAutoFill('AlwaysAutoFill'),
  alwaysAutoFillNeverAutoSubmit('AlwaysAutoFillNeverAutoSubmit');

  const EntryAutomationBehaviour(this.wire);
  @override
  final String wire;
}

/// `MatchAccuracyMethod.cs`, used by `EntryMatcherConfig.UrlMatchMethod`.
enum MatchAccuracyMethod implements KprpcWireEnum {
  domain('Domain'),
  hostname('Hostname'),
  exact('Exact');

  const MatchAccuracyMethod(this.wire);
  @override
  final String wire;
}

/// `Models/DataExchange/MatchAccuracyEnum.cs`. Sent as the number [value], not as a name.
enum MatchAccuracyEnum {
  best(50),
  close(40),
  hostnameAndPort(30),
  hostnameExcludingPort(20),
  domain(10),
  none(0);

  const MatchAccuracyEnum(this.value);

  /// The C# numeric value.
  final int value;

  /// The member for a number from the wire, or null when KeePassRPC does not define it.
  static MatchAccuracyEnum? fromValue(int value) {
    for (final candidate in values) {
      if (candidate.value == value) return candidate;
    }
    return null;
  }
}
