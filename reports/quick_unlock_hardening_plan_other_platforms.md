# Quick unlock on macOS, web, Android and iOS: improvement plan

Status: for review, nothing implemented. Assessed by reading the code at commit `5b2e9d2` and the pinned
`biometric_storage` fork. Nothing was run on these platforms.

## 1. Summary

These platforms have no equivalent of the Linux weakness: the operating system or browser protects the secret and shows
the prompt itself. macOS has two worthwhile improvements, the web gets one from the shared record fix, and Android has
one small hardening option. I found nothing to change on iOS.

| Platform | Change | Priority |
|---|---|---|
| macOS | Turn on the hardened runtime | Before release |
| macOS | Move the Kee pairing keys to the data protection keychain | Medium |
| Web | Record version 2 (shared change) | Done |
| Android | Require an unlocked device for new keys | Low |
| iOS | None | |

## 2. macOS

**What is good.** Quick unlock uses the data protection keychain, with `biometryCurrentSet` and
`WhenPasscodeSetThisDeviceOnly`. Items belong to an access group tied to the app's signature, so other programs of the
same user should not be able to read them. Changing the enrolled fingerprints invalidates the item. The app is
sandboxed.

### M1. Hardened runtime

`ENABLE_HARDENED_RUNTIME` is not set in the Xcode project. Without it, macOS has weaker protection against code being
injected into Kee Vault or a debugger being attached. Injected code would run with Kee Vault's keychain access, which
bypasses the access group. Notarisation also requires it, so it is needed for release anyway.

1. Set `ENABLE_HARDENED_RUNTIME = YES` for Release and Profile.
2. Keep `Release.entitlements` free of `get-task-allow`, `allow-dyld-environment-variables` and
   `disable-library-validation`. If a plugin library fails to load, sign it with our identity instead of adding an exception.
3. Extend the macOS section of `tool/build_desktop.sh`, which already prints signature details, to fail a prod build
   that lacks the runtime flag or has one of those entitlements.

### M2. Pairing keys for the Kee browser extension

`paired_key_store_secure_io.dart` stores these keys with `authenticationRequired: false`. In the plugin, that also skips
`kSecUseDataProtectionKeychain`, so on macOS the item goes to the older login keychain, which has different access
rules. While the vault is open, these keys may allow another program to pose as the browser extension.

1. In the `biometric_storage` fork, add an option `darwinUseDataProtectionKeychain`, off by default so that existing
   users of the plugin see no change.
2. Turn it on for the paired keys, with `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`.
3. Move existing items: read the old one, write the new one, read it back, then delete the old one.
4. **Do not change the quick unlock item.** The iOS AutoFill extension relies on its name and options.

### Checks on a Mac

- [ ] Another program run as the same user, unsigned and then signed by a different team, cannot read the quick unlock item.
- [ ] `DYLD_INSERT_LIBRARIES` and `lldb -p` both fail against the signed release build.
- [ ] Quick unlock, FFI (Argon2 and the SSH signer), printing of signature details and the tray work with the hardened runtime.
- [ ] Pairing keys survive the move, and the old item is gone.

## 3. Web

WebAuthn PRF gives a secret that needs the authenticator each time, and the credential is limited to our origin. The web
uses `WrappedBlobBackend`, so **it already has record version 2 from the Linux plan (section 5.1)**.

The benefit is smaller here. Changing the record needs script running on our origin, or write access to the browser
profile. Either could usually capture the master password directly.

- [ ] Add the swapped and planted record cases to `tool/e2e_web`.
- [ ] Measure the time added when Argon2 has to run again because the vault's KDF parameters changed.

## 4. Android

Keys are in the Android Keystore, use StrongBox where present, and need the user to authenticate. Other apps cannot
reach them. The backup rules deliberately exclude everything.

### A1. Require an unlocked device

Add `setUnlockedDeviceRequired(true)` for new keys (API 28 and later) in the plugin fork, behind an option. It closes a
narrow case: with the 60-second grace period, a key can stay usable just after the device locks. Existing keys keep
their settings. Test on several manufacturers' devices first, because Keystore behaviour varies. Skip it if the tests
show failures: the gain is small.

### A2. Confirm the backup exclusion on current Android

The manifest sets `fullBackupContent` only. Android 12 introduced `dataExtractionRules`, which also covers device-to-device
transfer. Check whether transfer copies vault files to a new phone; if so, add matching rules.

## 5. iOS

App sandboxing already separates apps, and the keychain settings are the strong ones described for macOS. No change is
proposed. Leave the stored format alone, because the AutoFill extension reads it.

## 6. Decisions for you

| # | Question | My recommendation |
|---|---|---|
| D1 | Do M1 now, or with the release signing work? | Now. Problems with plugin libraries are easier to fix early |
| D2 | M2 now? | After Linux stage 1, and combine it with a review of how pairing keys are protected on Linux and Windows |
| D3 | A1? | Only when the plugin fork is next changed |
