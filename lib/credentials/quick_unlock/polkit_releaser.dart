// KeyReleaser for Linux, built on polkit. A random 32-byte secret is kept in the Secret Service (libsecret) and is
// released only after polkit has authenticated the user for our action.
//
// This is a PRESENCE CHECK, NOT A CRYPTOGRAPHIC GATE. polkit decides whether to ask; the secret is then handed to us
// by the Secret Service, which any unsandboxed program running as the same user can read directly. Nothing here
// stops such a program from reading it. The UI text must say so too.
//
// polkit uses PAM, so the prompt is a fingerprint prompt only where the distribution configured pam_fprintd for polkit;
// otherwise it asks for the login password.
//
// This file has no dart:io or D-Bus imports: the platform parts (the system bus authority and the Secret Service store)
// are in polkit_platform_io.dart and are passed in here.
//
// Never log the secret or the stored value. Log reason codes only.

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:keevault/logging/logger.dart';

import 'key_releaser.dart';
import 'quick_unlock_backend.dart';

/// The polkit action that guards quick unlock. Must match linux/polkit/com.keevault.keevault.quickunlock.policy.
const polkitQuickUnlockActionId = 'com.keevault.keevault.quickunlock';

/// What the releaser needs from polkit.
abstract class PolkitAuthority {
  /// No prompt. True when polkit knows the action (the policy file is installed).
  Future<bool> isActionRegistered(String actionId);

  /// Prompts. True only if polkit authorised the user for [actionId] (after a challenge if needed).
  Future<bool> checkAuthorization(String actionId);
}

/// What the releaser needs from the Secret Service: one string, stored under the releaser's own name.
abstract class QuickUnlockSecretStore {
  Future<String?> read();
  Future<void> write(String value);
  Future<void> delete();

  /// No prompt. Whether a secret store exists and answers on this machine.
  Future<bool> isAvailable();
}

class PolkitReleaser implements KeyReleaser {
  PolkitReleaser({
    required PolkitAuthority authority,
    required QuickUnlockSecretStore secrets,
    required bool insideFlatpak,
  })
    // The named parameters cannot be initializing formals for private fields.
    // ignore: prefer_initializing_formals
    : _authority = authority,
       // ignore: prefer_initializing_formals
       _secrets = secrets,
       // ignore: prefer_initializing_formals
       _insideFlatpak = insideFlatpak;

  final PolkitAuthority _authority;
  final QuickUnlockSecretStore _secrets;
  final bool _insideFlatpak;

  static final Random _random = Random.secure();

  @override
  String get kind => 'polkit';

  @override
  Future<QuickUnlockProbe> probe() async {
    try {
      if (!await _secrets.isAvailable()) {
        return const QuickUnlockProbe(QuickUnlockAvailability.unavailable, QuickUnlockReason.noSecretService);
      }
      if (!await _authority.isActionRegistered(polkitQuickUnlockActionId)) {
        return QuickUnlockProbe(
          QuickUnlockAvailability.unavailable,
          _insideFlatpak ? QuickUnlockReason.flatpak : QuickUnlockReason.noPolicy,
        );
      }
      return const QuickUnlockProbe.available();
    } catch (e) {
      l.w('Quick unlock probe failed (${e.runtimeType})');
      return const QuickUnlockProbe(QuickUnlockAvailability.unavailable, QuickUnlockReason.error);
    }
  }

  @override
  Future<ReleasedEnrolment> enrol() async {
    try {
      // polkit does not tell a cancel from a failure or a denial, so both report as cancelled.
      if (!await _authority.checkAuthorization(polkitQuickUnlockActionId)) {
        throw const QuickUnlockException(QuickUnlockReason.cancelled);
      }
      final secret = Uint8List.fromList(List<int>.generate(32, (_) => _random.nextInt(256)));
      await _secrets.write(base64Encode(secret));
      l.i('Quick unlock enrolled (polkit)');
      return ReleasedEnrolment(
        slotParams: {'action': polkitQuickUnlockActionId, 'store': 'secret-service'},
        secret: secret,
      );
    } on QuickUnlockException {
      rethrow;
    } catch (e) {
      l.e('Quick unlock enrolment failed (${e.runtimeType})');
      throw const QuickUnlockException(QuickUnlockReason.error);
    }
  }

  @override
  Future<Uint8List> release(Map<String, Object?> slotParams) async {
    try {
      if (!await _authority.checkAuthorization(polkitQuickUnlockActionId)) {
        throw const QuickUnlockException(QuickUnlockReason.cancelled);
      }
      final stored = await _secrets.read();
      if (stored == null) throw const QuickUnlockException(QuickUnlockReason.notEnrolled);
      final Uint8List secret;
      try {
        secret = base64Decode(stored);
      } on FormatException {
        throw const QuickUnlockException(QuickUnlockReason.notEnrolled);
      }
      if (secret.length != 32) throw const QuickUnlockException(QuickUnlockReason.notEnrolled);
      return secret;
    } on QuickUnlockException {
      rethrow;
    } catch (e) {
      l.e('Quick unlock release failed (${e.runtimeType})');
      throw const QuickUnlockException(QuickUnlockReason.error);
    }
  }

  @override
  Future<void> forget(Map<String, Object?> slotParams) async {
    try {
      await _secrets.delete();
    } catch (e) {
      l.w('Quick unlock could not delete the Secret Service entry (${e.runtimeType})');
    }
  }
}
