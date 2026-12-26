# Quick unlock manual checks

Checks that a person must run on real hardware, because they cannot run on the Linux machine where the code is
written. Quick unlock has one backend per platform family (the OS-gated store on Android, iOS and macOS; the wrapped
record with a key releaser on web and Windows; protected memory on Linux). Each section below covers one platform. Anything marked
UNVERIFIED was written on Linux and has not been built or run on the platform it names. The web checks that Chromium's
virtual authenticator can do are automated in `tool/e2e_web` ('quick unlock: ...'); the Web section lists the rest.

## Record checks (web and Windows)

The record is authenticated (`lib/credentials/quick_unlock/quick_unlock_record_auth.dart`). Unit tests cover the attacks. These
lines check the ordinary cases on a real platform.

- [ ] Turn quick unlock on, restart the app, unlock with the **password**, restart again: quick unlock still works.
- [ ] Change the vault's password security boost on another device, sync, restart, unlock with the password, restart: quick
      unlock still works.
- [ ] Change the password on another device. On this one, restart and unlock with the new password without using quick
      unlock: Settings says quick sign-in could not be updated. Turning it off and on again fixes it.

## Windows (Windows Hello, `windows/runner/os_biometric.cpp`)

Build and prerequisites: Windows 11 with Windows Hello set up (PIN or face or fingerprint).

- [ ] The Windows build succeeds with the runner's /W4 /WX settings (`flutter build windows`), with no warnings from
      `os_biometric.cpp`.
- [ ] Enrol: turning on quick unlock shows two Windows Hello prompts, one for creating the credential and one for the
      signature. Both come to the front when the app window is focused.
- [ ] Enrol from the tray (window hidden, app still running): both prompts still come to the front.
- [ ] Unlock: one Windows Hello prompt. Approving it unlocks the vault.
- [ ] Unlock, then cancel the prompt: the error is treated as cancelled and the unlock button stays usable.
- [ ] A second unlock while a prompt is open is refused ('busy'), not hung. The first prompt still works.
- [ ] Change the Hello PIN (Settings, Accounts, Sign-in options), then unlock: quick unlock still works with the same
      credential.
- [ ] Remove Windows Hello (Settings, Accounts, Sign-in options): the setting shows "not available" after the next
      probe, and unlock falls back to the master password without an error loop.
- [ ] Close the window while a Hello prompt is open: no crash, and the app quits or stays in the tray as before.
- [ ] After a reboot: unlock works with one prompt (the signature is deterministic, so the same key comes back).
- [ ] The MSIX build and the zip build share the credential (same stage name, same credential): enrol in one, unlock
      in the other.
- [ ] Turn quick unlock off: the Windows Hello credential is deleted (the next enrol shows the creation prompt again
      rather than reusing an old key).

Results: record the date, the Windows version, the build (`debug`, `release`, zip or MSIX) and pass or fail for each
line in the table below.

| Date | Windows version | Build | Result | Notes |
|---|---|---|---|---|
|  |  |  |  |  |

## Linux (polkit, memory only)

Build and prerequisites: a **release** build (debug builds are not protected, so quick unlock is unavailable in them), a desktop
with polkit, and a way to test the fingerprint prompt if the distribution supports it. The policy is
`linux/polkit/com.keevault.keevault.quickunlock.policy`. The credentials are kept only in the app's protected memory, so the
password is needed once each time the app starts. `tool/e2e_linux/portal_relay.sh` covers the memory protection, dark mode and
that the dialogs open.

- [ ] Restart the app with quick sign-in on: the unlock screen asks for the password, says it is needed at each start, shows no
      error and offers no quick unlock button. After unlocking and locking again, the button is there and works.
- [ ] While locked, `cat /proc/$(pgrep -x keevault)/environ` says "Permission denied".
- [ ] Really pick and save files, on GNOME and KDE, X11 and Wayland, and in Flatpak: import, add an attachment, export.
- [ ] Switch the desktop between light and dark mode, and change its text size, while the app runs and before it starts.
- [ ] Open a link and an attachment, use the tray, and check that locking the screen locks the vault.
- [ ] Policy not installed: the setting says the polkit policy is missing and offers "Install". Nothing else is offered.
- [ ] Install from the setting: pkexec shows its administrator prompt, then `/usr/share/polkit-1/actions/
      com.keevault.keevault.quickunlock.policy` exists with mode 0644. The setting then changes to "available" on the
      next probe.
- [ ] Install from the setting, then dismiss the administrator prompt: the setting says the policy was not installed.
- [ ] Straight after installing the policy, without restarting: turn quick sign-in on, lock, and unlock with it.
- [ ] Add a local polkit rule that returns `polkit.Result.YES` for the action: the setting explains that the system approves
      without asking, and quick unlock cannot be used. Remove the rule afterwards.
- [ ] Enrol: polkit shows its authentication prompt once. Cancelling it leaves quick unlock off with no error loop
      (polkit does not tell a cancel from a denial, so both show as cancelled).
- [ ] Unlock: polkit prompts every time after a lock (`auth_self`, no keep). Approving it unlocks the vault.
- [ ] Fingerprint: where pam_fprintd is configured for polkit, the prompt accepts a fingerprint. Where it is not,
      the prompt asks for the login password. Both are acceptable.
- [ ] Flatpak: the setting says the policy must be installed on the host by hand (no install button). With the policy
      installed on the host, enrol and unlock prompt through the system bus (the `system-bus-name` subject works inside
      the sandbox).
- [ ] KDE (Plasma) and GNOME: the polkit agent shows the prompt on both, in front of the app window.
- [ ] Remove the policy file (`sudo rm`), then unlock: the setting reports the policy as missing and the master
      password still works.

Results: record the date, the distribution and desktop, the polkit agent, and pass or fail for each line.

| Date | Distribution and desktop | polkit agent | Result | Notes |
|---|---|---|---|---|
|  |  |  |  |  |

## Web (WebAuthn PRF)

The automated part is in `tool/e2e_web` (`quick unlock: ...`, with a virtual authenticator). These lines need a real
browser and a real platform authenticator on a secure origin (https, or http://localhost for a local build).

Build and prerequisites: a browser with WebAuthn PRF support, a platform authenticator (Touch ID, Windows Hello, an
Android screen lock through Chrome or Edge), and the dev or beta build served over https.

- [ ] Settings shows "Quick sign-in is off for this device." and "Turn on" on a platform authenticator with PRF. Turning it on shows the
      system's own prompt (create, then the signature), then "Quick sign-in is on for this device.".
- [ ] Lock, then "Unlock with your device": one system prompt, and the vault opens. Cancelling the prompt leaves the
      button usable and shows no error.
- [ ] Reload the page: the unlock screen shows the button and no system prompt appears before it is pressed.
- [ ] A browser or authenticator without PRF: Settings says "This browser can't protect Kee Vault's key with your screen
      lock. Try another browser." or, after "Turn on", shows the SnackBar that begins "Your device created a credential but it can't protect Kee Vault's key".
- [ ] Turn quick sign-in off: Settings says it is off, the unlock screen no longer offers the button, and the browser's
      passkey list still has "Kee Vault quick unlock (this device)" (a page cannot delete it; remove it by hand there).
- [ ] Quick sign-in still works after the browser is restarted (the credential is kept by the platform).
- [ ] Firefox and Safari: the same flow, or the reason they cannot do it.

Results: record the date, the browser and its version, the authenticator, and pass or fail for each line.

| Date | Browser and version | Authenticator | Result | Notes |
|---|---|---|---|---|
|  |  |  |  |  |
