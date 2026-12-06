# SSH agent manual checks

Checks that a person must run on the real platform, because they cannot run on the Linux machine where the code is
written. Each stage adds a section. Anything marked UNVERIFIED was written on Linux and has not been built or run on the
platform it names.

## Contents

| Section | Platform it needs |
|---|---|
| 3A: Windows private pipe and OpenSSH pipe (also VS Code Remote-SSH and Git with System32 ssh) | Windows, unpacked build |
| 3B: Pageant named pipe and Pageant window (also plink, PuTTY and WinSCP) | Windows, PuTTY 0.75+ and older, WinSCP |
| P0(b): pipes from an installed MSIX | Windows, signed MSIX install |
| P0(c): interop with KeeAgent, KeePassXC 2.7 and 2.8, Strongbox, Kee Vault 1 | Windows (KeeAgent), Linux or macOS (KeePassXC), iOS or macOS (Strongbox), any (Kee Vault 1) |
| 2D and 2E: settings, approval dialog, unlock banner, entry editor (on screen) | Linux, Windows, macOS; a phone and web for the mobile check |
| 2F: Tray and hide-on-close | GNOME with and without AppIndicator, KDE, Windows, macOS, Flatpak |
| 4B: Peer identity on macOS and Windows | macOS, Windows |
| 4D: Native signer | Windows and macOS (Linux verified) |
| 4A and 4C: entry policy switches and notifications | Linux GNOME, KDE and Wayland; macOS and Windows have no notifications yet |
| macOS: sandboxed socket, home path, path length, peer identity | macOS, App Sandbox build |
| Flatpak: socket path and PID visibility | Linux with flatpak-builder |
| Argon2 self-test fails in debug builds (pre-existing, not the agent) | Any desktop debug build |

Each item lists its steps and the expected result. Results go in the table at the end of each section, with the date,
the platform version and the build (`debug`, `release`, or the MSIX identity).

## 3A: Windows private pipe and OpenSSH pipe

Files: `windows/runner/ssh_agent_pipes.{h,cpp}` (UNVERIFIED, never compiled), the registration in
`flutter_window.{h,cpp}` and `CMakeLists.txt` (links `advapi32.lib`), `lib/ssh_agent/transport/windows_channel.dart`.
The Dart side is tested on Linux with a fake channel (`test/ssh_agent/transport/windows_channel_test.dart`).

Before the first run, build the app on Windows and fix any compile errors in `ssh_agent_pipes.cpp` first. The runner
code was written without a compiler.

1. **Build.** `tool/build_desktop.sh windows dev` builds, and writes the zip and the unsigned MSIX. Expect no errors
   from `ssh_agent_pipes.cpp`. Check the warnings about `GetUserNameW`, `CreateNamedPipeW` and `CancelIoEx`.
2. **Private pipe, PowerShell.** Start Kee Vault (dev stage) with the SSH agent enabled and a vault open with at least
   one SSH key. Then run:
   `$env:SSH_AUTH_SOCK='\\.\pipe\keevault.<user>.ssh-agent.dev'; ssh-add -l`
   The key must be listed. `<user>` is the Windows user name with characters outside `[A-Za-z0-9._-]` replaced by `_`.
3. **ssh.exe with IdentityAgent.** In `~/.ssh/config`, set `IdentityAgent "//./pipe/keevault.<user>.ssh-agent.dev"`
   (the forward-slash form). Run `ssh -v` against a host that accepts the key. Also try the backslash form
   `IdentityAgent "\\\\.\\pipe\\keevault.<user>.ssh-agent.dev"`. Record which form Win32-OpenSSH accepts. The
   forward-slash form is from the JGit documentation and the doubled-backslash form from a GnuPG mailing-list post.
   Neither was checked against the Win32-OpenSSH source.
4. **OpenSSH pipe, service stopped.** Run `Get-Service ssh-agent`. Stop it and set it to Disabled (admin shell:
   `Set-Service ssh-agent -StartupType Disabled; Stop-Service ssh-agent`). Restart Kee Vault and check the settings
   show the OpenSSH pipe as started. Then run `ssh-add -l` with `SSH_AUTH_SOCK` unset, using the built-in
   `C:\Windows\System32\OpenSSH\ssh-add.exe`.
5. **OpenSSH pipe, service running.** Start the `ssh-agent` service again. Restart Kee Vault. The settings must say
   the OpenSSH pipe is in use and that the service is running, and must explain how to disable it. The private pipe
   must still work.
6. **Service absent.** On a machine without the OpenSSH client feature, the detail must say the service is not
   installed, and the OpenSSH pipe must start.
7. **VS Code Remote-SSH.** With the OpenSSH pipe free, VS Code's built-in ssh must list the key. Check
   `remote.SSH.useLocalServer` and the `ssh.exe` that VS Code runs.
8. **Git with System32 ssh.** Run `git -c core.sshCommand=C:/Windows/System32/OpenSSH/ssh.exe ls-remote <repo>` against
   a host that uses the key. Git for Windows' bundled ssh does not use Windows named pipes, so it is expected to ignore
   the agent.
9. **Stop and restart.** Stop the agent from the settings, then start it again. Both pipes must come back without a
   restart of the app. Closing the app must leave no pipe behind (`ssh-add -l` then fails cleanly).
10. **Timeout.** With a sign request waiting on an approval prompt for more than 60 s, the client must get a failure
    and not hang. Use `ssh -vvv` and check for `SSH_AGENT_FAILURE`. The native side answers this, not Dart.
11. **Frame cap.** Send a frame with a length prefix above 256 KiB (for example with a small PowerShell client). The
    connection must be dropped and the app must not crash.
12. **MSIX.** Install the unsigned MSIX from `tool/build_desktop.sh windows <stage>` (sideload with developer mode).
    Repeat steps 2 and 4. The plan says no new capability is expected for pipes. If the MSIX build cannot reach the
    pipes, check the packaged app's pipe name and the App Container rules. The plan says the Microsoft docs disagree
    about `LOCAL\`, so test it.
13. **Second user.** Sign in as a second Windows user (or use fast user switching) and run `ssh-add -l` against the
    first user's `\\.\pipe\keevault.<user1>.ssh-agent.dev`. The open must fail with access denied. The first user's
    pipe must not answer the second user.
14. **Squatter.** Before starting the app, create a pipe with the same name from another program. The settings must
    report the pipe as in use, not as started.

## 3B: Pageant named pipe and Pageant window

Files: `windows/runner/pageant_window.{h,cpp}` (UNVERIFIED, never compiled), the Pageant parts of
`windows/runner/ssh_agent_pipes.{h,cpp}`, `windows/runner/CMakeLists.txt` (links `crypt32.lib`, `bcrypt.lib`,
`secur32.lib`), `lib/ssh_agent/transport/windows_channel.dart`. Both Pageant transports are off by default. The settings
`sshAgentPageantPipe` and `sshAgentPageantWindow` (device settings, `lib/ssh_agent/app/ssh_agent_settings.dart`) have no
UI yet, so turn them on by editing the setting in a test build until the settings toggles exist.

Pageant pipe name: `\\.\pipe\pageant.<user>.<64 lowercase hex>` (PuTTY `agent_named_pipe_name.c`,
`capi_obfuscate_string`). Pageant window: hidden top-level window, class and title `Pageant`, mutex
`Local\pageant-mutex.<user>`.

### 3B.1 Pipe name matches the one real Pageant creates

Steps:
1. Start PuTTY's Pageant (PuTTY 0.75+) with a key loaded. In PowerShell run
   `[System.IO.Directory]::GetFiles('\\.\pipe\') | Select-String pageant`. Note the name.
2. Stop Pageant. Start Kee Vault with the Pageant pipe setting on and the vault unlocked. Run the same command.
3. Expected: the name from step 1 is listed again, and it is the same string as in step 2 (same user, same hash).
   If the name differs, the hash or the user name is wrong (check `PageantUserName` and the padding in
   `ObfuscatedPageantHex`).
4. Expected: `pageantPipe` is `started` in the debug log, and `pageantWindow` is `notRequested` unless its setting is on.

### 3B.2 PuTTY and plink over the Pageant pipe (PuTTY 0.75 or later)

Steps:
1. Kee Vault running, Pageant pipe setting on, Pageant (PuTTY's) not running. Unlock the vault with a key in it that
   is authorised on a test host.
2. Run `plink.exe -agent user@host` (or PuTTY with "Attempt authentication using Pageant" set).
3. Expected: the login succeeds with the vault key. The approval dialog shows the program as unverified (Pageant
   requests carry no pid or exe for the window; the pipe requests carry the pid of the client, so the pipe path should
   show the program name).

### 3B.3 Older PuTTY or WinSCP over the Pageant window

Steps:
1. Pageant pipe setting off, Pageant window setting on. Kee Vault unlocked.
2. Use a PuTTY older than 0.75 (or WinSCP, which uses the window) to log in with the vault key.
3. Expected: login works. The approval prompt shows the program as unverified.
4. Expected: `pageantWindow` is `started` in the debug log. `FindWindow("Pageant", "Pageant")` (from a small
   PowerShell or C# script) finds the window while Kee Vault runs and not after it quits.

### 3B.4 Coexistence with a running Pageant

Steps:
1. Start PuTTY's Pageant first. Then start Kee Vault with both Pageant settings on.
2. Expected: `pageantPipe` is `inUse` and `pageantWindow` is `inUse` in the debug log. Kee Vault still serves its
   private pipe and OpenSSH pipe (if free) and the approval flow works for them.
3. Expected: the Pageant keys keep working through PuTTY's own Pageant.
4. Quit PuTTY's Pageant and restart Kee Vault. Expected: both Pageant statuses are `started`.

### 3B.5 A second Windows session cannot use our window

Steps:
1. Session A: Kee Vault running with the Pageant window on.
2. Session B (another user, or fast user switching with a second account): run a small client that sends
   `WM_COPYDATA` with `dwData` 0x804e50ba and a mapping it created. A mapping owned by another user must be refused.
3. Expected: the reply is never written by Kee Vault for the other user's mapping (the owner SID check in
   `OwnerAllowed` fails, the mapping is not mapped, and the client gets no reply).

### 3B.6 Timeouts and a missing client reply

Steps:
1. With Kee Vault locked (approval prompt not answered, or the window not responding), send a request from PuTTY or
   `plink`.
2. Expected: after 60 s the client gets a FAILURE and does not hang forever. Kee Vault logs no key material.

## 4D: native signer (libkv_ssh_crypto)

Status by platform. The Linux x64 path is built and checked on this machine. Windows and macOS are **UNVERIFIED**: the
CMake and Xcode steps below were written on Linux and have not been run on those systems.

- **Linux x64: verified.** `fvm flutter build linux --debug` builds the crate (`native/kv_ssh_crypto`, release profile)
  and installs `bundle/lib/libkv_ssh_crypto.so`. `fvm dart run tool/ssh_agent_spikes/native_selftest.dart <path>` loads
  that file and passes the self-test. Its only dynamic dependencies are libc and libgcc_s. Not run: `flutter build linux
  --release` through `tool/build_desktop.sh`, and the Flatpak build (see below).
- **Windows (x86_64 MSVC): UNVERIFIED.** `windows/CMakeLists.txt` runs `cargo build --release --target
  x86_64-pc-windows-msvc` and installs `kv_ssh_crypto.dll` next to `keevault.exe`. The runner zip contains the whole
  `build/windows/x64/runner/Release` folder, so the DLL is in it. The MSIX is made from the same folder by `msix:create`,
  which has not been checked for the DLL.
- **macOS (universal): UNVERIFIED and NOT wired.** `macos/Runner.xcodeproj` is not edited. The CI macOS job installs
  Rust but does not build the crate, so the macOS app runs on the Dart signer.

### Linux steps (done)

1. `export PATH=$HOME/.cargo/bin:$PATH` (or set `CARGO`), then `fvm flutter build linux --debug`.
   The CMake warning `cargo was not found` means the crate was skipped and the app will use the Dart signer.
2. `ls build/linux/x64/debug/bundle/lib/libkv_ssh_crypto.so`.
3. `fvm dart run tool/ssh_agent_spikes/native_selftest.dart build/linux/x64/debug/bundle/lib/libkv_ssh_crypto.so`
   must print `PASS: self-test`. With `KV_SSH_CRYPTO_LIB=/nonexistent` the same script must exit 1 and print
   `could not open`.
4. In the debug app, the log must show `native signer kv_ssh_crypto 0.1.0 passed its self-test` at debug level. A
   missing library gives one `SSH agent: native signer unavailable (...)` line at warning level instead.

### Windows steps (UNVERIFIED)

1. Install Rust with rustup (default MSVC host). `rustup target add x86_64-pc-windows-msvc` is only needed if the host
   differs. CI's `dtolnay/rust-toolchain@stable` step does this on `windows-latest`.
2. `tool/build_desktop.sh windows beta` (or `flutter build windows`). Expect `kv_ssh_crypto.dll` next to
   `keevault.exe` in `build/windows/x64/runner/Release`. Check the CMake output for the `Building the native SSH
   signer` line and for any warning about cargo.
3. Run `fvm dart run tool/ssh_agent_spikes/native_selftest.dart <Release folder>\kv_ssh_crypto.dll`. It must print
   `PASS`.
4. Run the app and check the debug log as on Linux. The native-signer loader looks for `kv_ssh_crypto.dll` in the
   executable's folder.
5. Known risks to test: `calloc` and `free` are looked up in `ucrtbase.dll` (`native_ssh_signer_ffi.dart`), not in
   the process. If that lookup fails, the app logs `native signer unavailable` and uses the Dart signer. Also check that
   `getrandom` (BCryptGenRandom) works and that the signing self-test passes, which uses RSA blinding.
6. MSIX: after `msix:create`, check that the package contains `kv_ssh_crypto.dll` (`makeappx unpack` or the zip).

### macOS steps (UNVERIFIED, not wired)

The app loads the library from `Kee Vault.app/Contents/Frameworks/libkv_ssh_crypto.dylib`
(`native_ssh_signer_ffi.dart`). It first looks for a copy already linked into the process. The steps below assume the
project's deployment target of 26.0 (`macos/Runner.xcodeproj`, `macos/Podfile`).

1. Add the Rust targets: `rustup target add aarch64-apple-darwin x86_64-apple-darwin`.
2. Build each target in `native/kv_ssh_crypto` with `cargo build --release --target <target>` and
   `MACOSX_DEPLOYMENT_TARGET=26.0`. Each run writes `target/<target>/release/libkv_ssh_crypto.dylib`.
3. Make a universal file: `lipo -create -output libkv_ssh_crypto.dylib <arm64 dylib> <x86_64 dylib>`, then
   `lipo -info` to check both architectures.
4. Set the install name: `install_name_tool -id @rpath/libkv_ssh_crypto.dylib libkv_ssh_crypto.dylib`.
5. Embed it: in `Runner.xcodeproj`, add a Copy Files phase (destination Frameworks) or a Run Script phase that copies
   the dylib into `${BUILT_PRODUCTS_DIR}/${PRODUCT_NAME}.app/Contents/Frameworks/`. Do this in Xcode, not by hand-editing
   `project.pbxproj`. The Run Script phase would call cargo for both targets and `lipo`.
6. Codesign with the app's identity: `codesign --force --options runtime --sign "<identity>" <app>/Contents/Frameworks/libkv_ssh_crypto.dylib`,
   then sign the app. Hardened runtime with library validation accepts a library signed by the same team.
7. Check: `codesign --verify --deep --strict <app>`, then `fvm dart run tool/ssh_agent_spikes/native_selftest.dart
   <app>/Contents/Frameworks/libkv_ssh_crypto.dylib` (run on a Mac with the same architecture as the dylib you test).
8. Launch the app and confirm the debug log line for the self-test. Repeat on an Intel Mac if one is available.

### Flatpak (not run)

`tool/flatpak/generate.dart` copies the whole Linux bundle (`cp -a bundle/. /app/lib/keevault/`), so
`libkv_ssh_crypto.so` is in `lib/` next to the executable, where the loader looks. No Rust SDK extension or vendored
crates are needed, because the CI Linux job builds the crate before the Flatpak job unpacks the bundle. Check, after
`flatpak-builder`: `ls /app/lib/keevault/lib/libkv_ssh_crypto.so`, and run the app inside the sandbox with the debug
log. If the Flatpak build ever compiles the crate itself, add `org.freedesktop.Sdk.Extension.rust-stable` to the
manifest and vendor the crates (`cargo vendor` or `flatpak-cargo-generator`); `native/kv_ssh_crypto/Cargo.lock` pins
the versions.

### Security checks for 4D (all platforms)

- No key material is logged. The factory's fallback line holds only the stage and the reason. Check the log for any
  base64 or PEM text after a fallback.
- The library is loaded from the app bundle only. `KV_SSH_CRYPTO_LIB` is a developer override. Check that it is not
  set in a release environment.
- Lock: after the vault locks, the native store must be empty (`kv_ssh_key_count()` returns 0). The key registry must
  call `releaseAll()` on every lock path. That wiring belongs to the coordinator (`SshKeyRegistry` with the native
  signer), so check it once it is applied.

## 2F: Tray and hide-on-close

Files: `lib/desktop/tray_controller.dart` (logic, tested on Linux with a fake tray), `lib/desktop/tray_platform_native.dart`
(tray_manager), `lib/desktop/window_controller.dart`, `lib/desktop/tray_dialogs.dart`, `assets/tray/`. The tray behaviour
on real desktops is not verified by any automated test. Run these on each desktop with the SSH agent enabled and
"Closing the window keeps the agent running" on (the default once the agent is on).

Known limits, decided up front:
- **Linux without a StatusNotifier host (GNOME without the AppIndicator extension, and minimal window managers)**: the
  app asks D-Bus (`gdbus call ... NameHasOwner org.kde.StatusNotifierWatcher`). With no host, or without `gdbus`, closing
  minimises the window instead of hiding it. The check can be wrong in both directions, so verify it.
- **Linux tray clicks**: the panel keeps the clicks, so on Linux the icon only opens its menu. "Open Kee Vault" is the way
  back there, not a left click.
- **Flatpak**: the manifests now allow `--talk-name=org.kde.StatusNotifierWatcher` (`tool/flatpak/generate.dart`). If
  `gdbus` is missing from the GNOME runtime, the check fails and closing minimises (safe, but then the tray is never used).
- **macOS Dock**: hiding keeps the Dock icon, and clicking the Dock icon does not reopen the window (no reopen handler).
  The menu bar icon's "Open Kee Vault" is the way back. Cmd+Q and logout still quit.

Checks:
1. **Build.** `fvm flutter build linux --debug` (needs `libgtk-3-dev libx11-dev libxi-dev`; see CLAUDE.md). Also check
   the Windows and macOS builds: `tool/build_desktop.sh windows dev` and `tool/build_desktop.sh macos dev` compile the
   nativeapi core in the build hook (`cnativeapi`, with clang on macOS, MSVC on Windows). Android and iOS skip that
   hook (`pubspec.yaml`, `hooks: user_defines`); confirm an Android and an iOS build still work.
2. **Ubuntu GNOME with the AppIndicator extension (Ubuntu's default).** Enable the agent, keep closing on. The icon appears
   in the top bar with the tooltip "Kee Vault: the SSH agent is running". Close the window: it disappears, the vault is
   locked (open the app: the lock screen), and `ssh-add -l` still answers. Use the tray's Open: the window comes back and
   the one-time explanation appears. Tick "Don't show again", hide and open again: no explanation.
3. **Ubuntu GNOME without the extension.** Disable AppIndicator. Close the window: it must be minimised (in the dash or
   Alt+Tab), not hidden. Record what appears.
4. **KDE Plasma.** Same as 2, and check the menu: Open, Lock, Quit. Left click on the icon opens the window.
5. **Windows 11.** The icon is in the notification area (check the overflow). Left click opens the window, right click
   opens the menu. Close hides the window (no taskbar entry). Check the icon at 100%, 150% and 200% scaling, and in dark
   and light themes (the .ico is coloured, not a template).
6. **macOS.** The menu bar icon is a black template image (it must invert in dark mode). A click opens the menu. Close
   hides the window and keeps the Dock icon. Cmd+Q quits (after the save and lock) and removes the icon.
7. **Failed save.** Make the save fail (for example, make the vault file read-only). Close: the window stays open and the
   "could not save" message appears. There is no "Quit and discard" offer. The tray Quit does offer it.
8. **Quit.** Tray Quit saves, locks, removes the icon and ends the process. `ssh-add -l` then fails cleanly, and the
   socket file is gone (`~/.keevault<suffix>/agent.sock` on Linux, or the Flatpak path in the Flatpak section below).
9. **Settings toggles.** Turn the agent off: the icon goes away within a few seconds, and close quits as it did before.
   Turn "Closing the window keeps the agent running" off with the agent on: the icon goes away and close quits.
10. **Lock from the tray.** Lock: the vault locks, the window stays where it was (no hide, no focus change).

## 4A and 4C: entry policy switches and desktop notifications

Files: `lib/widgets/ssh_agent/entry_ssh_section.dart` (Advanced area, read-only constraints), `lib/ssh_agent/app/ssh_agent_notifier*.dart`
(the notifier: Linux over D-Bus; none yet on macOS and Windows), `lib/widgets/ssh_agent/ssh_agent_ui_delegate_impl.dart`
(the dialog and notification race). The Linux notifier was run on this machine (GNOME-style freedesktop server); macOS and Windows
are UNVERIFIED: written on Linux, never built or run there.

Build note: `local_notifier` was removed again because it made every Linux build and package depend on libnotify, which Linux does not use (it notifies over D-Bus). macOS and Windows have no SSH agent notifications yet (a follow-up through the runners); the approval dialog is the only prompt there. Linux needs no libnotify: the notifier talks to the
freedesktop service with `package:dbus`, which is pure Dart, so neither a Linux build machine nor the CI runner needs an extra package for it.

1. **Linux, GNOME: use notification.** Enable the SSH agent, open a vault with a key, run `git commit -S` (or
   `ssh-keygen -Y sign`). A "Kee Vault used an SSH key" notification appears with the key title and program. Repeat within 10 s
   for the same key: only one appears. Turn "Notify when a vault key is used" off: no further use notifications.
2. **Linux, GNOME: approval notification.** Use a key whose entry is set to ask every time, with the Kee Vault window minimised
   or on another desktop. The dialog and the notification "Allow SSH key use?" must both appear. Click Approve once: the request
   succeeds, the dialog closes and the notification goes. Repeat and click Deny: the request fails (`Permission denied`) and the
   dialog closes.
3. **Linux: dialog answers first.** Repeat 2 and answer in the dialog. The notification must disappear, not stay on screen.
4. **Linux: no notification server.** Stop the notification service (or run with `DBUS_SESSION_BUS_ADDRESS` pointing at a bus with
   no service). Approval still works through the dialog only, and the log shows one line "desktop notifications unavailable".
5. **Linux, KDE Plasma.** Same as 1 and 2. Check the notification shows Approve once and Deny buttons, and that the "Allow until the
   vault locks" option is not offered from the notification (only in the dialog). Check KDE's notification settings do not hide
   critical notifications, since approval notifications use urgency critical.
6. **Wayland.** Run the app under a Wayland session with the window unfocused. The approval notification must appear (Linux always
   raises one).
7. **Privacy.** Key titles and program names are shown in notifications, which lock screens may show. Check how the desktop shows
   notifications on the lock screen, and tell the user if it shows them.
8. **macOS and Windows.** No SSH agent notifications yet (see the build note above). Check that an approval request still
   brings the window forward and shows the dialog, and note how it behaves when another app is in front (focus-stealing rules);
   that is the evidence the follow-up (native notifications in the runners) needs.
9. (reserved)
10. **Entry editor.** Open an entry with an SSH key. Open Advanced: the "Allow other signing requests" warning shows. Turn it on,
    save, and check a `KeeVault.SshAgent` custom data entry with `"allowOther":true`. Check the destination constraints list shows
    fingerprints and "(CA)" for CA entries, and that the note about KeePassXC still shows.

## P0(b): pipes from an installed MSIX

Plan question 2 and the `LOCAL\` risk. Needs Windows 10 or 11 with developer mode. `tool/build_desktop.sh windows <stage>`
writes an **unsigned** MSIX, and Windows does not install an unsigned package, so the steps sign a copy.

1. **Build.** `tool/build_desktop.sh windows dev`. Expect the zip and `build/kee-vault-dev.msix`. Do not sign the build output in place.
2. **Test-sign a copy.** Make a self-signed code-signing certificate whose subject equals the `Publisher` in the package
   manifest. Install it in the local machine's Trusted People store. Then
   `signtool sign /fd SHA256 /a /f test.pfx /p <password> <copy>.msix`.
3. **Install.** `Add-AppxPackage <copy>.msix`. Start Kee Vault from the Start menu (the packaged app), unlock a test vault
   with one key, and turn the SSH agent on. Leave the Pageant settings off.
4. **Pipe names from the package.** In PowerShell:
   `[System.IO.Directory]::GetFiles('\\.\pipe\') | Select-String 'keevault|openssh|pageant'`.
   Expected: `keevault.<user>.ssh-agent.dev` is listed while the package runs.
5. **Private pipe from an unpackaged client.** `$env:SSH_AUTH_SOCK='\\.\pipe\keevault.<user>.ssh-agent.dev'` then
   `ssh-add -l` with an unpackaged `ssh-add.exe` (Git for Windows or System32). Expected: the vault key is listed.
6. **OpenSSH pipe.** With the `ssh-agent` service disabled and stopped (3A step 4), restart Kee Vault from the package.
   `C:\Windows\System32\OpenSSH\ssh-add.exe -l` with `SSH_AUTH_SOCK` unset. Expected: the vault key is listed.
7. **Pageant pipe.** With the Pageant pipe setting on (see 3B), `plink.exe -agent user@host` from unpackaged PuTTY.
   Expected: the login succeeds with the vault key.
8. **If a pipe is missing or refused.** The settings show `failed:<win32 error>` for that pipe. Note the error code (5 is
   access denied, which points at the App Container rules). Record the MSIX identity name and the Windows build. The plan
   says the Microsoft docs disagree about `LOCAL\`, so this decides whether fixed pipe names work in an MSIX.

| Check | Result (date, Windows build, MSIX identity) |
|---|---|
| Pipe name listed from the package (step 4) | |
| Private pipe, unpackaged `ssh-add` (step 5) | |
| OpenSSH pipe with the service disabled (step 6) | |
| Pageant pipe, unpackaged `plink` (step 7) | |

## P0(c): interop with other clients

Plan question 3 and the interop risk: do KeeAgent, KeePassXC and Strongbox read Kee Vault's UTF-16LE `KeeAgent.settings`,
and do they keep `KeeVault.SshAgent` entry custom data when they edit an entry. Kee Vault 1 must keep both attachments and
the custom data. Never run these steps on the only copy of a real vault.

**Setup, once (Kee Vault, dev stage):**

1. Create `interop.kdbx` with three entries, all with keys from `ssh-keygen` used for this test only:
   - "Interop Ed25519": `ssh-keygen -t ed25519 -N ''` (file `id_ed25519` and `.pub`), attached in the entry's SSH key
     section (2E), with "use this key with the agent" on, Kee Vault policy "use: both" and "allow other signing
     requests" on, so `KeeVault.SshAgent` contains `"allowOther":true`.
   - "Interop ECDSA": `ssh-keygen -t ecdsa -b 256 -N 'correct horse'`. The entry password is `correct horse`.
   - "Interop RSA": `ssh-keygen -t rsa -b 3072 -N ''`.
2. Check each fingerprint Kee Vault shows against `ssh-keygen -lf <file>.pub`. They must match.
3. Keep `interop.kdbx` as the baseline. Each client opens a copy of it.

**Procedure, for each client (KeeAgent 0.13.8, KeePassXC 2.7.x, KeePassXC 2.8.0, Strongbox):**

- **A. Read.** Open a copy of the baseline in the client. Expected: the three keys are shown, with the fingerprints from
  setup. Record whether the client shows the keys and whether the fingerprints match.
- **B. Use.** Add the Ed25519 key to the client's agent (KeeAgent: its entry key option; KeePassXC: the SSH Agent tab of the
  entry, with its agent enabled; Strongbox: if it has no agent, record "not supported"). Run `ssh-add -l` against that
  agent's socket or pipe, then `ssh -i <key> user@<test host>` through it. Expected: the key is listed and the login works.
  For ECDSA, record what the client asks for (the entry's password field is the passphrase).
- **C. Edit.** In the client, change the entry's title and its password, save, close the client. Keep this copy as
  `after-<client>.kdbx`.
- **D. Check in Kee Vault.** Open `after-<client>.kdbx` in Kee Vault (dev, SSH agent on). Expected: all three keys load with the
  setup fingerprints; the SSH key section still shows "allow other signing requests" on (so `KeeVault.SshAgent` survived);
  the title and password changes are present.
- **E. Encoding.** Export the `KeeAgent.settings` attachment from the client's own attachment UI, then `xxd -l 16 KeeAgent.settings`.
  Expected for a client that writes UTF-16LE: `3c 00` (`<` then NUL) with no `ff fe` BOM (KeeAgent) or with one (if it
  writes a BOM). Record which bytes it wrote. A UTF-8 writer shows `3c` then a non-NUL byte.

Client notes:

- **KeeAgent 0.13.8** (KeePass 2.x plugin, Windows only). Its agent is Pageant or the OpenSSH pipe, as its settings choose.
- **KeePassXC 2.7.x.** Plan risk: unknown XML elements are dropped on save. Check that `KeeAgent.settings` keeps the elements
  Kee Vault wrote, and whether step D's `KeeVault.SshAgent` survives.
- **KeePassXC 2.8.0.** Writes UTF-8 `KeeAgent.settings` (plan D2). Expected: Kee Vault reads it, and does not rewrite it on
  open. Check step E's bytes.
- **Strongbox.** Test on iOS or macOS with a copy of the baseline. Record whether it lists KeeAgent keys at all; steps B
  and E may not apply.

| Client and version | A read | A fingerprints | B use | D `KeeVault.SshAgent` kept | E encoding written | Notes |
|---|---|---|---|---|---|---|
| KeeAgent 0.13.8 | | | | | | |
| KeePassXC 2.7.x | | | | | | |
| KeePassXC 2.8.0 | | | | | | |
| Strongbox (version) | | | | | | |

### Kee Vault 1 keeps both attachments and entry custom data

Needs a Kee Vault 1 install that can open and save a vault.

1. Copy `interop.kdbx` to `kv1-test.kdbx`. Open it in Kee Vault 1, change an entry's title, save, close.
2. Open `kv1-test.kdbx` in Kee Vault 2 (dev). Expected: the three entries keep their key attachments (`id_*`, `.pub`,
   `KeeAgent.settings`), the keys load with the setup fingerprints, and the "allow other signing requests" policy is still on.
3. KDBX 3.1 (plan question 3: entry custom data may be unavailable). If a KDBX 3.1 test vault is available (made with a
   KDBX 3.1 writer such as KeePass 1.x, or an old test file), open it in Kee Vault 2 with a key entry. Expected: the keys load, and the policy
   either applies or is shown as unavailable, with no crash. Record which.

| Check | Result |
|---|---|
| Attachments kept after a Kee Vault 1 save (step 2) | |
| `KeeVault.SshAgent` kept after a Kee Vault 1 save (step 2) | |
| KDBX 3.1 vault: keys load and policy behaviour (step 3) | |

## 2D and 2E: settings, approval dialog, unlock banner, entry editor

Widget tests cover the logic (`test/ssh_agent/ui/`). What is still unchecked is what each screen looks like and behaves
like on a real desktop, and the mobile and web layout. Run on Linux first; then Windows and macOS.

1. **Settings group** (desktop only). Turn the SSH agent on. Expected: the status line says running and shows the socket
   path. Copy each of the three snippets (`Host *` with `IdentityAgent "<path>"`, a per-host block, `export SSH_AUTH_SOCK=...`)
   into a terminal and run `ssh-add -l`. Expected: the vault keys are listed.
2. **Approval dialog.** Set the approval mode to "Ask every time". From a terminal run
   `ssh-keygen -Y sign -n git -f <key> <file>`. Expected: the dialog shows the title, group path, fingerprint, the program
   (path and pid, or "unknown program" or "unverified"), the user and the SSHSIG namespace `git`. Deny is the focused
   default. Escape denies (the command fails with an agent refusal). Repeat with "Allow once" (the next request asks
   again) and "Allow (remember until lock)" (the next request does not ask; locking the vault makes it ask again).
3. **Abandoned request.** Start a request, lock the vault before answering. Expected: the dialog closes and the client gets
   a failure.
4. **Unlock banner.** Lock the vault, then run a login with `ssh -i <key>`. Expected: the banner offers to unlock. Unlock
   within 60 s and the login continues. Without an unlock the client fails after 60 s and does not hang.
5. **Entry editor SSH section** (2E). Attach a key file to an entry and choose it as the key. Expected: type, fingerprint
   and comment are shown. An encrypted key with no passphrase shows "needs passphrase: uses this entry's password". With a
   wrong password it shows "wrong passphrase". Export the `KeeAgent.settings` attachment, edit an unrelated field, save,
   export again: `cmp` shows the two files are identical.
6. **Vault settings rows.** The two synced SSH settings in the vault settings form save, and reopen with the same values.
7. **Mobile and web.** On an Android or iOS phone, and on the web build, an entry with an SSH key shows the SSH key section
   without agent switches, and Settings has no SSH agent group. (5E, the mobile and web key management, is still in
   progress: check this once it lands.)

| Check | Linux | Windows | macOS | Phone or web |
|---|---|---|---|---|
| 1 settings group and snippets | | | | |
| 2 approval dialog buttons and Escape | | | | |
| 3 abandoned request closes the dialog | | | | |
| 4 unlock banner and 60 s limit | | | | |
| 5 entry editor, settings bytes unchanged | | | | |
| 6 vault settings rows | | | | |
| 7 mobile and web layout | | | | |

## 4B: Peer identity on macOS and Windows

Needs macOS and Windows. Linux reads the pid and start time from `/proc` and is covered by the tests. Peer identity is the
executable, pid and start time of the client process, which the approval uses for the program name and for "remember".

Facts from the code: on macOS the peer is read with `LOCAL_PEERPID` (pid), `LOCAL_PEERCRED` (uid), `proc_pidpath`
(executable) and `proc_pidinfo` (start time) (`lib/ssh_agent/transport/peer_info_io.dart`, `libc_ffi.dart`). It does **not**
use the audit token: the 4B brief named `LOCAL_PEERTOKEN`, and the code does not read it (see the deviation note below).
On Windows the peer is the client's process handle, taken at connect (`connected` in `windows_channel.dart`).

1. **macOS, program name.** From Terminal, `ssh -i <key> user@<test host>` with "Ask every time". Expected: the prompt names
   `ssh` with its path and pid. It does not say "unknown program".
2. **macOS, another program.** `ssh-keygen -Y sign -n git -f <key> <file>`. Expected: the prompt names `ssh-keygen`.
3. **Remember is per program.** Choose "Allow (remember until lock)" for `ssh`. Then sign with `ssh-keygen`. Expected: a new
   prompt (the approval is not reused for another program).
4. **Remember is per process.** Run `ssh` again after step 3. Expected: a new prompt, because the pid and start time are new.
5. **Windows.** Repeat 1 to 4 with `ssh.exe` through the private pipe, and `plink.exe` through the Pageant pipe (3B.2).
   Expected: the prompt names each executable. Through the Pageant window (3B.3) the program is "unverified".

| Check | macOS | Windows |
|---|---|---|
| 1 program name for `ssh` | | |
| 2 program name for `ssh-keygen` | | |
| 3 remember is not shared between programs | | |
| 4 remember is not shared between processes | | |
| 5 Windows executables named (ssh.exe, plink.exe) | n/a | |

## macOS: sandboxed socket, home path, path length, peer identity

Plan questions 1 and 8. Needs a Mac (the CI build is Apple Silicon; check an Intel Mac too if one is available).
Everything here is UNVERIFIED: written on Linux.

Facts from the code (`lib/ssh_agent/transport/socket_paths.dart`): the socket is `<HOME>/.keevault<suffix>/agent.sock`.
In the App Sandbox `HOME` is the app container (`~/Library/Containers/<bundle id>/Data`). The path is limited to 103 bytes
(`sun_path` is 104 including the NUL). The settings show `displayPath`, which replaces the real home (`getpwuid`) with `~`.

1. **Sandbox.** `tool/build_desktop.sh macos dev`, then `codesign -d --entitlements :- "<app>"`. Expected:
   `com.apple.security.app-sandbox` is true. Check `macos/Runner/DebugProfile.entitlements` and `Release.entitlements`
   both have it.
2. **Path shown and reachable.** Turn the SSH agent on. Expected: the status is running. Record the path the settings show.
   Then run `SSH_AUTH_SOCK=<shown path> ssh-add -l` from Terminal (unsandboxed). Expected: the vault keys are listed.
   Expected display: the container `HOME` is `/Users/<you>/Library/Containers/<bundle id>/Data`, which is under the real
   home (`getpwuid`), so `sshAgentDisplayPath` shows `~/Library/Containers/<bundle id>/Data/.keevault<suffix>/agent.sock`.
   That is the path an unsandboxed `ssh` uses (Bitwarden and Strongbox rely on the same). Record it if the shown path does
   not work from Terminal.
3. **Long path.** With a long account short name, or a long stage suffix, check the length:
   `printf '%s' "<container path>/.keevault<suffix>/agent.sock" | wc -c` must be 103 or less. Above that, expected: the
   status reports the path as too long, the agent does not start, and the app does not crash. Use the socket path setting
   (`sshAgentSocketPath`) to point at a shorter path; if the setting has no UI yet, edit it in a debug build.
4. **Peer identity, unsandboxed client.** `ssh -i <key> user@<host>` from Terminal with "Ask every time". Expected: the
   prompt names `ssh` with its pid (from `LOCAL_PEERPID`) and path (`proc_pidpath`).
5. **Peer identity, sandbox limits.** If the sandboxed app cannot read the client's path or start time (`proc_pidinfo`),
   expected: the prompt says "unknown program" and "remember" is not stored for it (`ApprovalCache.remember` refuses an
   unknown peer). Record which fields were readable.
6. **Quit.** Quit with the menu (after save and lock). Expected: the socket file is removed.

| Check | Apple Silicon | Intel |
|---|---|---|
| 1 sandbox entitlement present | | |
| 2 path shown; `ssh-add -l` with it works | | |
| 3 long path reported, no crash | | |
| 4 unsandboxed client named by pid and path | | |
| 5 fields readable from the sandbox | | |
| 6 socket removed on quit | | |

**Deviation to resolve:** the 4B brief asked for the audit token (`LOCAL_PEERTOKEN`) on macOS. The code uses the pid and
start time (above), which is what 4B's identity string needs. Decide whether the audit token is still wanted, and close
this in the stage 4E review.

## Flatpak: socket path and PID visibility

Plan question 1 (Flatpak). Needs Linux with `flatpak` and `flatpak-builder`, and the runtime. The Flatpak build has not been
run (CI's Flatpak job is `continue-on-error`).

Facts from the code: the socket is `$HOME/.var/app/<app id>/data/ssh-agent.sock`, the same path inside and outside the
sandbox (`socket_paths.dart`). The app id is `flatpak/app_id.txt` plus the stage suffix.

1. **Build.** `tool/build_desktop.sh linux beta`, then `dart run tool/flatpak/generate.dart`, then `flatpak-builder` on the
   manifest for the stage in `flatpak/beta/` (or `flatpak/dev/`).
2. **Socket path.** `flatpak run <app id>`, turn the SSH agent on. Expected: the settings show
   `~/.var/app/<app id>/data/ssh-agent.sock`, and `ls -l` on the host shows the socket at that path.
3. **Host client.** From the host, `SSH_AUTH_SOCK=~/.var/app/<app id>/data/ssh-agent.sock ssh-add -l`. Expected: the vault keys
   are listed.
4. **PID visibility.** Approve a request from the host `ssh` and record the program name in the prompt. Expected: a name, or
   "unknown program" when the pid is 0 or not visible. No crash in either case. Remember is not stored for an unknown peer.
5. **Tray.** The 2F checks on GNOME (with the AppIndicator extension, and without it) apply inside the Flatpak. Closing the
   window must hide it with the extension, or minimise without it. If `gdbus` is missing in the runtime, closing minimises
   and the tray is never used: record which.

| Check | Result |
|---|---|
| 2 socket path shown and present on the host | |
| 3 host `ssh-add -l` lists keys | |
| 4 program name in the prompt (or "unknown program") | |

## Argon2 self-test fails in debug builds (pre-existing, not the SSH agent)

Found while testing 2F. The debug build of `libargon2_ffi_plugin.so` from the `argon2_ffi` dependency (the kee-org fork,
`pubspec.yaml`, branch `master`) returns a wrong Argon2id hash that contains Dart heap text. That points to a
use-after-free in the library. The release library passes. The bug is in the dependency, not in the SSH agent. The desktop
startup check is `verifyArgon2` (`lib/kdf/argon2_self_test.dart`, called from `lib/main.dart`). On failure it logs at error
level `Argon2 self-test (type ...) produced <hex>` and the app keeps running.

Steps:

1. **Fresh debug build.** `flutter clean`, then `fvm flutter build linux --debug`, then run the app (dev stage) and read the
   log. Expected if the bug is still there: the error line with the produced hash.
2. **Release build.** `tool/build_desktop.sh linux dev`, run it, read the log. Expected: `Argon2 self-test passed` at debug
   level.
3. **Record** the produced hash from step 1, the expected value from `lib/kdf/argon2_self_test.dart`, the Flutter version
   and the `argon2_ffi` commit (`pubspec.lock`).
4. **Optional.** Build the library with AddressSanitizer and run the self-test to confirm the use-after-free.
5. **Report upstream.** Open an issue on the kee-org `argon2_ffi` fork (and check whether upstream has the same bug). Give
   the two outputs, the build modes and the steps. Do not include any vault content. Until it is fixed, treat KDF results in
   debug builds as suspect and do vault work on release builds.

| Check | Result |
|---|---|
| 1 debug build, self-test log line | |
| 2 release build, `passed` | |
| 4 sanitizer result | |
| 5 upstream issue link | |
