// Where QuickUnlocker keeps its credentials blob, and how the user proves it is them before it is read.
//
// Three kinds of backend exist:
// - BiometricStorageBackend (Android, iOS, macOS): the OS gates the blob (biometric_storage). Reading at startup is
//   normal there, and the OS shows its prompt. Nothing has to be enrolled.
// - WrappedBlobBackend (web, Windows): we gate the blob ourselves with a KeyReleaser (WebAuthn PRF, Windows Hello).
// - SessionMemoryBackend (Linux): the blob is only in this process's protected memory until the app quits, and polkit asks
//   the user before it is read.
//   For the last two the user enrols explicitly, and reading needs a user action (on the web a user gesture), so
//   QuickUnlocker never reads at startup and reports QUStatus.credsLocked instead. Writing never prompts.
//
// Never log credential ids, salts, key releaser outputs, keys or the blob itself. Log only reason codes and kinds.

import 'dart:async';

import 'quick_unlock_record_auth.dart';

/// Whether quick unlock can be offered on this device.
enum QuickUnlockAvailability {
  /// The platform or this build has no way to do it (the setting is hidden).
  unsupported,

  /// It could work here but does not right now (no Windows Hello set up, the browser has no PRF, no polkit policy...).
  /// The setting is shown with [QuickUnlockProbe.reason] explaining why it is off.
  unavailable,

  /// The user can enrol (or has).
  available,
}

/// Machine-readable reasons, for the UI to pick a message and for logs. Never contains secrets.
abstract final class QuickUnlockReason {
  static const none = 'none';
  static const platform = 'platform'; // the platform has no backend
  static const noAuthenticator = 'no-authenticator'; // no platform authenticator / Hello not set up
  static const noPrf = 'no-prf'; // the browser or authenticator cannot release a key (WebAuthn PRF)
  static const prfFailed = 'prf-failed'; // enrolment created a credential but it gave no usable output
  static const noPolicy = 'no-policy'; // the polkit action is not installed
  static const policyPermissive = 'policy-permissive'; // a polkit rule authorises the action without asking
  static const unprotectedMemory = 'unprotected-memory'; // Linux: other programs could read this process's memory
  static const flatpak = 'flatpak'; // Linux: inside a Flatpak sandbox without the host policy
  static const notActiveTab = 'not-active-tab'; // web: another tab is the active one
  static const cancelled = 'cancelled'; // the user cancelled the OS or browser prompt
  static const notEnrolled = 'not-enrolled'; // the credential or record is missing (deleted, evicted, Hello reset)
  static const corrupt = 'corrupt'; // the record could not be decrypted or parsed
  static const recordUntrusted = 'record-untrusted'; // nothing proves this vault's user made the stored record
  static const error = 'error'; // anything else
}

class QuickUnlockProbe {
  const QuickUnlockProbe(this.availability, [this.reason = QuickUnlockReason.none]);
  const QuickUnlockProbe.available() : this(QuickUnlockAvailability.available);
  const QuickUnlockProbe.unsupported([String reason = QuickUnlockReason.platform])
    : this(QuickUnlockAvailability.unsupported, reason);

  final QuickUnlockAvailability availability;
  final String reason;

  bool get isAvailable => availability == QuickUnlockAvailability.available;

  @override
  String toString() => 'QuickUnlockProbe(${availability.name}, $reason)';
}

/// Thrown by backends and key releasers. [reason] is one of [QuickUnlockReason]. [message] must not contain secrets.
class QuickUnlockException implements Exception {
  const QuickUnlockException(this.reason, [this.message = '']);
  final String reason;
  final String message;

  bool get isCancelled => reason == QuickUnlockReason.cancelled;

  @override
  String toString() => 'QuickUnlockException($reason${message.isEmpty ? '' : ': $message'})';
}

/// Hints that a backend may store in plain text beside the encrypted blob so it can answer
/// [QuickUnlockBackend.storedExpiryFor] without a prompt: user id to expiry (milliseconds since the epoch). Backends
/// store user ids only hashed.
typedef QuickUnlockUserExpiries = Map<String, int>;

abstract class QuickUnlockBackend {
  /// Which kind of backend this is, for the settings and unlock screens to choose their wording. 'os' (the OS-gated
  /// store, BiometricStorageBackend), 'unsupported' (no backend), 'polkit-session' (Linux, SessionMemoryBackend), or for
  /// WrappedBlobBackend the key releaser's kind: 'webauthn-prf' (web) or 'windows-hello' (Windows). Never secret.
  String get kind;

  /// True when the user must enrol (create an authenticator credential) before anything can be written, and can
  /// remove the enrolment again. False for the OS-gated store, which is always ready when [probe] is available.
  bool get needsEnrolment;

  /// True when [read] may only run as the direct result of a user action (the "Unlock with ..." button), so
  /// QuickUnlocker must not read at startup or in the background.
  bool get readNeedsUserAction;

  /// No prompt. Cheap enough to call when a screen opens; implementations may cache.
  Future<QuickUnlockProbe> probe();

  /// No prompt. Whether an enrolment exists on this device (for [needsEnrolment] backends; otherwise whether
  /// [probe] is available).
  Future<bool> isEnrolled();

  /// Creates the authenticator credential, proves it can release a key, and stores an empty record. Prompts (more
  /// than once on some platforms). Throws [QuickUnlockException]; a cancelled prompt has reason
  /// [QuickUnlockReason.cancelled]. Replaces any earlier enrolment. Unsupported for the OS-gated store.
  Future<void> enrol();

  /// The stored blob, or null when there is none. May prompt (see [readNeedsUserAction]). Returns null rather than
  /// throwing when the user cancels or the authenticator fails, after logging the reason; [lastReadFailure] then
  /// holds the reason.
  Future<String?> read();

  /// Why the last [read] returned null, or null if it succeeded or found nothing stored.
  String? get lastReadFailure;

  /// Replaces the stored blob. [userExpiries] describes what [contents] holds (see [QuickUnlockUserExpiries]).
  /// Never prompts for [WrappedBlobBackend]; may prompt for the OS-gated store. Errors (and a cancelled prompt) are
  /// logged, not thrown. Returns true when the blob was stored; [lastWriteFailure] has the reason when it was not.
  ///
  /// [auth] proves that the writer has the vault open. A backend whose record another program could replace refuses to
  /// write to a record it cannot authenticate ([QuickUnlockReason.recordUntrusted]). Others ignore it.
  Future<bool> write(String contents, QuickUnlockUserExpiries userExpiries, {QuickUnlockRecordAuth? auth});

  /// Why the last [write] stored nothing, or null if it succeeded, none was made, or the backend does not say.
  String? get lastWriteFailure;

  /// No prompt. The expiry stored in plain text for [userId], or null if this backend keeps no hints or holds
  /// nothing for that user. The authoritative expiry is still the one inside the blob.
  Future<int?> storedExpiryFor(String userId);

  /// Removes the stored blob and, for [needsEnrolment] backends, the enrolment and its authenticator credential
  /// where the platform allows. Returns false on failure. Never prompts.
  Future<bool> delete();

  /// The app was locked: the next [read] must prompt again, so any key held in memory since the last one is forgotten.
  void lock();
}
