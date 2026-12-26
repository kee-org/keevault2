# Quick unlock on Windows: hardening plan

Status, 26 December 2026: W1 is fixed in the shared Dart code (record version 2), but not yet run on Windows. The rest is for
review. Assessed by reading the code at commit `5b2e9d2`. `os_biometric.cpp` has never
been built, so every statement about how Windows behaves needs the checks in section 4.

## 1. Summary

The Windows design is stronger than the Linux one. The secret comes from a Windows Hello signature, so other programs
cannot simply read it from a store. Two things need attention before release:

- **W1 (High): credentials can be written to an attacker's key.** This is the shared record flaw, F2 in the Linux plan.
  It bypasses Windows Hello completely.
- **W2 (Unknown, could stop the feature working): the signature must be the same every time.** Microsoft's reference
  page describes a signature format that is not.

## 2. Findings

| # | Finding | Severity | Evidence |
|---|---|---|---|
| W1 | `WrappedBlobBackend.write` trusts the public key in `quick_unlock_v1.json` | High | Demonstrated on the shared Dart code |
| W2 | The secret depends on deterministic signatures | Unknown | Documentation conflicts with our code |
| W3 | A same-user program can read Kee Vault's memory, and crash dumps may contain secrets | Medium | From code |
| W4 | Another program may be able to use our Hello credential, if the user approves a prompt | Medium | To be tested |
| W5 | The key may be held in software on machines without a TPM | Low | To be tested |
| W6 | The prompt is brought forward by searching for a window class name | Low | From code |

**W1.** A program that can write one file can swap the public key, or plant a record for a user who never turned quick
unlock on. The planted record works if Windows Hello is set up, because the probe then succeeds and
`biometrics-enabled` defaults to true. The next master password unlock hands over the credentials with no Hello prompt.

**W2.** `windows_hello_releaser.dart` uses SHA-256 of the signature as the secret, and says signatures are PKCS#1 v1.5,
which are deterministic. Microsoft's `KeyCredentialManager` page gives the format as "PKCS #1 RSA PSS with SHA256". PSS
signatures normally include random data, so each one would differ and unlock would always fail. Other password managers
are understood to rely on the same technique, so the page may be wrong. **Test this before any other Windows work.**

**W4.** The credential has a fixed name and the challenge is in plain text in the record. The documentation says
credentials are for "the current user and application", but not what "application" means for an unpackaged program. If
another program can open ours, a single approved prompt gives it a secret that stays valid until the user enrols again.

## 3. Changes

### Stage 1: before release

1. **Record version 2 (W1). Done.** Shared Dart change, described in section 5.1 of the Linux plan. No native code.
2. **Check determinism (W2).** Run the first check in section 4. If signatures differ, the releaser needs another
   design (see stage 3). If they match, add a guard: on enrolment, sign the challenge twice and compare. This adds a
   prompt, so do it only if the check shows any variation between Windows versions or between TPM and software keys.
   Whatever the result, a failed unwrap must lead to a clear "turn off and on again" message.
3. **Protect the process (W3)**, in a new `windows/runner/process_hardening.cpp`, called first in `wWinMain` in release
   builds:
   - Set a process access list that denies same-user programs `PROCESS_VM_READ`, `PROCESS_VM_WRITE`,
     `PROCESS_CREATE_THREAD`, `PROCESS_DUP_HANDLE`, `WRITE_DAC` and `WRITE_OWNER`.
   - Exclude the program from Windows Error Reporting dumps.
   - Restrict DLL loading to System32 and the app directory. The zip build may be in a user-writable folder, where a
     planted DLL would still load; an MSIX or a Program Files installation avoids that.

   This raises the effort needed. It does not stop administrators, or a program that starts Kee Vault itself.

### Stage 2: soon after

4. **Attach the prompt to our window (W6).** Use `RequestCreateForWindowAsync` and `RequestSignForWindowAsync` where
   available (they appear in the SDK from build 26100). Detect them at run time and keep `PromptFocusGuard` as the
   fallback. The current loop brings forward *any* window with the class `Credential Dialog Xaml Host`, so another
   program could have its own window pushed to the front.
5. **Detect software keys (W5).** Call `GetAttestationAsync` after enrolment and store whether the key is TPM-backed in
   the slot. Show it in settings; do not block, because some supported machines have no usable TPM.
6. **Use package identity (W4).** If the test shows that packaged credentials are isolated, prefer the signed MSIX and
   say in the documentation that the zip build is weaker.

### Stage 3: investigate only

7. **`RequestDeriveSharedSecretAsync`** (SDK 26100) looks like a better fit than hashing a signature, and
   `ChallengeResponseKind.VirtualizationBasedSecurityEnclave` suggests results can be protected by an enclave. The
   reference pages have no description of either, so do not plan around them without a prototype.
8. **A session tier as on Linux**, for users who do not want credentials on disk. `SessionMemoryBackend` could be reused
   with Windows Hello as the check. It must not ship without the process protection above.

A privileged Windows service like the Linux broker is not recommended: Windows Hello already provides a check outside
our process.

## 4. Checks on real hardware

Add these to `reports/quick_unlock_manual_checks.md`.

- [ ] **Determinism:** sign one challenge 5 times, then again after an app restart, a reboot and a PIN change. All
      signatures are identical. Repeat with a TPM and without one (a virtual machine), on Windows 10 and 11.
- [ ] **Format:** verify the signature with the public key as PKCS#1 v1.5, then as PSS. Record which one succeeds and
      correct the code comment if needed.
- [ ] **Isolation:** a second small program, running as the same user, tries to open `KeeVaultQuickUnlock_dev` and sign.
      Record whether it opens, and what the prompt says. Repeat with Kee Vault as an MSIX.
- [ ] **Swapped and planted records** are refused with no write.
- [ ] **Memory:** a same-user program without elevation cannot open the release process for reading. Screen readers and
      the SSH agent still work.
- [ ] **Crash:** a forced crash leaves no dump file.
- [ ] **Prompt:** it appears in front when Kee Vault is minimised or in the tray.

## 5. Decisions for you

| # | Question | My recommendation |
|---|---|---|
| D1 | Block the Windows release on W1 and W2? | Yes to both |
| D2 | Support quick unlock in the zip build? | Yes, with the weaker protection documented, unless W4 proves serious |
| D3 | Offer the session tier on Windows? | Not yet |

## Sources

- [KeyCredentialManager](https://learn.microsoft.com/en-us/uwp/api/windows.security.credentials.keycredentialmanager)
- [KeyCredential](https://learn.microsoft.com/en-us/uwp/api/windows.security.credentials.keycredential?view=winrt-26100)
- [RequestDeriveSharedSecretAsync](https://learn.microsoft.com/en-us/uwp/api/windows.security.credentials.keycredential.requestderivesharedsecretasync)
- [ChallengeResponseKind](https://learn.microsoft.com/en-us/uwp/api/windows.security.credentials.challengeresponsekind)
