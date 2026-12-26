// QuickUnlockBackend for Linux. The credentials are kept only in this process's memory, from the first unlock with the
// password until the app quits. They are never written to a file or the keyring, where every program of the same user
// could read them. The user has to type the password once each time Kee Vault starts.
//
// Two things protect them:
// - the process flag that keeps other programs out of our memory (protected_memory_io.dart). Without it this backend is
//   unavailable: there is no weaker fallback.
// - polkit, which asks the user to authenticate before each read. That is a presence check by this process, so it stops a
//   person at an unlocked screen, not a program that can already run code inside Kee Vault.
//
// Unlike the other backends, a locked app still holds the credentials here, so lock() does not drop them.
//
// Never log the contents. Log reason codes only.

import 'dart:async';
import 'dart:convert';

import 'package:keevault/logging/logger.dart';

import 'polkit_authority.dart';
import 'protected_memory_io.dart';
import 'quick_unlock_backend.dart';
import 'quick_unlock_record_auth.dart';

/// Whether the user turned quick unlock on. Not a secret, and turning it on from outside gains nothing: it only decides
/// whether credentials are kept in memory.
abstract class SessionEnrolmentStore {
  bool get enrolled;
  Future<void> setEnrolled(bool value);
}

class SessionMemoryBackend implements QuickUnlockBackend {
  SessionMemoryBackend({
    required PolkitAuthority authority,
    required SessionEnrolmentStore enrolment,
    required bool insideFlatpak,
    bool Function() isMemoryProtected = isProcessMemoryProtected,
    DateTime Function() now = DateTime.now,
  })
    // The named parameters cannot be initializing formals for private fields.
    // ignore: prefer_initializing_formals
    : _authority = authority,
       // ignore: prefer_initializing_formals
       _enrolment = enrolment,
       // ignore: prefer_initializing_formals
       _insideFlatpak = insideFlatpak,
       // ignore: prefer_initializing_formals
       _isMemoryProtected = isMemoryProtected,
       // ignore: prefer_initializing_formals
       _now = now;

  final PolkitAuthority _authority;
  final SessionEnrolmentStore _enrolment;
  final bool _insideFlatpak;
  final bool Function() _isMemoryProtected;
  final DateTime Function() _now;

  SecretBuffer? _contents;
  QuickUnlockUserExpiries _expiries = const {};
  Timer? _expiryTimer;
  String? _lastReadFailure;
  String? _lastWriteFailure;

  static const sessionKind = 'polkit-session';

  @override
  String get kind => sessionKind;

  @override
  bool get needsEnrolment => true;

  @override
  bool get readNeedsUserAction => true;

  @override
  String? get lastReadFailure => _lastReadFailure;

  @override
  String? get lastWriteFailure => _lastWriteFailure;

  @override
  Future<QuickUnlockProbe> probe() async {
    QuickUnlockProbe unavailable(String reason) => QuickUnlockProbe(QuickUnlockAvailability.unavailable, reason);
    try {
      if (!_isMemoryProtected()) return unavailable(QuickUnlockReason.unprotectedMemory);
      if (!await _authority.isActionRegistered(polkitQuickUnlockActionId)) {
        return unavailable(_insideFlatpak ? QuickUnlockReason.flatpak : QuickUnlockReason.noPolicy);
      }
      if (await _authority.isAuthorizedWithoutPrompt(polkitQuickUnlockActionId)) {
        return unavailable(QuickUnlockReason.policyPermissive);
      }
      return const QuickUnlockProbe.available();
    } catch (e) {
      l.w('Quick unlock probe failed (${e.runtimeType})');
      return unavailable(QuickUnlockReason.error);
    }
  }

  /// The user's choice. Whether anything is stored now is [storedExpiryFor].
  @override
  Future<bool> isEnrolled() async => _enrolment.enrolled;

  @override
  Future<void> enrol() async {
    if (!_isMemoryProtected()) throw const QuickUnlockException(QuickUnlockReason.unprotectedMemory);
    await _authenticate();
    _wipe();
    await _enrolment.setEnrolled(true);
    _lastWriteFailure = null;
    l.i('Quick unlock enrolled ($kind)');
  }

  @override
  Future<String?> read() async {
    _lastReadFailure = null;
    _wipeIfExpired();
    if (_contents == null) return null;
    try {
      await _authenticate();
    } on QuickUnlockException catch (e) {
      l.i('Quick unlock read failed: ${e.reason}');
      _lastReadFailure = e.reason;
      return null;
    }
    // Looked at again: it may have been replaced, turned off or expired while the prompt was open.
    _wipeIfExpired();
    final bytes = _contents?.read();
    if (bytes == null) return null;
    try {
      return utf8.decode(bytes);
    } finally {
      bytes.fillRange(0, bytes.length, 0);
    }
  }

  @override
  Future<bool> write(String contents, QuickUnlockUserExpiries userExpiries, {QuickUnlockRecordAuth? auth}) async {
    _lastWriteFailure = null;
    if (!_enrolment.enrolled) {
      l.d('Quick unlock write skipped: not enrolled');
      _lastWriteFailure = QuickUnlockReason.notEnrolled;
      return false;
    }
    if (!_isMemoryProtected()) {
      _wipe();
      l.w('Quick unlock write refused: the process memory is not protected');
      _lastWriteFailure = QuickUnlockReason.unprotectedMemory;
      return false;
    }
    final bytes = utf8.encode(contents);
    try {
      final replacement = SecretBuffer.of(bytes);
      _wipe();
      _contents = replacement;
      _expiries = Map.of(userExpiries);
      _scheduleExpiry();
      return true;
    } catch (e) {
      l.e('Quick unlock write failed (${e.runtimeType})');
      _lastWriteFailure = QuickUnlockReason.error;
      return false;
    } finally {
      bytes.fillRange(0, bytes.length, 0);
    }
  }

  @override
  Future<int?> storedExpiryFor(String userId) async {
    _wipeIfExpired();
    return _expiries[userId];
  }

  @override
  Future<bool> delete() async {
    _wipe();
    _lastWriteFailure = null;
    try {
      await _enrolment.setEnrolled(false);
      return true;
    } catch (e) {
      l.e('Quick unlock could not be turned off (${e.runtimeType})');
      return false;
    }
  }

  /// Keeps the credentials (see the top of this file). [read] always asks the user, so there is no released key to drop.
  @override
  void lock() => _wipeIfExpired();

  /// Asks the user. polkit does not tell a cancel from a failure or a denial, so all three report as cancelled.
  Future<void> _authenticate() async {
    try {
      if (await _authority.isAuthorizedWithoutPrompt(polkitQuickUnlockActionId)) {
        l.w('Quick unlock refused: polkit authorises it without asking');
        throw const QuickUnlockException(QuickUnlockReason.policyPermissive);
      }
      if (!await _authority.checkAuthorization(polkitQuickUnlockActionId)) {
        throw const QuickUnlockException(QuickUnlockReason.cancelled);
      }
    } on QuickUnlockException {
      rethrow;
    } catch (e) {
      l.e('polkit could not be asked (${e.runtimeType})');
      throw const QuickUnlockException(QuickUnlockReason.error);
    }
  }

  void _wipe() {
    _expiryTimer?.cancel();
    _expiryTimer = null;
    _contents?.dispose();
    _contents = null;
    _expiries = const {};
  }

  /// All users' credentials are one secret, so it goes when the last of them expires. QuickUnlocker checks each user's.
  int get _lastExpiry => _expiries.values.fold(0, (latest, expiry) => expiry > latest ? expiry : latest);

  void _wipeIfExpired() {
    if (_contents != null && _lastExpiry <= _now().millisecondsSinceEpoch) _wipe();
  }

  /// A timer does not count time the computer sleeps, so every access checks the clock too.
  void _scheduleExpiry() {
    final left = Duration(milliseconds: _lastExpiry - _now().millisecondsSinceEpoch);
    _expiryTimer = Timer(left.isNegative ? Duration.zero : left, _wipeIfExpired);
  }
}
