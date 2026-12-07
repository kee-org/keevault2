/// Remembers recently seen passkey request ids so that a repeated `requestId` is refused (plan 14.3 item 2,
/// `PASSKEY_REPLAY`). Port of KeePassRPC `Passkeys/RequestReplayCache.cs`.
///
/// Holds at most [maxEntries] ids, each for [lifetime]. When full, the oldest id is dropped to make room. It never
/// logs or exposes its contents. Dart runs one isolate per vault service, so no lock is needed; the API keeps the
/// C# shape (record and report whether the id is new) so the rules read the same.
library;

/// A bounded, time-limited set of request ids.
class RequestReplayCache {
  RequestReplayCache({this.maxEntries = defaultMaxEntries, this.lifetime = defaultLifetime}) {
    if (maxEntries < 1) throw ArgumentError.value(maxEntries, 'maxEntries', 'must be at least 1');
    if (lifetime <= Duration.zero) throw ArgumentError.value(lifetime, 'lifetime', 'must be positive');
  }

  /// Plan 14.3: the last 512 request ids.
  static const int defaultMaxEntries = 512;

  /// Plan 14.3: ids are remembered for 10 minutes.
  static const Duration defaultLifetime = Duration(minutes: 10);

  final int maxEntries;
  final Duration lifetime;

  // Ids seen, mapped to the UTC time they were recorded. The queue holds the same ids in recording order, so the oldest
  // is always at the front. Both change together.
  final Map<String, DateTime> _seen = <String, DateTime>{};
  final List<String> _order = <String>[];

  /// Records [requestId] as seen at [nowUtc]. Returns true when the id is new (the request may go on) and false when it
  /// was seen and has not yet expired (a replay). Ids older than [lifetime] count as unseen. A null or empty id is never
  /// recorded and returns false.
  bool tryRecord(String? requestId, DateTime nowUtc) {
    if (requestId == null || requestId.isEmpty) return false;

    _removeExpired(nowUtc);
    if (_seen.containsKey(requestId)) return false;

    while (_seen.length >= maxEntries) {
      _removeOldest();
    }
    _seen[requestId] = nowUtc;
    _order.add(requestId);
    return true;
  }

  /// The number of ids held, including any that have expired but not yet been pruned.
  int get count => _seen.length;

  void _removeExpired(DateTime nowUtc) {
    while (_order.isNotEmpty && _isExpired(_seen[_order.first]!, nowUtc)) {
      _removeOldest();
    }
  }

  void _removeOldest() {
    final oldest = _order.removeAt(0);
    _seen.remove(oldest);
  }

  bool _isExpired(DateTime recordedUtc, DateTime nowUtc) => nowUtc.difference(recordedUtc) >= lifetime;
}
