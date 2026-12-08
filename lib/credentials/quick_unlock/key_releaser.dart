// A KeyReleaser turns a user verification ceremony into a 32-byte secret that is the same every time for the same
// enrolment. WrappedBlobBackend derives its key-encryption key from that secret. Implementations:
// - WebAuthnPrfReleaser (web): the WebAuthn PRF output for a fixed per-slot salt.
// - WindowsHelloReleaser (Windows): SHA-256 of a Windows Hello (KeyCredentialManager) signature over a fixed
//   per-slot challenge.
// - PolkitReleaser (Linux): a random secret kept in the Secret Service, released only after polkit authenticates the
//   user. A presence check, not a cryptographic gate: the settings text says so.
// - FakeKeyReleaser (tests).
//
// Never log the secret, salts, challenges or credential ids.

import 'dart:typed_data';

import 'quick_unlock_backend.dart';

/// What [KeyReleaser.enrol] returns: the parameters to keep in the (plain text) slot record and the secret.
class ReleasedEnrolment {
  const ReleasedEnrolment({required this.slotParams, required this.secret});

  /// JSON-encodable, not secret (credential id, salt, challenge, names). Passed back to [KeyReleaser.release].
  final Map<String, Object?> slotParams;

  /// Exactly 32 bytes.
  final Uint8List secret;
}

abstract class KeyReleaser {
  /// Stored in the slot record and used in the key derivation info: 'webauthn-prf', 'windows-hello', 'polkit', 'fake'.
  String get kind;

  /// No prompt. Whether this releaser can work on this device now.
  Future<QuickUnlockProbe> probe();

  /// Creates the authenticator credential and proves it releases the same secret twice where the platform needs that
  /// check (WebAuthn). Prompts. Throws [QuickUnlockException] (reason [QuickUnlockReason.cancelled] when the user
  /// cancels).
  Future<ReleasedEnrolment> enrol();

  /// Runs the ceremony for an existing enrolment and returns the same 32 bytes [enrol] returned. Prompts. Throws
  /// [QuickUnlockException]: [QuickUnlockReason.cancelled], [QuickUnlockReason.notEnrolled] when the credential is
  /// gone, otherwise [QuickUnlockReason.error].
  Future<Uint8List> release(Map<String, Object?> slotParams);

  /// Deletes the authenticator credential if the platform lets us (Windows Hello, Secret Service). WebAuthn cannot
  /// delete a credential from a page, so it does nothing there. Never prompts, never throws.
  Future<void> forget(Map<String, Object?> slotParams);
}
