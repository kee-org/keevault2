# Quick unlock on Linux: security assessment and hardening plan

Status, 26 December 2026: stages 1 and 2 are implemented, which fixes F1 to F7 as far as section 4 says they can be. Stages 3
and 4 are not started. Assessed at commit `5b2e9d2`; sections 2 and 3 describe that commit.
Companion plans: `quick_unlock_hardening_plan_windows.md`, `quick_unlock_hardening_plan_other_platforms.md`.

## 1. Summary

Today, any program running as the user can recover the vault credentials without a prompt. The polkit check runs
inside Kee Vault and only decides whether *Kee Vault* goes on to read a secret. That secret is in the user's keyring,
where every unsandboxed program of that user can read it.

The assessment also found two flaws that need fixing whatever you decide about the TPM:

- **The record file is trusted when credentials are written to it (F2).** A program that can write one file can make
  Kee Vault encrypt the vault credentials to its own key. This also affects Windows.
- **The "Install policy" button can be abused to gain root (F3).**

**A TPM alone would not fix the main problem.** A TPM authenticates a machine state or a PIN, not a program. If Kee
Vault can ask it to unseal a key without a PIN, so can every other program with the same access. Isolation from
same-user programs needs either memory that they cannot read, or a more privileged process that holds the secret.

The recommendation has four stages:

| Stage | What it does | Needs a system package? |
|---|---|---|
| 1. Fix the flaws | Authenticate the record, fix the policy installer | No |
| 2. Session tier | Keep the credentials only in protected process memory, never on disk or in the keyring. The master password is needed once each time Kee Vault starts | No (only the polkit policy, as today) |
| 3. Broker tier | A small root service holds a TPM-sealed secret and does the polkit check itself. Quick unlock then survives restarts | Yes (deb or rpm) |
| 4. TPM PIN (optional) | The TPM itself checks a PIN | Yes |

Stages 1 and 2 remove the silent read and could ship together. Stage 3 is where the TPM helps. I suggest deferring
stage 4. Section 9 records the decisions made and those still open.

## 2. How it works now

1. **Enrol.** Kee Vault asks polkit to authenticate the user, creates a random 32-byte secret and stores it in the
   Secret Service (GNOME Keyring or KWallet) as `KeeVaultQuickUnlockKey_<stage>`.
2. **Record.** `quick_unlock_v1.json` in the app support directory holds an X25519 public key, its private key wrapped
   under a key derived from that secret, and the credentials encrypted to the public key.
3. **Write.** Credentials are encrypted to the public key in the file, with no prompt.
4. **Read.** Kee Vault asks polkit, reads the secret, unwraps the private key and decrypts the credentials.

The credentials are the master password hash, the Argon2 result and, for account users, `userPassKey`. Together they
open the local vault and can sign in to the service. They do not change until the password does, so one disclosure
lasts.

## 3. Findings

"Same-user program" means unsandboxed code running with the user's id, such as a malicious npm package or a
compromised editor extension.

| # | Finding | Severity | Evidence |
|---|---|---|---|
| F1 | A same-user program can read the key and decrypt the credentials with no prompt | High | Demonstrated in part |
| F2 | Kee Vault encrypts credentials to whatever public key is in the record file | High | Demonstrated |
| F3 | The policy installer copies a user-writable file as root, after a prompt | High | From code, not run |
| F4 | Nothing protects the process memory | Medium | From code; effect measured |
| F5 | A permissive polkit rule removes the prompt silently | Low | From code |
| F6 | The record and its temporary file get default permissions | Low | From code |
| F7 | Protection of a stolen disk depends on the keyring password | Low | By design |

### F1. The polkit check does not protect the secret

`PolkitReleaser.release` (`polkit_releaser.dart`) calls `checkAuthorization` and then `_secrets.read()`. Nothing links
the two. The keyring item has a fixed schema and name, and the record file has everything else that is needed.

I stored a dummy item with the plugin's schema in an isolated keyring and read it from an unrelated process: no prompt
appeared. I did not touch your real keyring, and did not chain this with decrypting a real record. The code comments
and the settings text already state this limit honestly, so it is a known design limit, not a bug.

### F2. The public key in the record is not authenticated

`WrappedBlobBackend.write` takes `record.publicKey` from disk and encrypts to it. `_usable` checks only the version,
stage, slot kind and key length. The check that would notice a swapped key is made only on *read*.

A throwaway test against the real class confirmed two cases, neither of which called the key releaser:

- **Swapped key.** Replace `publicKey` in an enrolled record. The next write is readable by the attacker.
- **Planted record.** Create a record where the user *never turned quick unlock on*. `isEnrolled()` returns true and the
  next write is readable by the attacker. In the app, `biometrics-enabled` defaults to true, so the condition is only
  that the platform probe succeeds.

The write happens when the user types the master password, which expiry forces regularly. An attacker who restores
the original file afterwards leaves little trace. **The TPM does not help here**, and nor does any other key releaser.

### F3. The policy installer can be made to install another file as root

`PolkitPolicyInstaller.install` writes the policy to a temporary directory owned by the user, then runs
`pkexec install ... <file> <destination>`. The file can be replaced while the administrator prompt is open. The
attacker's file then lands in `/usr/share/polkit-1/actions/`, where a policy can authorise a chosen program to run
through `pkexec` as root without a password. A same-user program could therefore become root. I did not run this,
because it changes system files.

### F4. Process memory is open to same-user programs

There is no `PR_SET_DUMPABLE`, so memory can be read wherever Yama's `ptrace_scope` is 0, and by the parent process
even where it is 1 (this machine uses 1). Core dumps can also contain the vault. In a test here, setting the process
non-dumpable denied reads of `/proc/<pid>/mem`, `environ`, `exe` and `root`, even to the parent.

### F5 to F7

- **F5.** Our action is `auth_self`, which is never remembered. If polkit authorises it *without* interaction, a local
  rule has overridden it. Kee Vault cannot tell and unlocks with no check.
- **F6.** `record_store_io.dart` does not set permissions. The umask here is 0002, so the file would be readable by
  others if its parent directories are.
- **F7.** The keyring is encrypted with the login password. Users with automatic login often have a blank keyring
  password, and then a stolen unencrypted disk gives up the vault credentials.

### What is already good

- Reading needs a user action and never happens at startup.
- The private key is dropped on lock, and a lock during a read is handled (`_lockGeneration`).
- The associated data binds the stage, slot and public key, and secrets are kept out of the logs.
- The bus name is used as the polkit subject, which avoids process id races.
- The releaser and backend interfaces are clean, so the changes below are contained.

## 4. What can be achieved

| Attack by a same-user program | Today | Session tier | Broker tier | Broker + TPM PIN |
|---|---|---|---|---|
| Read the credentials silently, vault locked | Succeeds | Blocked | Blocked | Blocked |
| Swap or plant the record (F2) | Succeeds | No record | Blocked | Blocked |
| Trigger a prompt and hope the user approves | Not needed | Blocked | **Possible** | Needs the PIN too |
| Read Kee Vault's memory | Depends on Yama | Blocked | Blocked | Blocked |
| Start the real app with injected code (`LD_PRELOAD`, `GTK_MODULES`) or replace its launcher | Succeeds | **Possible** | **Possible** | **Possible** |
| Capture the login or master password as it is typed (X11, fake dialog) | Succeeds | **Possible** | **Possible** | **Possible** |
| Stolen disk, blank keyring password, no disk encryption | Succeeds | Blocked | Blocked with a TPM | Blocked |

Limits to accept and to state in the documentation:

- **No design fully protects against malware running as the user.** Linux does not separate programs of one user. The
  aim is to end *silent* theft, so that an attack has to be active, needs the user, or has to wait for a password.
- **Root can read everything** once the vault is open.
- **The protection starts a moment after the program does.** A program that opens our memory in that moment can keep reading it.
  Where `ptrace_scope` is 1 or more, only the program that started Kee Vault could do so.
- **An open vault has other doors.** The Kee browser pairing keys are in the same keyring
  (`paired_key_store_secure_io.dart`). While the vault is open, a program that reads them may be able to pose as the
  browser extension. This plan does not change that; I suggest a separate review.

### Options considered

| Option | Verdict | Reason |
|---|---|---|
| TPM used directly by the app | Rejected | `/dev/tpmrm0` is limited to the `tss` group (your account is not in it). Adding the user to the group gives every program of that user the same access |
| `systemd-creds --user` | Rejected as the gate | Bound to the user id, not the program. The two polkit actions on this machine cover *system* credentials. I did not run it, because encrypting would have created a host key |
| Memory only | **Stage 2** | Little code, no privileges, works without a TPM. 1Password documents this approach: its secret "is not saved to disk" and is removed on quitting |
| Root broker, TPM-sealed | **Stage 3** | The check is made by a process the attacker cannot alter |
| TPM PIN | **Stage 4, optional** | The only option where hardware checks something the user knows |
| Setgid or file capabilities on the app | Rejected | GTK refuses to run setgid, and Flutter's `$ORIGIN` library path conflicts with secure execution |

## 5. Stage 1: fix the flaws

### 5.1 Authenticate the record (F2, all platforms with `WrappedBlobBackend`)

**Idea:** when credentials are written, the app has just opened the vault, so it holds something an attacker does not:
the Argon2 result. A tag keyed by it proves that the record was made by someone who could open the vault.

Record version 2 adds an `auth` map, keyed by the existing hashed user key:

```json
"v": 2,
"auth": { "<userKey>": { "kdf": { "type": 2, "version": 19, "salt": "…", "memory": 65536, "iterations": 3, "parallelism": 2 },
                         "salt": "<32 random bytes>", "tag": "<32 bytes>" } }
```

- `K = HKDF-SHA256(argon2Result, salt, "keevault quick unlock v2 auth|<stage>|<userKey>")`
- `tag = HMAC-SHA256(K, canonical(v, stage, publicKey, slots, userKey, kdf))`, with length-prefixed fields.

**Never key the tag with the password hash.** That would allow fast offline guessing that bypasses Argon2. With the
Argon2 result, a guess costs the same as against the vault file, which is in the same directory.

Rules for `write`, in order:

1. If this session enrolled, released the private key or already verified the record, use the public key **held in
   memory** and ignore the one in the file.
2. Otherwise verify the tag for the current user. If the vault's KDF parameters now differ from the recorded ones, run
   Argon2 once with the recorded ones. Refuse recorded parameters above a fixed cost limit, as they are untrusted.
3. If there is no valid tag, write nothing and report `record-untrusted`. Settings then offers "Turn off and on again".

New tags always use the open vault's KDF parameters, never the file's. After a local password change, rule 1 applies
and the record is tagged again. After a change on another device, rule 3 applies unless a quick unlock succeeded in
the session. Version 1 records are never used (see 5.4).

Note: `KeeVaultKdfCache.argon2ArgumentsKey` puts `memory` and `iterations` into a byte list, which keeps only their
lowest 8 bits. The new code must compare the full parameters and not that key. The truncation is a separate small bug:
64 MiB and 128 MiB give the same cache key when the salt is unchanged.

Files: `wrapped_blob_backend.dart`, `quick_unlock_backend.dart` (`write` gains a `QuickUnlockRecordAuth` argument, plus
`lastWriteFailure` and the new reason), `quick_unlocker.dart` (`_store` and its callers), `vault_cubit.dart` (pass the
KDF parameters), `quick_unlock_settings.dart`, `intl_en.arb`.

### 5.2 Policy installer (F3)

Send the policy from memory, so that no user-writable file is involved:

```
/usr/bin/pkexec /usr/bin/install -m 0644 /dev/stdin <destination>
```

Use absolute paths for both programs, and remove the temporary directory. I checked that this machine's `install`
(uutils 0.10.0) and GNU `install` both accept `/dev/stdin` without root; doing so through `pkexec` still needs a manual check.
When a system package exists it installs the policy, and the button is only for tarball builds.

### 5.3 Smaller fixes

- **F5:** call `CheckAuthorization` first *without* `AllowUserInteraction`. If it already authorises, treat quick unlock
  as unavailable (`policy-permissive`) and explain why.
- **F6:** create the temporary file with mode 0600 before writing to it, and its directory with 0700 if we create it.

### 5.4 Existing enrolments

No build with this feature has reached outside testers, so there is nothing to migrate and no notice is needed. Version 1
records are treated as "not enrolled" and deleted when found, on every platform that uses `WrappedBlobBackend`. On Linux,
the `KeeVaultQuickUnlockKey_<stage>` keyring item is deleted at the same time, because it still opens any copy of an old
record. This cleanup only matters on development machines and can be removed before the first public release.

## 6. Stage 2: session tier

The credentials live only in Kee Vault's memory, from the first password unlock until the app quits. Locking keeps
them; quitting, turning the feature off, or reaching the expiry removes them.

### Design

- **`SessionMemoryBackend implements QuickUnlockBackend`** (`session_memory_backend_io.dart`), kind `polkit-session`. It
  does not use `WrappedBlobBackend`: wrapping data under a key in the same memory adds nothing.
  - `enrol()` runs one polkit check and saves the preference `quickUnlockSessionEnabled`.
  - `write()` keeps the blob; `read()` runs the polkit check and returns it; `delete()` overwrites it.
  - `lock()` keeps it. This is the only backend where a locked app still holds the credentials, so document it there.
  - `isEnrolled()` returns the preference, so a password unlock after a restart stores the credentials again without a
    prompt.
- **`SecretBuffer`** (`protected_memory_io.dart`): the blob is kept in an `mmap` area with `mlock` and `MADV_DONTDUMP`,
  not on the Dart heap. Dart strings still exist briefly during a read or write and cannot be wiped reliably.
- **Process hardening** (`linux/runner/process_hardening.cc`), called first in `main.cc`: `prctl(PR_SET_DUMPABLE, 0)`, which
  also stops core dumps. `RLIMIT_CORE` is left alone, because programs that Kee Vault opens would inherit it. It is left out
  of Debug builds, so that debuggers work, and quick unlock is therefore unavailable in them.
- **If hardening fails, the session tier is unavailable.** The app must not fall back to unprotected memory or to the
  keyring.

### Result of the portal check

**The desktop portal refuses the protected app.** `xdg-desktop-portal` identifies a caller by opening
`/proc/<pid>/root`. With hardening on, that is denied and it refuses every call:

> Portal operation not allowed: Unable to open /proc/31700/root

`file_picker` uses the portal directly, so import, export, attachments and SSH key import would all fail. Dark mode, text size and the clock format
would be lost too (see below). Nothing else that was tested breaks.

Tested on Ubuntu 26.04.1 with `xdg-desktop-portal` 1.21.1 and its GTK backend, on a private X server and session bus:

| Check | Hardening off | Hardening on |
|---|---|---|
| Portal open and save dialogs | Work | **Refused** |
| The same through a relay process | Not needed | Work |
| Opening a link | Works | Works |
| polkit check, including the active-session rule | Works | Same answers |
| Secret Service | Works | Works |
| Release build: start, single instance, size restore, quit (`tool/e2e_linux/run.sh`) | Not run | Passes |
| Another program reads `/proc/<pid>/environ`, `maps`, `exe`, `root` of the release build | Allowed | Denied |

`/proc/<pid>/mem` was denied in both cases, because `ptrace_scope` is 1 on this machine. The first five rows used a small test
program that makes the same calls, not Kee Vault itself.

### The portal relay (decision D6, built)

- The app starts a small second program, `lib/kv_portal_relay`, before it reads any secret. It connects to the session bus and
  passes bytes between the bus and the app. The portal then sees the relay, which is readable but holds no secrets.
- It serves only the process that started it, and ends when that process ends.
- If it cannot start, file dialogs fail with a message. **The protection is never switched off to make them work.**

**It carries more than first proposed.** Flutter reads dark mode, text size and the clock format from the same portal, and falls
back to defaults without saying so when it is refused. In a test, dark mode was lost without the relay. So GLib's shared session
bus connection goes through the relay too, which includes the tray and keyring requests. Other programs of the user can
already watch the session bus, so this reveals nothing new, but **vault data must never be sent through it**.

If the relay is killed while the app runs, file dialogs, the tray and the keyring stop working until the app restarts. Unsaved
changes are not lost.

Checked with the release build on a private X11 session (`tool/e2e_linux/portal_relay.sh`): other processes cannot read the app,
dark mode is picked up, open and save dialogs appear, and the relay ends with the app, also when the app is killed. The tray
item also registers and answers.

Not tested: KDE, Flatpak, Wayland and the screen-lock signal.

### User-visible text

- Explainer: "Unlock Kee Vault with your login password or fingerprint until you quit Kee Vault. You'll need your Kee
  Vault password each time it starts."
- The unlock screen says after a start that the password is needed each time, instead of showing the "expired" message.

## 7. Stage 3: broker tier with the TPM

### Design

`kv-unlockd` is a small Rust service (`native/kv_unlockd`, using `zbus`) that runs as root, starts on demand through
D-Bus and exits when idle. **The final key needs two halves**, so that neither store is enough alone:

```
secret = HKDF-SHA256(brokerHalf ‖ keyringHalf, "keevault quick unlock linux v2|<stage>|<enrolment id>")
```

- **Broker half:** 32 random bytes, sealed with `systemd-creds` and readable only by root. This is what stops
  same-user programs.
- **Keyring half:** 32 random bytes in the Secret Service. On a machine without a TPM, this keeps protection of a
  stolen disk no worse than today.

`LinuxBrokerReleaser implements KeyReleaser` (kind `linux-broker`) combines them and plugs into the version 2
`WrappedBlobBackend`, which needs no other change.

### D-Bus interface `com.keevault.QuickUnlock1` (system bus)

| Method | Prompt | Behaviour |
|---|---|---|
| `Status() → (u api, s sealing)` | No | `tpm2+host`, `host` or `unavailable` |
| `Enrol(s stage) → (s id, ay half)` | polkit | Creates and stores a half |
| `Release(s id) → (ay half)` | polkit, every time | Returns the half |
| `Forget(s id)` | No | Deletes it. The worst abuse is having to enrol again |

Checks for `Enrol` and `Release`, in order:

1. **User:** take the uid from the bus daemon, never from an argument. An id that belongs to another user is reported
   as not found.
2. **Program:** the caller's `/proc/<pid>/exe` must be the packaged, root-owned Kee Vault file (compare device and
   inode). Hold a pidfd so the process id cannot be reused. This stops simple callers, but **not** code injected into
   the real app, so it is an extra and not the gate.
3. **Rate:** one request at a time per user, and a 5-minute pause after 3 refusals, to prevent prompt spam.
4. **Rule check:** refuse if polkit authorises without interaction (F5).
5. **polkit:** `CheckAuthorization` on the caller's bus name, action `com.keevault.quickunlock1.release` or `.enrol`,
   both `auth_self` for active local sessions and `no` otherwise.
6. **Unseal and reply.** If the caller has disconnected, drop the result.

Prompt text: "Kee Vault wants to unlock your vault. Continue only if you have just chosen to unlock it."

### Sealing

Run `systemd-creds encrypt|decrypt --with-key=auto --tpm2-pcrs= --name=kv-<uid>-<id>`, passing data by pipe.

- **Why the tool and not a TPM library:** it handles key hierarchies, encrypted sessions and machines with no TPM. The
  tool exists from systemd 250. The user-scoped mode needs 256, but the broker does not use it.
- **Why no PCRs:** binding to PCR 7 would break quick unlock after some firmware and Secure Boot updates. The broker
  half does not leave root in any case. Pass the option explicitly, because the default has varied between versions as
  far as I know (the current manual says none).
- A cleared TPM, a new mainboard or a failed unseal is reported as `notEnrolled`: the master password works, and the
  user enrols again.

### Service sandbox

`Type=dbus`, `StateDirectory=keevault-unlockd` with mode 0700, `CapabilityBoundingSet=CAP_SYS_PTRACE` (needed to
identify a non-dumpable caller), `NoNewPrivileges`, `ProtectSystem=strict`, `ProtectHome`, `PrivateNetwork`,
`RestrictAddressFamilies=AF_UNIX`, `MemoryDenyWriteExecute`, `SystemCallFilter=@system-service`, `LimitCORE=0`.
Device access is closed except for the TPM. `systemd-creds` also has to create and read
`/var/lib/systemd/credential.secret`, so test the sandbox with that file missing.

### Packaging

The broker needs root-owned files, so it needs a real package. No deb or rpm build exists today.

- Contents: the app in `/usr/lib/keevault`, `kv-unlockd` in `/usr/libexec`, the unit, the D-Bus service and bus policy
  files, and the polkit actions. Use **one broker for all stages**; `stage` is a parameter.
- **Do not add a "download and install the broker" button.** It would recreate F3 on a larger scale.
- Settle the names together with the provisional app id in `flatpak/app_id.txt`.
- **Flatpak, tarball and non-systemd systems use the session tier.** In a Flatpak the bus sees the sandbox's proxy
  rather than the app, so the program check cannot work as designed.

### Choosing a tier

`createWrappedQuickUnlockBackend` becomes `LinuxQuickUnlockBackend`, which picks once per process: the broker if
`Status()` succeeds, otherwise the session tier. If the user enrolled with the broker and it is missing, say so and use
the password. **Never move a user silently to a weaker tier.**

## 8. Stage 4: TPM PIN (optional)

The broker would create a TPM object whose authorisation value comes from a PIN typed in Kee Vault, with the TPM's
lockout enabled. A phished polkit approval would no longer be enough, and even root could not unseal without the PIN.

I suggest deferring it:

- `systemd-creds` has no PIN option, so this needs a TPM library (`tss-esapi`) in a root service.
- The lockout counter is shared by the whole TPM. A program that caused wrong guesses could lock out a **disk
  encryption PIN**, so the broker would need strict limits below the TPM's own.
- It replaces a fingerprint with typing, which removes much of the benefit of quick unlock.

## 9. Decisions

Agreed on 26 December 2026:

| # | Question | Decision |
|---|---|---|
| D1 | Is it acceptable to need the master password at each app start when there is no broker? | Yes |
| D2 | Remove the keyring-only mode? | Yes, done |
| D6 | How should file dialogs work with the protection on? | Through a relay process (section 6) |
| D4 | Has any build with quick unlock on Linux or Windows reached outside testers? | No, so no migration or notice (5.4) |

Still open:

| # | Question | My recommendation |
|---|---|---|
| D3 | Build the broker now or after stages 1 and 2? | After. It depends on deb and rpm packaging, which could be scoped with `flutter_release_desktop.yml` |
| D5 | Stage 4? | Defer |

## 10. Order of work and tests

1. **5.2 policy installer.** Done.
2. **5.1 and 5.3, record version 2.** Done. Also fixes Windows and the web.
3. **Portal relay and session tier.** Done.
4. **deb and rpm packaging.**
5. **Broker**, then `LinuxBrokerReleaser`, then an external review of the broker before release.

| Area | Tests |
|---|---|
| Record v2 | The two attacks from F2 as permanent tests (swapped and planted key); changed slots, KDF or user; v1 treated as not enrolled and deleted; password changed here and elsewhere; two accounts; excessive KDF parameters refused; fixed vectors for the tag |
| Installer | Fixed absolute command line; policy sent on stdin; no file created |
| Session tier | Nothing written to disk or keyring; survives lock, not quit; expiry; polkit refusal; unavailable if hardening failed |
| Process hardening | In `tool/e2e_linux`: another process of the same user cannot open `/proc/<pid>/mem` of the release build |
| Broker | Rust unit tests with fake polkit and sealing; integration tests on a private bus; a VM with `swtpm` for sealing, wrong user, wrong program, refusal limits, permissive rule and cleared TPM |
| Manual | New Linux section in `quick_unlock_manual_checks.md`: GNOME and KDE, fingerprint and password, X11 and Wayland, with and without a TPM, suspend and resume |

Also update the quick unlock section of `CLAUDE.md`, the header comments in `key_releaser.dart` and
`polkit_releaser.dart`, and the `quickUnlockExplainerLinux` text.

**Done when** a test program running as the same user, with the vault locked, can read the home directory, keyring and
session bus and still not get the credentials without a visible prompt.

## 11. Not verified

- F3 was not run. F1 was shown for the keyring step only.
- The new policy installer was run without `pkexec` only. Installing through the real administrator prompt needs a manual check.
- Record version 2 was not run on Windows.
- Quick unlock with a real polkit prompt was not run in the built app. The tests use a stand-in for polkit.
- `systemd-creds` was not run, and I did not test on KDE, Flatpak or another distribution.

## Sources

- [systemd-creds manual](https://www.freedesktop.org/software/systemd/man/latest/systemd-creds.html)
- [polkit manual](https://www.freedesktop.org/software/polkit/docs/latest/polkit.8.html) and [Authority interface](https://www.freedesktop.org/software/polkit/docs/latest/eggdbus-interface-org.freedesktop.PolicyKit1.Authority.html)
- [1Password: security of system authentication on Linux](https://support.1password.com/system-authentication-linux-security/)
- [PR_SET_DUMPABLE manual](https://man7.org/linux/man-pages/man2/PR_SET_DUMPABLE.2const.html)
- Portal reports: [Snapcraft forum](https://forum.snapcraft.io/t/file-chooser-doesnt-show-using-kde-neon-extension/29244?page=2), [WebKit bug 219010](https://bugs.webkit.org/show_bug.cgi?id=219010)
