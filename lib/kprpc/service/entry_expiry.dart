/// The write side of an entry's expiry: what the `expiryTime` member of an `Entry2` sent to `AddEntry` or `UpdateEntry`
/// asks for, and applying it to a kdbx entry. The read side is `KprpcVaultMapper` (`EntryExpiry.ToDtoValue`).
///
/// Port of KeePassRPC's `EntryExpiry` (`ExpiryChange`, `ParseDtoValue`, `ApplyToEntry`). Plain Dart: no `dart:io`.
library;

import 'package:kdbx/kdbx.dart' as k;
import 'package:keevault/kprpc/jsonrpc/dispatcher.dart';

/// `ExpiryChange`: what a client's `expiryTime` value asks the server to do to an entry's expiry.
enum KprpcExpiryChange { unchanged, clear, set }

/// The result of [kprpcParseExpiryDtoValue]: the kind of change and, for [KprpcExpiryChange.set], the UTC time.
class KprpcExpiryRequest {
  const KprpcExpiryRequest.unchanged() : change = KprpcExpiryChange.unchanged, expiryUtc = null;

  const KprpcExpiryRequest.clear() : change = KprpcExpiryChange.clear, expiryUtc = null;

  const KprpcExpiryRequest.set(DateTime this.expiryUtc) : change = KprpcExpiryChange.set;

  final KprpcExpiryChange change;

  /// A UTC time, set only when [change] is [KprpcExpiryChange.set].
  final DateTime? expiryUtc;
}

/// What .NET's `DateTime.TryParseExact` accepts for `yyyy-MM-dd'T'HH:mm:ss'Z'` and `yyyy-MM-dd'T'HH:mm:ss.FFFFFFF'Z'`
/// with the invariant culture and no whitespace styles: every number has exactly its width in ASCII digits, `T` and
/// `Z` are literal and upper case, and the fraction is optional, including when it is a bare `.` (the format's `.FFFFFFF`
/// is skipped when absent, but a present `.` needs no digits). A fraction has 1 to 7 digits.
final RegExp _isoUtc = RegExp(r'^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.(\d{0,7}))?Z$');

/// `EntryExpiry.ParseDtoValue`. Null (absent, or JSON null) is [KprpcExpiryChange.unchanged], so an old client that does
/// not send the member never clears an expiry. The empty string is [KprpcExpiryChange.clear]. An ISO 8601 UTC time such
/// as `2026-12-31T23:59:58Z` is [KprpcExpiryChange.set]. Anything else throws an `ArgumentException` error, so a
/// malformed value is rejected rather than ignored.
///
/// Fields out of range (month 13, 30 February, hour 24, second 60, year 0000) are rejected, not normalised as
/// `DateTime.parse` would. A fraction of seconds is kept to the microsecond: Dart has no finer resolution than .NET's
/// 100 nanosecond ticks, so a seventh digit is dropped (truncated, not rounded).
KprpcExpiryRequest kprpcParseExpiryDtoValue(String? value) {
  if (value == null) return const KprpcExpiryRequest.unchanged();
  if (value.isEmpty) return const KprpcExpiryRequest.clear();

  final parsed = _parseIsoUtc(value);
  if (parsed == null) {
    throw KprpcMethodException(
      'expiryTime must be an ISO 8601 UTC time such as 2026-12-31T23:59:58Z, '
      'or an empty string to clear the expiry. Received: $value',
      typeName: 'ArgumentException',
    );
  }
  return KprpcExpiryRequest.set(parsed);
}

DateTime? _parseIsoUtc(String value) {
  final match = _isoUtc.firstMatch(value);
  if (match == null) return null;
  final year = int.parse(match.group(1)!);
  final month = int.parse(match.group(2)!);
  final day = int.parse(match.group(3)!);
  final hour = int.parse(match.group(4)!);
  final minute = int.parse(match.group(5)!);
  final second = int.parse(match.group(6)!);
  if (year < 1) return null;

  // Dart normalises out-of-range fields (30 February becomes 2 March), so every field must come back unchanged
  final time = DateTime.utc(year, month, day, hour, minute, second);
  if (time.year != year ||
      time.month != month ||
      time.day != day ||
      time.hour != hour ||
      time.minute != minute ||
      time.second != second) {
    return null;
  }

  final fraction = match.group(7) ?? '';
  if (fraction.isEmpty) return time;
  final microseconds = int.parse(fraction.padRight(6, '0').substring(0, 6));
  return time.add(Duration(microseconds: microseconds));
}

/// `EntryExpiry.ApplyToEntry`. [KprpcExpiryChange.unchanged] leaves the entry untouched. Set and clear also update its
/// modification time (kdbx.dart's `modify`, which every other write here uses, and KeePass's `Touch(true)`).
/// Call this after the entry's history backup has been taken, so that the backup keeps the previous expiry. Clearing
/// keeps the stored expiry time, as KeePass does, and only turns `Expires` off.
void kprpcApplyExpiryToEntry(k.KdbxEntry entry, KprpcExpiryRequest request) {
  switch (request.change) {
    case KprpcExpiryChange.unchanged:
      return;
    case KprpcExpiryChange.set:
      entry.modify(() {
        entry.times.expires.set(true);
        entry.times.expiryTime.set(request.expiryUtc!);
      });
    case KprpcExpiryChange.clear:
      entry.modify(() {
        entry.times.expires.set(false);
      });
  }
}
