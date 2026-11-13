/// Limits how often new pairing attempts can be started, across every connection. An attempt is a pairing that would
/// show the user a dialog, and so is also an online guess at the pairing code.
library;

/// Limits how often new pairing attempts (and therefore pairing dialogs and online guesses at the pairing code) can be
/// started, across every connection. It is pure logic with an injectable clock; the session decides what to tell the
/// client. It ports `PairingThrottle` of KeePassRPC.
///
/// An attempt is counted when it is started (not when it fails) so that attempts abandoned by a disconnect, superseded
/// by another identify, denied by the user, timed out or failed are all covered without any extra hooks. The first few
/// attempts since the last successful pairing are free. After that an attempt is allowed only once a cool-down has
/// passed since the last *allowed* attempt; the cool-down doubles with each further allowed attempt up to a maximum.
/// Rejected attempts change nothing, otherwise an attacker retrying in a loop could keep a real user locked out
/// indefinitely.
final class KprpcPairingThrottle {
  /// [now] is the source of the current time (null for the system clock in UTC). [freeAttempts] is how many attempts
  /// are allowed with no delay after each success or quiet period. [initialCooldown] is the wait required before the
  /// first attempt beyond the free ones, [maxCooldown] is the upper limit for the (doubling) wait, and if no attempt is
  /// allowed for [quietReset], counting starts afresh.
  KprpcPairingThrottle({
    DateTime Function()? now,
    this.freeAttempts = defaultFreeAttempts,
    this.initialCooldown = defaultInitialCooldown,
    this.maxCooldown = defaultMaxCooldown,
    this.quietReset = defaultQuietReset,
  }) : _now = now ?? _utcNow;

  static const int defaultFreeAttempts = 5;
  static const Duration defaultInitialCooldown = Duration(seconds: 30);
  static const Duration defaultMaxCooldown = Duration(minutes: 15);
  static const Duration defaultQuietReset = Duration(hours: 1);

  static DateTime _utcNow() => DateTime.now().toUtc();

  final DateTime Function() _now;
  final int freeAttempts;
  final Duration initialCooldown;
  final Duration maxCooldown;
  final Duration quietReset;

  int _attempts = 0;
  DateTime _lastAllowed = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

  /// Asks to start a pairing attempt. If it is allowed it is counted and the result is null. Otherwise the result is
  /// how long until an attempt would be allowed, and nothing changes.
  Duration? tryBeginAttempt() {
    final now = _now();

    if (_attempts > 0 && now.difference(_lastAllowed) >= quietReset) {
      _attempts = 0;
    }

    if (_attempts >= freeAttempts) {
      final cooldown = _cooldownFor(_attempts - freeAttempts);
      final remaining = cooldown - now.difference(_lastAllowed);
      if (remaining > Duration.zero) {
        // If the clock has gone backwards never ask for more than the cool-down itself.
        return remaining > cooldown ? cooldown : remaining;
      }
    }

    _attempts++;
    _lastAllowed = now;
    return null;
  }

  /// A pairing completed successfully: forget all earlier attempts.
  void recordSuccess() {
    _attempts = 0;
  }

  // The cool-down before the attempt that follows [extraAttempts] attempts beyond the free ones.
  Duration _cooldownFor(int extraAttempts) {
    var cooldown = initialCooldown;
    for (var i = 0; i < extraAttempts && cooldown < maxCooldown; i++) {
      cooldown = cooldown * 2;
    }
    return cooldown > maxCooldown ? maxCooldown : cooldown;
  }
}
