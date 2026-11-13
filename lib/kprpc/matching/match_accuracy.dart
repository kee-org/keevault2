/// KeePassRPC match accuracy levels, as `KeePassRPC.Models.DataExchange.MatchAccuracyEnum` (MatchAccuracyEnum.cs).
///
/// Only the values matter to clients, so they are plain ints with the same numbers as the C# enum.
abstract class KprpcMatchAccuracy {
  const KprpcMatchAccuracy._();

  /// Non-URL match (by uuid), a regex include match, or the same URL including the query string.
  static const int best = 50;

  /// Same URL excluding the query string.
  static const int close = 40;

  /// Same hostname and port.
  static const int hostnameAndPort = 30;

  /// Same hostname (including subdomains), port ignored.
  static const int hostnameExcludingPort = 20;

  /// Same registrable domain.
  static const int domain = 10;

  /// No match (for example free text search, or when every entry is returned).
  static const int none = 0;
}

/// KeePassRPC `MatchAccuracyMethod` (MatchAccuracyMethod.cs): how strictly an entry's URL must match.
///
/// Used for the per-entry Url matcher and for `matchedURLAccuracyOverrides` in the database settings.
enum KprpcUrlMatchMethod {
  domain('Domain'),
  hostname('Hostname'),
  exact('Exact');

  const KprpcUrlMatchMethod(this.wireName);

  /// The name KeePassRPC writes in JSON and in `KeePassRPC.Config`.
  final String wireName;

  /// Parses a wire name. Returns null for a null name, and throws [FormatException] for an unknown one.
  static KprpcUrlMatchMethod? fromWireName(Object? name) {
    if (name == null) return null;
    for (final method in values) {
      if (method.wireName == name) return method;
    }
    throw FormatException('Unknown URL match method');
  }
}
