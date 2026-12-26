// What quick unlock on Linux needs from polkit. The implementation over the system bus is in polkit_platform_io.dart.
//
// polkit uses PAM, so its prompt is a fingerprint prompt only where the distribution configured pam_fprintd for polkit;
// otherwise it asks for the login password.

/// The polkit action that guards quick unlock. Must match linux/polkit/com.keevault.keevault.quickunlock.policy.
const polkitQuickUnlockActionId = 'com.keevault.keevault.quickunlock';

abstract class PolkitAuthority {
  /// No prompt. True when polkit knows the action (the policy file is installed).
  Future<bool> isActionRegistered(String actionId);

  /// No prompt. True when polkit authorises [actionId] without asking the user anything, which means that a local rule or
  /// a changed policy file has overridden ours: the check would then prove nothing. Throws when polkit cannot be asked.
  Future<bool> isAuthorizedWithoutPrompt(String actionId);

  /// Prompts. True only if polkit authorised the user for [actionId] (after a challenge if needed).
  Future<bool> checkAuthorization(String actionId);
}
