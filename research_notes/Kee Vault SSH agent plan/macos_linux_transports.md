# SSH agent Unix socket transports for Kee Vault 2 on macOS and Linux (socket placement, discovery, coexistence, sandboxing, peer checks, lifecycle)

Research date: 4 December 2026. About 16 tool calls. Primary sources were product docs (Bitwarden, 1Password, Strongbox, KeePassXC), Flatpak docs, the Dart SDK tests and API docs, and the Arch wiki and GNOME trackers. I could not reach the Bitwarden `desktop_native` Rust source or Bitwarden's contributor deep dive: the raw GitHub paths and the contributing site returned 404, and `gh api` returned nothing in this sandbox. Implementation details of Bitwarden's peer checks are therefore **not verified**. Items marked "background knowledge" in Inferences come from general OS knowledge and were not checked against a source this session. Verify them before implementing.

## Q1. Dart: Unix domain socket server, path limits, permissions, stale sockets, peer credentials

### Takeaway
`dart:io` can serve an SSH agent socket directly: `ServerSocket.bind(InternetAddress(path, type: InternetAddressType.unix), 0)` has been supported since Dart 2.8 on Linux, macOS and Android. `bind` fails if a file already exists at the path, so the app must remove stale sockets itself. Dart has no mode or umask parameter, so permissions need a 0700 directory and/or a chmod (FFI or `chmod`). Peer credentials can probably be read without FFI through `Socket.getRawOption(RawSocketOption(level, option, buffer))`, which is a raw `getsockopt`, but that use is not verified.

### Cited Findings
- `InternetAddressType.unix` is annotated `@Since("2.8")`. The SDK source says Unix domain sockets are "available only on Linux, MacOS and Android". Usage is `InternetAddress('/path/sock', type: InternetAddressType.unix)` passed to `ServerSocket.bind(address, 0)`, and the port is 0 ("Unix domain socket does not have a valid port number"). — [Dart API: InternetAddressType.unix](https://api.dart.dev/stable/2.9.0/dart-io/InternetAddressType/unix-constant.html); [Dart SDK unix_socket_test.dart](https://dart.googlesource.com/sdk.git/+/b691657a10bb52fee1b8dc909b4396b7b0b608c0/tests/standalone/io/unix_socket_test.dart)
- In the current SDK test (`main` branch), `testExistingFile` expects `bind()` to throw `SocketException` when a file already exists at the path. Its comment says the file "will be cleaned up and bind() should be able to bind", which contradicts the assertion, so the assertion is the behaviour to rely on. — [unix_socket_test.dart (main)](https://dart.googlesource.com/sdk/+/refs/heads/main/tests/standalone/io/unix_socket_test.dart)
- The same test file covers `shared: true` binds of one path, abstract-namespace addresses (leading `@`, Linux and Android only), `FileSystemEntityType.unixDomainSock` from `stat`, and manual `file.delete()` of the socket file. It does **not** assert that `ServerSocket.close()` removes the socket file, and it has no test of path length or file mode. — [unix_socket_test.dart (main)](https://dart.googlesource.com/sdk/+/refs/heads/main/tests/standalone/io/unix_socket_test.dart)
- `testSetSockOpt` loops over raw option numbers 0 to 4 at several levels and accepts either success or an "Operation not supported" / "Protocol not available" error. So the raw option API passes arbitrary level and option numbers to the OS. — [unix_socket_test.dart (main)](https://dart.googlesource.com/sdk/+/refs/heads/main/tests/standalone/io/unix_socket_test.dart)
- `RawSocketOption(int level, int option, Uint8List value)`: "values go to the platform's setsockopt and getsockopt". `value` is "the raw data to set, or the array to write the current option value into". It is used with `RawSocket.getRawOption` / `setRawOption`, and there is a `levelSocket` (`SOL_SOCKET`) constant. — [Dart API: RawSocketOption](https://api.dart.dev/dart-io/RawSocketOption-class.html)
- Bitwarden's flatpak socket sits in the app's data directory with a fixed file name (`.bitwarden-ssh-agent.sock`). Its troubleshooting entry reads `Error connecting to agent: Connection refused` as "the agent is not running", which is what a client sees when a socket file is left behind with no listener. — [Bitwarden SSH agent help](https://bitwarden.com/help/ssh-agent/)
- A third-party Rust Bitwarden agent (`bwx-cli`) reads the peer uid with `SO_PEERCRED` on Linux and logs the peer pid "best effort". This shows the pattern but is not Bitwarden's own code. — [bwx-cli sock.rs (docs.rs)](https://docs.rs/crate/bwx-cli/2.1.0/source/src/bin/bwx-agent/sock.rs)

### Inferences
- **Path length (background knowledge, verify):** `sun_path` holds 108 bytes on Linux and 104 on macOS, including the NUL. Dart passes the path into `sockaddr_un`, and an over-long path fails at bind/connect or is rejected. KV2 should check `utf8.encode(path).length < 104` (macOS) / `< 108` (Linux) before binding and show a clear error. On macOS a sandboxed container path is roughly `/Users/<user>/Library/Containers/com.keevault.keevault<suffix>/Data/<file>`, about 70 characters plus the user name and suffix. That fits for normal user names, but use a short file name such as `ssh-agent.sock`, or `agent.sock` inside a subdirectory. A Group Container path (`/Users/<u>/Library/Group Containers/<TEAMID>.<group>/agent.sock`) is about the same length.
- **Permissions:** Dart has no `umask`, and `Directory.create` takes no mode. Recommended pattern: create a dedicated directory, chmod it to 0700 before binding (FFI `chmod`/`mkdir` from libc, or `Process.run('chmod', ['700', dir])`), bind inside it, then chmod the socket to 0600. On Linux, connecting needs write permission on the socket file, so the 0700 directory is the real guard. Per Linux unix(7) (background knowledge), some BSD-derived systems ignore socket file permissions, which is another reason to rely on the directory mode. A peer uid check (below) is a defence in depth that does not depend on file modes.
- **Stale socket cleanup:** before `bind`, if the path exists and `FileStat.type == unixDomainSock`, try `Socket.connect` to it. On "connection refused" it is stale, so delete it and bind. If the connect succeeds, another KV2 instance (or another agent) owns it, so do not delete it: report the conflict. Never delete a path that is not a socket. On a clean shutdown, `close()` the server and delete the file explicitly, because the SDK tests do not show that `close()` unlinks it. KV2 already enforces single instance on desktop (see `tool/e2e_linux`), which keeps the race small.
- **Peer credentials without FFI (likely; must be tested):** Dart's `Socket.getRawOption` is a thin `getsockopt`, so:
  - Linux: `getRawOption(RawSocketOption(SOL_SOCKET=1, SO_PEERCRED=17, Uint8List(12)))` returns `struct ucred {pid_t pid; uid_t uid; gid_t gid;}` as three little-endian int32. `SO_PEERCRED` is 17 on x86-64 and arm64, but differs on some architectures (background knowledge).
  - macOS: level `SOL_LOCAL = 0`. `LOCAL_PEERCRED = 0x001` returns `struct xucred` (version, uid, ngroups, groups[16]). `LOCAL_PEERPID = 0x002` returns `pid_t`. `LOCAL_PEERTOKEN = 0x006` returns an `audit_token_t`, which is safer than a pid because pids are reused, and can be passed to `SecCodeCopyGuestWithAttributes` in the Swift runner to read the peer's code signature (background knowledge).
  - If Dart rejects level 0 or these options, fall back to FFI. That needs the socket's fd, which `dart:io` does not expose, so the fallback would be a native listener in the runner (Swift / C) that hands connections to Dart over a platform channel or FFI callback. That is much more work, so test the `getRawOption` route first.
- **Process identification for prompts:** from the pid, Linux can read `/proc/<pid>/exe`, `/proc/<pid>/cmdline` and walk `PPid` to name the terminal, IDE or git GUI. macOS can use `proc_pidpath` / `NSRunningApplication(processIdentifier:)` via the Swift runner, walking the parent chain because the direct peer is usually `ssh` or `git`. Treat the name only as information for the user, never as a security boundary: any same-uid process can forge argv. The uid check (peer uid == own uid) is the real check.

### Gaps
- Not verified in this session: whether `Socket.getRawOption` accepts macOS `SOL_LOCAL` (0) and `LOCAL_PEERPID` / `LOCAL_PEERTOKEN`, and whether the Linux `SO_PEERCRED` buffer is filled correctly. Write a small test on each OS.
- Whether `ServerSocket.close()` unlinks the socket file on Linux or macOS. No source found; assume not.
- The exact error Dart raises for an over-long `sun_path`. Not found.

## Q2. Discovery by SSH clients: SSH_AUTH_SOCK vs IdentityAgent; desktop agents already owning SSH_AUTH_SOCK; multiplexers

### Takeaway
Every comparable product publishes a fixed, per-user socket path and asks the user to point clients at it, using `IdentityAgent <path>` under `Host *` in `~/.ssh/config` and/or `export SSH_AUTH_SOCK=<path>` in the shell rc. A GUI app cannot change the environment of shells that are already running. `IdentityAgent` is the most robust option because every OpenSSH invocation (terminal, IDE, git GUI) reads it, whatever environment it inherited. The desktop session usually already owns `SSH_AUTH_SOCK`: on macOS the launchd ssh-agent, on GNOME 46+ `gcr-ssh-agent` at `$XDG_RUNTIME_DIR/gcr/ssh` (gnome-keyring's agent before that). So KV2 should not try to replace it automatically. Multiplexers exist as optional third-party tools.

### Cited Findings
- **1Password:** socket on macOS at `~/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock`, on Linux at `~/.1password/agent.sock`. Recommended config is `Host *` + `IdentityAgent "~/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock"` (quoted because of the space), or Linux `IdentityAgent ~/.1password/agent.sock`. The alternative is `export SSH_AUTH_SOCK=...` in the shell. Optional macOS symlink: `mkdir -p ~/.1password && ln -s ~/Library/Group\ Containers/2BUA8C4S2C.com.1password/t/agent.sock ~/.1password/agent.sock`. — [1Password SSH get started](https://www.1password.dev/ssh/get-started/)
- A 1Password community post reports that the symlinked path did not work for one user while the absolute path did (anecdote). — search result listing [1Password community: ssh agent not working from ssh config in macOS](https://www.1password.community/discussions/developers/ssh-agent-not-working-from--sshconfig-in-macos/169139)
- **Bitwarden:** documents only `export SSH_AUTH_SOCK=<path>` in `~/.zshrc` / `~/.bashrc`, plus, for the macOS .dmg, `launchctl setenv "SSH_AUTH_SOCKET" "/Users/<user>/.bitwarden-ssh-agent.sock"` (the docs spell it `SSH_AUTH_SOCKET`, which looks like a docs typo) and "you may need to restart the terminal". Test with `ssh-add -L`. — [Bitwarden SSH agent help](https://bitwarden.com/help/ssh-agent/)
- **Strongbox (macOS only, Pro, KeePass 2.x databases):** socket in a Group Container, `~/Library/Group Containers/group.strongbox.mac.mcguill/agent.sock`. Docs suggest symlinking it to `~/.strongbox/agent.sock` and using `Host *` / `IdentityAgent ~/.strongbox/agent.sock`, or scoping it to individual hosts. — [Strongbox: Use Strongbox as your SSH agent](https://strongbox.reamaze.com/kb/ssh-agent/ssh-agent)
- **Secretive:** relies on `SSH_AUTH_SOCK` being respected. `git` and `ssh` respect it natively. Third-party GUI apps "may require some configuration", documented in the community `secretive-config-instructions` repo. Since 2.2, each key's public key file path can be named in `~/.ssh/config` to choose a specific key. — [Secretive FAQ](https://raw.githubusercontent.com/maxgoedjen/secretive/main/FAQ.md)
- **GNOME:** from gnome-keyring 1:46 the SSH component is disabled by default and moved to `/usr/lib/gcr-ssh-agent` (gcr-4). Enabling the `gcr-ssh-agent.socket` user unit creates `$XDG_RUNTIME_DIR/gcr/ssh`. The old gnome-keyring path was `/run/user/UID/keyring/ssh`. — [Arch wiki: GNOME/Keyring](https://wiki.archlinux.org/title/GNOME_Keyring)
- gcr-ssh-agent "lacks support for properly setting SSH_AUTH_SOCK in user session" ([gcr issue #55](https://gitlab.gnome.org/GNOME/gcr/-/issues/55)). GNOME OS reported "SSH_AUTH_SOCK is not set anymore" after switching to gcr's agent ([gnome-build-meta #770](https://gitlab.gnome.org/GNOME/gnome-build-meta/-/issues/770)). Distros work around it with an `ExecStartPost` running `systemctl --user set-environment` ([Arch gcr-4 packaging issue #2](https://gitlab.archlinux.org/archlinux/packaging/packages/gcr-4/-/issues/2)). Ubuntu 24.04 (noble) had a bug titled "Multiple conflicting SSH agents and SSH_AUTH_SOCK not set after upgrade to noble" ([Launchpad #2061288](https://bugs.launchpad.net/bugs/2061288)).
- **KeePassXC (Linux):** "the agent must start with the desktop session so its environment variables reach desktop processes". Login-shell startup hacks are "not a supported configuration". — [KeePassXC SSHAgent.adoc](https://raw.githubusercontent.com/keepassxreboot/keepassxc/develop/docs/topics/SSHAgent.adoc)
- **macOS** ships OpenSSH with "automatic agent startup when it is first used". — [KeePassXC SSHAgent.adoc](https://raw.githubusercontent.com/keepassxreboot/keepassxc/develop/docs/topics/SSHAgent.adoc)
- **Multiplexers:** `ssh-agent-mux` (Rust, overhacked/ssh-agent-mux, crate 0.1.x) combines keys from upstream agent sockets, given as absolute paths in a TOML config, into one socket. Its default is `~/.ssh/ssh-agent-mux.sock`, it can run as a systemd or macOS background service, and if the same key is in several agents the first listed wins. Others: everpeace/ssh-agent-multiplexer (Go), msantos/ssh-agent-mux (Go), jnoxon/ssh-agent-utils/mux (Go library). — [ssh-agent-mux on lib.rs](https://lib.rs/crates/ssh-agent-mux); [docs.rs README](https://docs.rs/crate/ssh-agent-mux/0.1.4/source/README.md); [everpeace/ssh-agent-multiplexer](https://beta.pkg.go.dev/github.com/everpeace/ssh-agent-multiplexer); [msantos/ssh-agent-mux](https://awesome.ecosyste.ms/projects/github.com%2Fmsantos%2Fssh-agent-mux)

### Inferences
- **What KV2 should recommend:**
  1. In the agent settings screen, show the socket path with copy buttons for a ready-made `~/.ssh/config` snippet (`Host *` + `IdentityAgent "<path>"`, quoted when it contains spaces) and for a shell `export` line (bash/zsh plus fish's `set -x`).
  2. Suggest per-host `IdentityAgent` for users who want to keep their existing agent for other hosts. This is the cleanest coexistence story and needs no multiplexer.
  3. Do **not** silently edit `~/.ssh/config` or shell rc files. Doing it after an explicit confirmation is possible on non-sandboxed builds only.
- **Stable path under `$HOME`:** a fixed path under the user's home (like 1Password's `~/.1password/agent.sock` and Bitwarden's `~/.bitwarden-ssh-agent.sock`) stays the same across reboots, so it can go in `~/.ssh/config`. A path under `$XDG_RUNTIME_DIR` (`/run/user/<uid>/...`) is also stable in practice, but `~` cannot express it in ssh_config. OpenSSH does expand `%d`, `%u`, `${ENV}` in `IdentityAgent` (background knowledge from ssh_config(5); verify), so `IdentityAgent ${XDG_RUNTIME_DIR}/keevault/ssh-agent.sock` would work. For non-sandboxed Linux builds, a 0700 `~/.keevault/` or `~/.local/share/keevault/` directory is the simplest choice. Keep stage separation (dev/beta/prod) in the path, for example by using the `KEEVAULT_ID_SUFFIX`.
- **Setting the environment for GUI apps (inference, unverified details):** on macOS, `launchctl setenv SSH_AUTH_SOCK <path>` affects apps launched afterwards but does not survive a reboot. The usual persistent form is a user LaunchAgent plist that runs `launchctl setenv` at login (Secretive's community config repo documents app-specific steps). On systemd Linux, `systemctl --user set-environment SSH_AUTH_SOCK=<path>` or `~/.config/environment.d/*.conf` changes the variable for units and apps started afterwards (this is the same mechanism the gcr workaround uses). Both override the desktop's own agent for everything, so KV2 should present them only as explicit, reversible opt-ins.
- **IDEs and git GUIs:** VS Code Remote-SSH and most git GUIs invoke the system OpenSSH, so `IdentityAgent` in `~/.ssh/config` covers them. Tools with their own SSH stack (some JetBrains configurations, libssh2/libgit2-based GUIs) honour only `SSH_AUTH_SOCK` from their own launch environment, so macOS users would need `launchctl setenv` or the app's own setting. 1Password keeps a per-app compatibility page (www.1password.dev/ssh/agent/compatibility) that KV2 could model its own on. I did not fetch it.
- **KDE (background knowledge, verify):** `ksshaskpass` is only an askpass helper, not an agent. Plasma sessions typically get `ssh-agent` from the distro (Xsession or a systemd user `ssh-agent.service`).

### Gaps
- VS Code, JetBrains, Tower, Fork and GitHub Desktop behaviour was not checked against primary docs this session. The 1Password compatibility page and Secretive's `secretive-config-instructions` app list would have it; the README fetch returned only the title.
- The exact `IdentityAgent` token and environment-variable expansion rules in ssh_config(5) were not fetched this session.
- No source found on Bitwarden's `BITWARDEN_SSH_AUTH_SOCK` variable beyond a third-party tool that honours it ([bwsshd](https://pkg.go.dev/github.com/Dxsk/bwsshd@v0.1.0)).
- No maintained, widely packaged multiplexer could be identified. The Rust crate is at 0.1.x.

## Q3. macOS App Sandbox, Mac App Store, notarised direct download, helper vs in-app server

### Takeaway
A sandboxed app can serve a socket that unsandboxed `ssh` connects to, if the socket sits in the app's own container (`~/Library/Containers/<bundle-id>/Data/...`) or in an app group container (`~/Library/Group Containers/<group-id>/...`). Bitwarden's Mac App Store build, Strongbox (sold through the Mac App Store) and Secretive's sandboxed SecretAgent helper all do this, and 1Password also uses a Group Container. In KV2's macOS distribution, the socket path differs between a sandboxed and a non-sandboxed build, exactly as Bitwarden documents. An in-app server is enough if the app keeps running (menu bar mode). A separate login-item helper is needed only for "socket always present, prompt to unlock" behaviour after the main app has quit.

### Cited Findings
- Bitwarden documents different socket paths for its two macOS builds: the App Store build at `/Users/<user>/Library/Containers/com.bitwarden.desktop/Data/.bitwarden-ssh-agent.sock` (inside the sandbox container) and the .dmg build at `/Users/<user>/.bitwarden-ssh-agent.sock`. — [Bitwarden SSH agent help](https://bitwarden.com/help/ssh-agent/)
- 1Password's macOS socket is in an app group container: `~/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock`. — [1Password SSH get started](https://www.1password.dev/ssh/get-started/)
- Strongbox's socket is in `~/Library/Group Containers/group.strongbox.mac.mcguill/agent.sock`. — [Strongbox SSH agent](https://strongbox.reamaze.com/kb/ssh-agent/ssh-agent)
- Secretive's agent is a separate `SecretAgent` app with its own container. Uninstalling means deleting `~/Library/Containers/com.maxgoedjen.Secretive.SecretAgent`, and "SecretAgent may continue running until you quit it or reboot". — [Secretive FAQ](https://raw.githubusercontent.com/maxgoedjen/secretive/main/FAQ.md)
- Secretive is distributed by direct download and Homebrew, and builds from 3.0 carry GitHub Artifact Attestation. — [Secretive README](https://github.com/maxgoedjen/secretive)
- 1Password keeps the agent available when the window is closed only if "Keep 1Password in the menu bar" and "Start at login" are enabled. — [1Password SSH get started](https://www.1password.dev/ssh/get-started/)

### Inferences
- **Sandbox mechanics (background knowledge, verify):** a sandboxed process may create files, including sockets, in its container. Processes outside the sandbox (Terminal's `ssh`) are not restricted by KV2's sandbox, so they can `connect()` to it, which matches Bitwarden's MAS path. Inside the sandbox, `NSHomeDirectory()` and Dart's `HOME` resolve to the container, so `~` means different things to KV2 and to the user's shell. KV2 should show the user the absolute host path, built from `getpwuid(getuid())->pw_dir` / the real home, not `HOME`.
- KV2 does not need the `com.apple.security.network.server` entitlement for a Unix socket. That entitlement covers listening on IP sockets, which KV2 already uses for the KeePassRPC loopback WebSocket. Verify against Apple docs, since I did not fetch the App Sandbox entitlement reference.
- **Group container vs app container:** a Group Container (`com.apple.security.application-groups`, team-prefixed id) makes sense if KV2 ever adds a separate helper (login item / XPC service) that serves the socket, because both processes can reach the group container. For an in-app server only, the app container path is enough and needs no new entitlement. The "Group Containers" path contains a space: quote it in ssh_config, escape it in shells, and offer a symlink suggestion (1Password and Strongbox do this).
- **Helper vs in-app:**
  - *In-app (recommended first):* the Dart server runs inside the Flutter app. It requires a "keep running in the menu bar when the window is closed" mode. KV2's current desktop close behaviour (`lib/desktop/window_controller.dart`: close = save + lock + clear clipboard + quit) means the agent disappears on close today, so a menu bar / tray mode is a prerequisite for a usable agent.
  - *Helper (SMAppService login item / LaunchAgent with a launchd-activated socket):* keeps the socket alive when the app is not running and can launch or wake the main app on demand (like 1Password's prompt to unlock). It needs a second signed executable in the bundle, IPC between the two, and a decision about where keys are decrypted. It is much heavier and is not required for v1.
- **Hardened runtime and notarisation:** serving a Unix socket needs no special hardened-runtime exception. Reading the peer's code signature (`SecCode` APIs with the audit token) works from a sandboxed process. I found no source saying either is blocked, so treat this as unverified.

### Gaps
- I did not fetch Apple's App Sandbox design guide or the entitlement reference to confirm, word for word, that socket creation in the container is allowed and that outside processes can connect. The evidence is indirect: Bitwarden's MAS path and Strongbox's MAS-distributed socket.
- Secretive's exact socket file path (the README and FAQ do not state it; the source tree listing failed). It is commonly cited as `~/Library/Containers/com.maxgoedjen.Secretive.SecretAgent/Data/socket.ssh`, which fits the container path in the FAQ but is unverified.
- Whether Strongbox's MAS build and its direct build use the same path: not documented on the page I found.

## Q4. Linux packaging: Flatpak, Snap, deb/AppImage

### Takeaway
A Flatpak app can serve a socket reachable from the host by creating it in its own data directory, `~/.var/app/<app-id>/...`. That directory is writable inside the sandbox and lives at the same path on the host, which is what Bitwarden's Flatpak does. 1Password says its agent does not work in its Flatpak or Snap builds at all. For KV2's Flatpak, use `~/.var/app/com.keevault.keevault/data/ssh-agent.sock` (plus the stage suffix) or `$XDG_RUNTIME_DIR/app/$FLATPAK_ID/`, and expect peer process identification to be weaker because of the separate PID namespace. Snap uses `~/snap/<name>/current/`. deb, AppImage and tarball builds have no restrictions.

### Cited Findings
- Flatpak sandbox: "No access to any host files except the runtime, the app, `~/.var/app/$FLATPAK_ID`", with only the latter two writable. "The app can access only its own directory in `~/.var/app/$FLATPAK_ID`." `--persist=.foo` maps `~/.foo` inside the sandbox to `~/.var/app/$FLATPAK_ID/.foo` on the host. — [Flatpak sandbox permissions](https://docs.flatpak.org/en/latest/sandbox-permissions.html)
- `--filesystem=xdg-run/path` exposes `$XDG_RUNTIME_DIR/path` (`/run/user/$UID/path`). The docs recommend `$XDG_RUNTIME_DIR/app/$FLATPAK_ID` (tmpfs) for temporary files. "The entire /run is not allowed", but subpaths of `/run` other than `/run/flatpak` and `/run/host` can be exposed. `~/.var/app` is excluded even with `--filesystem=home`. — [Flatpak sandbox permissions](https://docs.flatpak.org/en/latest/sandbox-permissions.html)
- `--socket=ssh-auth` gives the app access to the **host's** `$SSH_AUTH_SOCK`, so it is a client permission and not needed for serving. It is the permission a KeePassXC-style "add keys to the existing agent" mode would need. — [Flatpak sandbox permissions](https://docs.flatpak.org/en/latest/sandbox-permissions.html)
- "Giving network access also grants access to all host services listening on abstract Unix sockets." — [Flatpak sandbox permissions](https://docs.flatpak.org/en/latest/sandbox-permissions.html)
- Bitwarden's Flatpak socket path is `/home/<user>/.var/app/com.bitwarden.desktop/data/.bitwarden-ssh-agent.sock`, and its Snap path is `/home/<user>/snap/bitwarden/current/.bitwarden-ssh-agent.sock`. Generic Linux (no distinction between deb and AppImage) uses `/home/<user>/.bitwarden-ssh-agent.sock`. — [Bitwarden SSH agent help](https://bitwarden.com/help/ssh-agent/)
- A Bitwarden community thread reports the Flatpak socket missing for one user ("I do not see the socket"). — [Bitwarden community: flatpak no .bitwarden-ssh-agent.sock](https://community.bitwarden.com/t/on-linux-with-bitwarden-flatpak-no-bitwarden-ssh-agent-sock/83114)
- "The 1Password SSH agent doesn't work with Flatpak or Snap Store installations of 1Password." — [1Password SSH get started](https://www.1password.dev/ssh/get-started/)

### Inferences
- **KV2 Flatpak (app id base `com.keevault.keevault`, per `flatpak/app_id.txt`, provisional):** inside the sandbox `XDG_DATA_HOME` is `~/.var/app/<id>/data`, so binding at `$XDG_DATA_HOME/keevault-ssh-agent.sock` gives a host-visible path with no extra `finish-args`. The host-side absolute path is the same string, because `$HOME` is the same inside and out. Path length: `/home/<user>/.var/app/com.keevault.keevault.beta/data/ssh-agent.sock` is about 60 characters plus the user name, well under 108.
- **Runtime dir alternative (background knowledge, verify):** `$XDG_RUNTIME_DIR/app/$FLATPAK_ID` corresponds on the host to `/run/user/<uid>/app/<id>/`. Users could then put `IdentityAgent /run/user/%i/app/com.keevault.keevault/ssh-agent.sock` (`%i` = uid) in ssh_config. It is a tmpfs, so a stale socket is gone after reboot.
- **Peer verification in Flatpak:** the sandbox has its own PID namespace, and host `/proc/<pid>` is not visible. `SO_PEERCRED` should still give the correct **uid**, but the **pid** of a host `ssh` process is not translatable into the sandbox namespace (the kernel reports 0 when the peer is outside the receiver's namespace; background knowledge). So the approval prompt in the Flatpak build cannot name the requesting program. Design the prompt so it works without a process name ("An SSH client requested key X") and adds the name when available.
- **Snap:** confinement is AppArmor-based. Bitwarden's `~/snap/bitwarden/current/` path shows that the snap's user data directory works. KV2 does not appear to ship a snap (only Flatpak manifests are in the repo), so this is low priority.
- **deb / AppImage / tarball:** no sandbox. Use `$XDG_RUNTIME_DIR/keevault[-stage]/ssh-agent.sock` (0700 directory) or `~/.keevault/ssh-agent.sock`. Peer pid lookup through `/proc` works fully.
- **Client mode (KeePassXC style) under Flatpak:** needs `--socket=ssh-auth` in `finish-args`, and the host agent must exist and be in the session environment. With gcr-ssh-agent the variable is sometimes not set, per the GNOME issues cited in Q2.

### Gaps
- Bitwarden's Flatpak manifest (`finish-args`) and how its agent finds its data directory were not checked.
- `SO_PEERCRED` pid behaviour across PID namespaces is from background knowledge and was not verified this session.

## Q5. Wayland/X11 and approval prompts

### Takeaway
Approval prompts are triggered by another process, so KV2 cannot count on raising its window. On Wayland, compositors generally refuse focus stealing without an xdg-activation token, which the SSH client cannot supply. Use a desktop notification with actions, or a request-attention/urgency hint, plus an always-visible pending-request UI. On macOS, `NSApp.activate` is cooperative from macOS 14. Background knowledge only; not researched this session.

### Cited Findings
- None found this session. The 1Password and Bitwarden docs describe prompts (Touch ID / unlock / "Authorize") but not how they get focus. — [1Password SSH get started](https://www.1password.dev/ssh/get-started/); [Bitwarden SSH agent help](https://bitwarden.com/help/ssh-agent/)

### Inferences
- Use `window_manager` (already a dependency) to show and focus the window, but treat failure as normal on Wayland. Also send a notification ("SSH request from <program>: Approve / Deny") through the desktop notification portal or libnotify. The notification portal is reachable from Flatpak without extra permissions (background knowledge).
- Time out pending requests (for example after 60 s) and answer `SSH_AGENT_FAILURE`, so `ssh` does not hang.

### Gaps
- Not verified: GNOME/KDE focus-stealing prevention rules and the macOS 14+ cooperative activation APIs.

## Q6. How existing products implement agents, and the KeePassXC client-mode alternative

### Takeaway
1Password, Bitwarden, Strongbox and Secretive all serve their **own** socket: they implement the agent protocol and keep private keys in their own process. KeePassXC, and KeeAgent in its client mode, instead **add decrypted keys to the user's existing agent** (`SSH_AUTH_SOCK`) using the agent protocol's add-identity messages, with optional confirm and lifetime constraints, and remove them on lock. KV2 could offer both: "serve own socket" (best control, per-use prompts, works when no agent exists) and "load keys into system agent" (zero client configuration, but keys leave KV2's control).

### Cited Findings
- KeePassXC "works as a client for any agent implementation that is OpenSSH compatible". On Linux and macOS it connects to the agent at `SSH_AUTH_SOCK`, and its settings page shows that value with an option to manually override the detected path. If `SSH_AUTH_SOCK` is empty it cannot connect "unless you provide a static override path to the socket". Keys can autoload on database unlock or be loaded manually from the entry's context menu. — [KeePassXC SSHAgent.adoc](https://raw.githubusercontent.com/keepassxreboot/keepassxc/develop/docs/topics/SSHAgent.adoc)
- KeePassXC says GnuPG's SSH agent is incompatible "because it cannot remove keys", so external tools can't manage key lifetime. GNOME Keyring agents before 3.27.92 "does not support any constraints" for added keys. — [KeePassXC SSHAgent.adoc](https://raw.githubusercontent.com/keepassxreboot/keepassxc/develop/docs/topics/SSHAgent.adoc); see also [Arch wiki: KeePass](https://wiki.archlinux.org/title/KeePass)
- KeePassXC entries have a per-key "remove from agent on lock" option and a "require user confirmation" option. The confirmation is enforced by the agent through `ssh-askpass`, not by KeePassXC. — [KeePassXC SSHAgent.cpp (mirror)](https://gitverse.ru/soldim/keepassxc/content/develop/src/sshagent/SSHAgent.cpp); [Theodo blog on KeePassXC SSH keys](https://cloud.theodo.com/en/blog/ssh-keys-keepassxc)
- The third-party `keepassxc-ssh-agent` proxy (macOS) sits in front as an `IdentityAgent` and triggers a KeePassXC unlock with Touch ID when a key is requested. This shows demand for "socket stays up and prompts to unlock". — [PyPI keepassxc-ssh-agent](https://pypi.org/project/keepassxc-ssh-agent/)
- Bitwarden: on Unix-like systems the agent is a Unix domain socket that clients find through `SSH_AUTH_SOCK`, served by the desktop native (Rust) component. — search-result summary of [Bitwarden contributing docs: SSH agent](https://contributing.bitwarden.com/architecture/deep-dives/ssh/agent) (the page returned 404 when fetched directly, so this is not verified)
- Strongbox: macOS only, Pro feature, KeePass 2.x databases. — [Strongbox SSH agent](https://strongbox.reamaze.com/kb/ssh-agent/ssh-agent)
- Secretive: Secure Enclave or smart card keys, which cannot be exported; Touch ID / Apple Watch gating; notifications on key access. — [Secretive README](https://github.com/maxgoedjen/secretive)

### Inferences
- **Client-mode pros:** no client configuration (it uses whatever agent the session has), so it works with every IDE and GUI. It is fully sandbox-compatible on Flatpak with `--socket=ssh-auth`. A sandboxed macOS app cannot reach the launchd agent socket in `/private/tmp/com.apple.launchd.*` without a temporary-exception entitlement (background knowledge), so on macOS client mode suits the non-sandboxed build only.
- **Client-mode cons:**
  - Decrypted private keys leave KV2 and live in the system agent until removed.
  - Removal on lock is best effort (if KV2 crashes, keys stay until their lifetime constraint expires), so KV2 should always add keys with a lifetime constraint.
  - Per-use confirmation depends on the agent's askpass, not KV2's UI.
  - Some agents (gpg-agent) ignore removal or constraints.
- **Serve-mode pros:** keys never leave KV2, approval prompts can name the program, and listing keys works while locked (Bitwarden caches public keys). **Cons:** users must configure clients.
- For KV2's Dart code the two modes share one agent-protocol codec (message framing, key blobs, sign), so client mode is a small addition once serve mode exists.
- **KeeAgent (KeePass plugin) on Mono/Linux:** it has historically offered both "agent" (own socket) and "client" (add to existing agent) modes. Not verified this session; see Gaps.

### Gaps
- KeeAgent docs (keeagent.readthedocs.io) were not fetched, so its Linux/Mono socket handling and mode details are unverified.
- Bitwarden's Rust implementation details (socket permissions, peer pid / process-name lookup, `BITWARDEN_SSH_AUTH_SOCK` override) could not be fetched (404s).
- 1Password's Linux implementation details (socket creation and permissions, peer verification) are not public in the docs I read.

## Q7. Lifecycle: locked vault, app quit, keeping the socket alive

### Takeaway
The mainstream approach (Bitwarden, 1Password) keeps the socket served whenever the app process runs, even while the vault is locked. List requests are answered from cached public keys, and a sign request prompts the user to unlock and then authorise. When the app quits, the socket stops answering and clients get "Connection refused". 1Password reduces this by staying in the menu bar or tray and starting at login.

### Cited Findings
- Bitwarden, by vault state:
  - Logged out: agent not running.
  - Locked (before initial unlock): running, lists keys, sign prompts to unlock.
  - Locked (after initial unlock): lists keys, sign prompts to unlock and then to authorise.
  - Unlocked: supported.
  
  The setting "Ask for authorization when using SSH agent" controls authorisation prompts, and agent forwarding use triggers an approval prompt. — [Bitwarden SSH agent help](https://bitwarden.com/help/ssh-agent/)
- 1Password: when locked, a key request prompts the user to unlock, authorised by Touch ID, Windows Hello or password. After approval, the same key is used without further prompts "until 1Password locks or quits". — [1Password SSH get started](https://www.1password.dev/ssh/get-started/)
- 1Password needs "Keep 1Password in the menu bar" + "Start at login" (macOS) or "Keep 1Password in the system tray" (Linux) to keep the agent available after the window closes. — [1Password SSH get started](https://www.1password.dev/ssh/get-started/)
- Bitwarden: "Error connecting to agent: Connection refused" means the agent is not running. — [Bitwarden SSH agent help](https://bitwarden.com/help/ssh-agent/)

### Inferences
- **Recommended KV2 v1 behaviour:**
  1. Bind the socket when the feature is enabled and the app starts (sign-in not required if a local vault exists).
  2. While locked, answer `REQUEST_IDENTITIES` from a cached public-key list, an optional privacy setting, or return an empty list. On `SIGN_REQUEST`, bring up the unlock UI (quick unlock where available), then the per-key approval. Fail the request after a timeout.
  3. On lock, drop all decrypted private-key material.
  4. On quit, close and delete the socket.
- **Public-key cache:** caching public keys outside the vault leaks which keys the user holds. Store them in the app's settings only when the user opts in, or keep them in memory only after the first unlock of the session (this is the "after initial unlock" case in Bitwarden's table).
- **KV2 prerequisites:**
  - A tray / menu-bar "keep running when the window is closed" mode, because today closing the window quits the app (`window_controller.dart`). Linux tray support varies (StatusNotifierItem; GNOME needs an extension).
  - An optional "start at login" setting: an SMAppService main-app login item on macOS, XDG autostart `.desktop` on Linux, or the Background portal's `RequestBackground` / autostart for Flatpak (background knowledge, verify).
  - The existing desktop quick-unlock work, so unlock prompts are fast.
- **Keeping the socket alive after the app quits** needs a separate always-running process: a macOS LaunchAgent or SMAppService login item, or a Linux systemd `--user` socket unit (`ListenStream=%t/keevault/ssh-agent.sock`) that launches KV2 on first connection. Flatpak cannot install systemd user units itself. This is a v2 consideration, not needed for parity with Bitwarden and 1Password, both of which also stop serving when fully quit.

### Gaps
- Not verified: whether 1Password's Linux build keeps serving the socket while locked with the window closed but the tray active (the docs imply yes).
- Details of the Flatpak Background portal and autostart were not fetched.
