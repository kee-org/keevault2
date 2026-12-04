# Windows SSH-agent transports for a third-party desktop app (Kee Vault 2, Flutter, C++ runner)

Researched 2026-12-04. Primary sources were read as source code where possible:
- PuTTY 0.85 release tarball (`https://the.earth.li/~sgtatham/putty/latest/putty.tar.gz`)
- PowerShell/openssh-portable HEAD (`contrib/win32`)
- bitwarden/clients HEAD (`apps/desktop/desktop_native/ssh_agent`)
- dlech/SshAgentLib and dlech/KeeAgent HEAD
- dart-lang/sdk `CHANGELOG.md`
- the locally cached `package:win32` 6.4.0

The git.tartarus.org web views are behind Cloudflare and return 403 to automated fetches. The links below point at the canonical paths, but the text was checked in the 0.85 tarball. "Verified" means read in source or official documentation in this session. "Inference" means my own reasoning.

## Which transport does each Windows SSH client use? (summary matrix)

### Takeaway
Windows has no single agent endpoint. Covering every common client takes four or five transports:
1. **The Windows OpenSSH named pipe** (`\\.\pipe\openssh-ssh-agent`). Used by built-in `ssh.exe`, Git configured to use it, VS Code and similar tools, and WSL2 through `ssh.exe` interop or bridges.
2. **Pageant's named pipe** (`\\.\pipe\pageant.<user>.<sha256>`). Used by PuTTY-family clients from 0.75 onward.
3. **Pageant's legacy hidden window with WM_COPYDATA and shared memory.** Used by older or derived PuTTY-code clients, and as the fallback in current PuTTY.
4. **Cygwin/MSYS2 emulated Unix socket files.** Used by Git for Windows' bundled MSYS2 ssh and by Cygwin.
5. **Optionally, a native Windows AF_UNIX socket.** Reachable from WSL1 only.

### Matrix

| Transport | Endpoint | Clients | Implementation from Kee Vault | Conflicts with |
|---|---|---|---|---|
| Win32-OpenSSH pipe | `\\.\pipe\openssh-ssh-agent` (fixed name; `SSH_AUTH_SOCK` or `IdentityAgent` can point `ssh.exe` at another pipe) | Built-in `C:\Windows\System32\OpenSSH\ssh.exe`, `ssh-add.exe`, Win32-OpenSSH from GitHub, winget or choco; Git with `core.sshCommand` set to it; WSL2 via `ssh.exe` interop, `wsl2-ssh-agent` or npiperelay | Overlapped named-pipe server (C++ in the runner, or Dart FFI on a dedicated isolate) | Windows "OpenSSH Authentication Agent" service (`ssh-agent`), 1Password, Bitwarden, KeeAgent and any other app that takes the same pipe |
| Pageant named pipe | `\\.\pipe\pageant.<username>.<hex sha256 of CryptProtectMemory("Pageant")>` | PuTTY, plink, pscp, psftp ≥ 0.75; current WinSCP, FileZilla and TortoisePlink, which embed PuTTY code (inference); Windows `ssh.exe` via `IdentityAgent` written by `pageant --openssh-config` | Named-pipe server with a per-user name computed exactly as PuTTY does | Real Pageant; the name is per user, so there is one owner at a time |
| Pageant WM_COPYDATA | Hidden top-level window, class `"Pageant"`, title `"Pageant"`; the request carries a file-mapping name | Old PuTTY (< 0.75), PuTTY-derived tools, and current PuTTY when the pipe is missing | Window on a dedicated thread with its own message loop; open and validate the client's file mapping | Real Pageant (FindWindow returns one window) and KeeAgent |
| Cygwin socket file | File containing `!<socket >PORT s XXXXXXXX-XXXXXXXX-XXXXXXXX-XXXXXXXX`, plus a loopback TCP listener | Cygwin ssh; Git for Windows / MSYS2 ssh (Cygwin-derived) with `SSH_AUTH_SOCK` set to the file | TCP listener on 127.0.0.1 with the cookie handshake | None (the path is user-chosen) |
| msysGit (MSYS1) socket file | `!<socket >PORT GUID` (no ` s `), with named-event handshake | Legacy msysGit 1.x only | Rarely worth doing | None |
| Windows AF_UNIX socket | A socket file on NTFS | WSL1 (via `/mnt/c/...`); Windows native AF_UNIX clients (few ssh clients) | `dart:io` supports AF_UNIX on Windows since Dart 3.11 | None |
| WSL2 | No direct path. Use `ssh.exe` interop, or a bridge from a Linux socket to the Windows pipe (`wsl2-ssh-agent`, npiperelay + socat) | Linux ssh inside WSL2 | Document user-side setup, or ship a small bridge | None |

### Cited Findings
- Windows OpenSSH's client defaults `SSH_AUTH_SOCK` to the fixed pipe when the variable is unset: `_putenv("SSH_AUTH_SOCK=\\\\.\\pipe\\openssh-ssh-agent")` — [openssh-portable wmain_common.c](https://github.com/PowerShell/openssh-portable/blob/HEAD/contrib/win32/win32compat/wmain_common.c)
- Current PuTTY clients try the named pipe first and fall back to WM_COPYDATA (`agent_query` calls `named_pipe_agent_query`, then `wm_copydata_agent_query`). `agent_exists()` is true if either is present — [PuTTY windows/agent-client.c](https://git.tartarus.org/?p=simon/putty.git;a=blob;f=windows/agent-client.c) (read in the 0.85 tarball)
- Pageant's named pipe was introduced in PuTTY 0.75 (fix commit dated 2020-01-26). The same work moved WM_COPYDATA servicing into a subthread — [PuTTY wishlist: pageant-named-pipe](https://putty.cs.utah.edu/wishlist/pageant-named-pipe.html)
- The 0.75 named pipe could not handle more than 64 simultaneous connections; fixed in 0.77 — [PuTTY wishlist: win-pageant-max-connections](https://putty.cs.utah.edu/wishlist/win-pageant-max-connections.html) (search snippet)
- `--openssh-config` arrived in 0.77. It works only with Windows' built-in OpenSSH, not Git for Windows' OpenSSH, which "doesn't use named pipes" — [PuTTY wishlist: win-pageant-openssh-interop](https://putty.cs.utah.edu/wishlist/win-pageant-openssh-interop.html); [PuTTY manual, Pageant chapter](https://the.earth.li/~sgtatham/putty/0.85/htmldoc/Chapter9.html)
- WinSCP tries Pageant by default — [WinSCP docs: Using Pageant](https://winscp.net/eng/docs/ui_pageant). The WinSCP tracker says WinSCP talks to OpenSSH keys only through its bundled Pageant (≥ 5.20.4), not to the OpenSSH agent pipe — [WinSCP tracker 1682](https://winscp.net/tracker/1682) (search snippet only, not fetched)

### Inferences
- FileZilla (fzsftp) and TortoisePlink are built from PuTTY code. If built from PuTTY ≥ 0.75 they will try the Pageant pipe and then the window. Older builds use only the window. Serving both covers them all.
- VS Code Remote-SSH, JetBrains IDEs (when set to use the OpenSSH agent) and Windows Terminal profiles call `ssh.exe` or read the OpenSSH pipe, so the OpenSSH pipe is the highest-value transport.

### Gaps
- I found no authoritative statement for FileZilla or TortoisePlink on which PuTTY code version they embed as of Dec 2026.
- JetBrains' Windows agent behaviour (whether it reads `\\.\pipe\openssh-ssh-agent` or Pageant) was not checked.

## Windows OpenSSH (Win32-OpenSSH): the openssh-ssh-agent pipe, the built-in ssh-agent service, SSH_AUTH_SOCK/IdentityAgent, and Git for Windows

### Takeaway
The built-in `ssh-agent` service owns `\\.\pipe\openssh-ssh-agent`. Its pipe DACL deliberately withholds `FILE_CREATE_PIPE_INSTANCE` from users, so a third-party app cannot serve that name while the service runs. Every competitor (1Password, Bitwarden, KeeAgent) tells users to stop the service and set it to Disabled. It is Disabled by default.

`ssh.exe` treats `SSH_AUTH_SOCK` and `IdentityAgent` as a named-pipe path, opened with `CreateFileW`. Kee Vault can therefore also offer a private pipe name that never conflicts, and ask users to point at it.

Git for Windows uses its own MSYS2 ssh unless `core.sshCommand` points at `C:/Windows/System32/OpenSSH/ssh.exe`.

### Cited Findings
- Agent pipe constant: `#define AGENT_PIPE_ID L"\\\\.\\pipe\\openssh-ssh-agent"` — [openssh-portable ssh-agent/agent.c](https://github.com/PowerShell/openssh-portable/blob/HEAD/contrib/win32/win32compat/ssh-agent/agent.c)
- How the service creates the pipe:
  - SDDL `D:P(A;;GA;;;SY)(A;;GA;;;BA)(A;;0x12019b;;;AU)`, commented as "GA to System and Builtin/Admins and restricted access to Authenticated users. 0x12019b - FILE_GENERIC_READ/WRITE minus FILE_CREATE_PIPE_INSTANCE"
  - Flags `PIPE_ACCESS_DUPLEX | FILE_FLAG_OVERLAPPED`, `PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_REJECT_REMOTE_CLIENTS | PIPE_WAIT`, `PIPE_UNLIMITED_INSTANCES`
  - If `CreateNamedPipeW` fails, it logs "cannot create listener pipe" and stops the agent

  — [agent.c](https://github.com/PowerShell/openssh-portable/blob/HEAD/contrib/win32/win32compat/ssh-agent/agent.c)
- The service identifies callers with `GetNamedPipeClientProcessId` → `OpenProcess` → `OpenProcessToken` → `DuplicateToken`. It classifies them as SYSTEM, SERVICE or user, and spawns a child per connection — [agent.c](https://github.com/PowerShell/openssh-portable/blob/HEAD/contrib/win32/win32compat/ssh-agent/agent.c)
- How the client connects: `socket(AF_UNIX, SOCK_STREAM)` is mapped to `fileio_afunix_socket()`, and `connect` opens the path with `CreateFileW(name_w, GENERIC_READ | GENERIC_WRITE, ...)`, retrying on `ERROR_PIPE_BUSY`. So `SSH_AUTH_SOCK` and `IdentityAgent` must name a pipe, not a Winsock AF_UNIX socket — [w32fd.c](https://github.com/PowerShell/openssh-portable/blob/HEAD/contrib/win32/win32compat/w32fd.c), [fileio.c](https://github.com/PowerShell/openssh-portable/blob/HEAD/contrib/win32/win32compat/fileio.c)
- `IdentityAgent` with a pipe path works. Pageant `--openssh-config` writes `IdentityAgent "//./pipe/pageant.<user>.<hash>"` using forward slashes, because "Some versions of Windows OpenSSH prefer / to \ as the path separator ... no version _objects_ to /" — [PuTTY windows/pageant.c](https://git.tartarus.org/?p=simon/putty.git;a=blob;f=windows/pageant.c) (0.85)
- Microsoft: "By default, the ssh-agent service is disabled". Enabling it takes `Get-Service ssh-agent | Set-Service -StartupType Automatic; Start-Service ssh-agent` from an elevated prompt (page dated 2025-10-03) — [Microsoft Learn: Key-based authentication in OpenSSH for Windows](https://learn.microsoft.com/en-us/windows-server/administration/openssh/openssh_keymanagement)
- 1Password: the agent listens on `\\.\pipe\openssh-ssh-agent`. If the OpenSSH Authentication Agent service exists, users must disable it at startup and stop it in `services.msc` so 1Password can take over the pipe. Git for Windows must set `core.sshCommand` to `C:/Windows/System32/OpenSSH/ssh.exe` (Git for Windows 2.33+ recommended). "The 1Password SSH Agent only works with SSH clients that support Microsoft OpenSSH" — [1Password: Get started with SSH](https://www.1password.dev/ssh/get-started)
- Bitwarden: "To enable the Bitwarden SSH Agent on Windows, you must disable the OpenSSH service": Services → OpenSSH Authentication Agent → Startup type Disabled. For Git: `git config --global core.sshCommand "C:/Windows/System32/OpenSSH/ssh.exe"`, and possibly `gpg.ssh.program` set to `ssh-keygen.exe` for signing — [Bitwarden Help: SSH agent](https://bitwarden.com/help/ssh-agent/)
- KeeAgent: refuses to start its OpenSSH pipe if `//./pipe/openssh-ssh-agent` already exists (`File.Exists(...)` → `PageantRunningException`) — [SshAgentLib WindowsOpenSshPipe.cs](https://github.com/dlech/SshAgentLib/blob/HEAD/SshAgentLib/WindowsOpenSshPipe.cs). Its docs say the built-in Windows OpenSSH "is quite out of date" and suggest installing a newer one with winget or choco or from GitHub releases — [KeeAgent tips-and-tricks.rst](https://github.com/dlech/KeeAgent/blob/HEAD/doc/usage/tips-and-tricks.rst)
- `wsl2-ssh-agent` intercepts newer extension messages for Windows OpenSSH agents older than 8.9; 9.5 or newer doesn't need this — [mame/wsl2-ssh-agent](https://github.com/mame/wsl2-ssh-agent)

### Inferences
- **Conflict mechanics.** While the service runs, a per-user app's `CreateNamedPipe` on the same name should fail with access denied, because AU lacks `FILE_CREATE_PIPE_INSTANCE`. Detect this, then tell the user how to stop and disable the service, which needs admin.
- **The reverse case.** If Kee Vault owns the pipe and the service later starts, the service runs as LocalSystem and calls `CreateNamedPipeW` without `FILE_FLAG_FIRST_PIPE_INSTANCE`. If Kee Vault's DACL grants SYSTEM nothing, the service fails and stops. If the DACL granted SYSTEM full access, the service would add instances to Kee Vault's pipe, and clients would reach either server unpredictably. So never grant SYSTEM or Administrators `FILE_CREATE_PIPE_INSTANCE`. Always create the first instance with `FILE_FLAG_FIRST_PIPE_INSTANCE` to detect squatting.
- **Bitwarden's listener** uses tokio `ServerOptions::new().create(PIPE_NAME)` with default options (no explicit `first_pipe_instance(true)` and no custom security descriptor). It therefore relies on the default named-pipe DACL, which Microsoft documents as giving Everyone read access. Kee Vault should be stricter, as PuTTY is (next section).
- **A private pipe name** such as `\\.\pipe\keevault-ssh-agent-<user>` avoids every conflict and needs no admin step. It needs a one-line `IdentityAgent` in `%USERPROFILE%\.ssh\config` or a user `SSH_AUTH_SOCK` value, which Kee Vault could offer to write (as `pageant --openssh-config` does). Offer both: the well-known name when free, and the private name always.
- **Git for Windows' installer** offers "Use external OpenSSH", which makes Git use the System32 `ssh.exe` (from prior knowledge; not re-verified this session). Otherwise `core.sshCommand` or `GIT_SSH` is needed.

### Gaps
- I did not find the current Windows 11 inbox Win32-OpenSSH version number (for example 9.5p1 vs 10.x) in an authoritative source this session.
- I did not test what exactly happens when the service starts while another process holds the pipe. The service may log and exit, or, if set to Automatic, retry under SCM recovery settings.
- I did not check Microsoft's "Named Pipe Security and Access Rights" page this session for the exact default DACL. The claim of read access for Everyone is from prior knowledge.

## PuTTY/Pageant protocol: legacy WM_COPYDATA + shared memory, the named pipe and its name, which clients use which, and coexistence with real Pageant

### Takeaway
Both Pageant transports are fully specified by PuTTY's source and can be reimplemented exactly. One app can serve the window and the pipe at once, as Pageant itself does.

- **Pipe name.** `\\.\pipe\pageant.` + the user name (from `GetUserNameEx(NameUserPrincipal)` truncated at `@`, falling back to `GetUserName`) + `.` + the lowercase hex SHA-256 of `uint32_be(16) || CryptProtectMemory(CROSS_PROCESS, "Pageant\0" padded to 16 bytes)`.
- **Legacy transport.** A hidden top-level window of class and title `"Pageant"` receives `WM_COPYDATA` with `dwData = 0x804e50ba` and a NUL-terminated file-mapping name. The server opens the mapping, checks that its owner SID is the user's SID, and answers in place, within the mapping's size.
- **Coexistence.** Only one agent can own these endpoints. If real Pageant starts while Kee Vault is serving, Pageant sees an existing agent and acts as a client, or shows "Pageant is already running" and exits.

### Cited Findings
- **Pipe name construction.** `dupprintf("\\\\.\\pipe\\pageant.%s.%s", username, capi_obfuscate_string("Pageant"))` — [PuTTY windows/utils/agent_named_pipe_name.c](https://git.tartarus.org/?p=simon/putty.git;a=blob;f=windows/utils/agent_named_pipe_name.c) (0.85 tarball)
- **`capi_obfuscate_string`:**
  - It pads `strlen+1` up to `CRYPTPROTECTMEMORY_BLOCK_SIZE` with zeros and calls `CryptProtectMemory(..., CRYPTPROTECTMEMORY_CROSS_PROCESS)`. The source comment: "causes CryptProtectMemory to use the same key in all processes with this user id".
  - It hashes with SHA-256 via `put_string`, which prefixes a 4-byte big-endian length, and prints 64 lowercase hex characters.
  - If CryptProtectMemory is unavailable or fails, it hashes the plain padded string.

  — [PuTTY windows/utils/cryptoapi.c](https://git.tartarus.org/?p=simon/putty.git;a=blob;f=windows/utils/cryptoapi.c)
- **User name source.** `GetUserNameExA(NameUserPrincipal)` with the part from `@` onwards removed, chosen because "the local username is case-insensitive but Kerberos usernames are case-sensitive". It falls back to `GetUserName` — [PuTTY windows/utils/get_username.c](https://git.tartarus.org/?p=simon/putty.git;a=blob;f=windows/utils/get_username.c)
- **Pageant's pipe server.**
  - Flags: `PIPE_ACCESS_DUPLEX | FILE_FLAG_OVERLAPPED | (first ? FILE_FLAG_FIRST_PIPE_INSTANCE : 0)`, `PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_WAIT | PIPE_REJECT_REMOTE_CLIENTS`, `PIPE_UNLIMITED_INSTANCES`, 4096-byte buffers.
  - Its security descriptor comes from `make_private_security_descriptor(GENERIC_READ|GENERIC_WRITE, ...)`, which revokes Everyone, grants the user SID and revokes the NETWORK SID.

  — [PuTTY windows/named-pipe-server.c](https://git.tartarus.org/?p=simon/putty.git;a=blob;f=windows/named-pipe-server.c), [windows/utils/security.c](https://git.tartarus.org/?p=simon/putty.git;a=blob;f=windows/utils/security.c)
- **Legacy window.** `IPCCLASSNAME "Pageant"` and `IPCWINTITLE "Pageant"` are "critical to backwards compatibility: WM_COPYDATA based Pageant clients will call FindWindow with those parameters". The window is a normal hidden window, created with `CreateWindow(..., WS_OVERLAPPEDWINDOW|WS_VSCROLL, ...)` and `ShowWindow(SW_HIDE)` on a separate thread running its own `GetMessage` loop (`wm_copydata_threadfunc`) — [PuTTY windows/pageant.c](https://git.tartarus.org/?p=simon/putty.git;a=blob;f=windows/pageant.c)
- **WM_COPYDATA client side.**
  - `FindWindow("Pageant","Pageant")`; mapping name `PageantRequest%08x` (the thread id).
  - `CreateFileMapping(INVALID_HANDLE_VALUE, psa, PAGE_READWRITE, 0, AGENT_MAX_MSGLEN, mapname)`. The owner is set to the user SID so that "command prompts launched as administrator should still be able to run PSFTPs which refer back to the owning user's unprivileged Pageant".
  - `cds.dwData = AGENT_COPYDATA_ID` (0x804e50ba), `cds.lpData = mapname`, `cbData = strlen+1`, sent with synchronous `SendMessage`.
  - A return value > 0 means a reply is in the mapping as `uint32_be` length + body.

  — [PuTTY windows/agent-client.c](https://git.tartarus.org/?p=simon/putty.git;a=blob;f=windows/agent-client.c), [windows/platform.h](https://git.tartarus.org/?p=simon/putty.git;a=blob;f=windows/platform.h)
- **WM_COPYDATA server checks** (`answer_filemapping_message`):
  - ignore unless `dwData == AGENT_COPYDATA_ID`; require the name to be NUL-terminated at `cbData-1`
  - `OpenFileMapping(FILE_MAP_ALL_ACCESS, ...)`
  - `GetSecurityInfo(OWNER)`; the owner must `EqualSid` either the user SID or the process-default SID (kept for pre-0.61 clients)
  - `MapViewOfFile`; take the size from `VirtualQuery().RegionSize` and require at least 5 bytes; the request length must fit within the mapping
  - an oversized reply is replaced with `SSH_AGENT_FAILURE`
  - the window thread signals an event and waits for the main thread's reply event

  — [PuTTY windows/pageant.c](https://git.tartarus.org/?p=simon/putty.git;a=blob;f=windows/pageant.c)
- **Size limit.** `#define AGENT_MAX_MSGLEN 262144` in current PuTTY — [PuTTY pageant.h](https://git.tartarus.org/?p=simon/putty.git;a=blob;f=pageant.h). The historical WM_COPYDATA limit was 8 KB, a motivation for the pipe — [PuTTY wishlist: pageant-named-pipe](https://putty.cs.utah.edu/wishlist/pageant-named-pipe.html)
- **Single-instance logic.** Pageant takes the mutex `Local\pageant-mutex.<username>` (private security descriptor) and computes `already_running = agent_exists()`. If an agent is already running, it does not set up the pipe or window. It loads any keys given on the command line into the running agent, or shows "Pageant is already running" — [PuTTY windows/utils/agent_mutex_name.c](https://git.tartarus.org/?p=simon/putty.git;a=blob;f=windows/utils/agent_mutex_name.c), [windows/pageant.c](https://git.tartarus.org/?p=simon/putty.git;a=blob;f=windows/pageant.c)
- **Pageant's other listeners.** `--unix <path>` creates a Windows AF_UNIX listener "for WSL 1" — [PuTTY manual, Pageant chapter](https://the.earth.li/~sgtatham/putty/0.85/htmldoc/Chapter9.html)
- **Message-only windows.** These "cannot be enumerated". To find them you pass `HWND_MESSAGE` to `FindWindowEx`, which also searches them when both parent and child-after are NULL — [Microsoft Learn: Window Features](https://learn.microsoft.com/en-us/windows/win32/winmsg/window-features)
- **KeeAgent's Pageant window.** `CreateWindowExW(0, "Pageant", "Pageant", 0, ..., hWndParent=NULL)`, a top-level window that is never shown, run in its own WinForms ApplicationContext thread "so that it does not block the UI thread". It calls `ChangeWindowMessageFilterEx(hwnd, WM_COPYDATA, Allow)` to "allow non-elevated processes to access the agent" — [SshAgentLib PageantAgent.cs](https://github.com/dlech/SshAgentLib/blob/HEAD/SshAgentLib/PageantAgent.cs)
- **derivepassphrase** (a Python tool) found Pageant's pipe name "not constant", with a per-user hash suffix. It found it had to treat Pageant as non-reentrant (one client at a time) to avoid message corruption. It reads the `IdentityAgent` line from Pageant's OpenSSH config to discover the pipe (work dated 2025–Mar 2026) — [derivepassphrase bug windows-ssh-agent-support](https://git.schokokeks.org/derivepassphrase.git/raw/acdadd63687db5b718f64d2fd6d9d2577f4d1915/windows-ssh-agent-support.md)

### Inferences
- **Use a hidden top-level window, not `HWND_MESSAGE`.** Clients call `FindWindow`, not `FindWindowEx(HWND_MESSAGE, ...)`, and PuTTY itself uses a hidden top-level window. Whether `FindWindow` sees message-only windows is not documented, so copy PuTTY.
- **Serving both transports.** Register class `"Pageant"`, create the window on a dedicated thread, and also listen on the computed pipe. Hold `Local\pageant-mutex.<username>` while starting up, so a concurrently starting real Pageant sees the agent consistently. Compute the pipe name with the same `GetUserNameExA` (ANSI) call so non-ASCII user names produce the same bytes. Test with a Unicode user name.
- **Coexistence policy** (mirrors KeeAgent's Auto mode). At startup, if `FindWindow("Pageant","Pageant")` or the pipe exists, do not register. Either act as a client and add keys to Pageant, or disable the Pageant transport and tell the user. If Kee Vault is the agent and the user starts Pageant with key files, Pageant will send add-identity requests to Kee Vault. Refuse them with `SSH_AGENT_FAILURE` unless the design wants to import keys.
- **WM_COPYDATA replies** must never exceed the client's mapping (`RegionSize`). Old clients map 8192 bytes, so a large key list (many RSA-4096 keys) may not fit. Reply with `SSH_AGENT_FAILURE`, as PuTTY does.
- **PuTTY clients send a whole request and read one reply.** Handle one request at a time per connection, and many connections in parallel.

### Gaps
- The `FindWindow` (not `FindWindowEx`) behaviour on message-only windows was not verified in Microsoft documentation.
- PuTTY ≥ 0.81 may add further Pageant behaviours (for example deferred decryption or `--encrypted`) that do not affect the wire protocol. Not checked.

## Cygwin/MSYS2 emulated sockets, Git for Windows' MSYS ssh, WSL1/WSL2, and Windows native AF_UNIX

### Takeaway
**Cygwin and MSYS2.** These ssh builds (including Git for Windows' bundled `ssh.exe`) read `SSH_AUTH_SOCK` as a Cygwin "socket file". The file holds `!<socket >PORT s COOKIE`; the client connects to 127.0.0.1:PORT, exchanges a 16-byte cookie, then a 12-byte pid/uid/gid credential block.

**WSL1** can use a Windows AF_UNIX socket file directly.

**WSL2 cannot.** It is a VM, so the realistic options are:
- running Windows `ssh.exe` from WSL (1Password's and KeeAgent's recommendation)
- a bridge (`wsl2-ssh-agent` via PowerShell stdio, or npiperelay + socat) to the OpenSSH or Pageant pipe

**Windows native AF_UNIX** exists (from build 17063; stream only; no ancillary data, socketpair or autobind). Dart supports it on Windows since 3.11, but Windows OpenSSH does not use it for the agent.

### Cited Findings
- **Cygwin socket file and handshake (KeeAgent's implementation).**
  - The file holds `!<socket >{port} s {8hex}-{8hex}-{8hex}-{8hex}` (the GUID as four uint32s) and has the System attribute. KeeAgent sets a user-only FullControl ACL.
  - The server listens on loopback TCP. Per connection it reads 16 bytes and rejects them if they don't equal the cookie, echoes the 16 bytes, reads 12 bytes (pid, gid, uid) and writes 12 bytes back with its own pid. Agent protocol frames follow.
  - Detection regex: `!<socket >\d+ s (?:[0-9A-Fa-f]{8}-?){4}`.
  - The client process is identified by mapping the TCP port to a PID (`WinInternals.GetProcessForTcpPort`).

  — [SshAgentLib CygwinSocket.cs](https://github.com/dlech/SshAgentLib/blob/HEAD/SshAgentLib/CygwinSocket.cs)
- **msysGit (MSYS1) variant.** The file holds `!<socket >{port} {GUID}` (no ` s `). The handshake is a named-event rendezvous: server event `cygwin.local_socket.secret.{port in network order}.{guid}`, client event with the client's port, `SignalAndWait` with a 10 s timeout — [SshAgentLib "MsysSocket .cs"](https://github.com/dlech/SshAgentLib/blob/HEAD/SshAgentLib/MsysSocket%20.cs)
- KeeAgent docs: "MSYS is really just a fork of Cygwin ... unless you are using msysGit, try the 'Cygwin socket file' first." Users set `SSH_AUTH_SOCK="C:\path\to\socket\file"` (WSL1: `/mnt/c/...`). The docs give these warnings:
  - KeeAgent "also listens on the loopback network interface (127.0.0.1) ... The network sockets have no authentication mechanism ... other users of the same computer can use any keys"
  - after a crash, the stale socket file must be deleted manually

  — [KeeAgent options.rst](https://github.com/dlech/KeeAgent/blob/HEAD/doc/usage/options.rst)
- KeeAgent on WSL: "For WSL1, simply select Create WSL1 compatible socket file ... For WSL2, the environment is more isolated from Windows, so it is not possible to use the WSL1 socket. Instead ... run `ssh.exe` instead of `ssh`" (or symlink it, or use third-party bridges) — [KeeAgent tips-and-tricks.rst](https://github.com/dlech/KeeAgent/blob/HEAD/doc/usage/tips-and-tricks.rst)
- **KeeAgent's WSL socket** is a .NET `Socket(AddressFamily.Unix)` bound to a path. It sets a protected, user-only ACL on the file and treats `WSAEADDRINUSE` as "another agent running" — [SshAgentLib WslSocket.cs](https://github.com/dlech/SshAgentLib/blob/HEAD/SshAgentLib/WslSocket.cs)
- **1Password's WSL integration** forwards the entire SSH command to Windows `ssh.exe` through WSL interop rather than forwarding agent traffic.
  - SSH config must live in Windows `%USERPROFILE%/.ssh/config`; set `git config --global core.sshCommand ssh.exe` and optionally alias `ssh`/`ssh-add` to the `.exe` versions.
  - Interop must be enabled (`[interop] enabled = true`); each new WSL session is approved again.
  - Signing needs Git 2.34+; Arm Windows is unsupported; 1Password 8.11.18 changed the signer path.

  — [1Password: Use the SSH agent with WSL](https://www.1password.dev/ssh/integrations/wsl)
- **`wsl2-ssh-agent`.** A Unix socket in WSL2 (`$HOME/.ssh/wsl2-ssh-agent.sock`) relays to a `PowerShell.exe` child over stdin/stdout via WSL interop, and PowerShell connects to the Windows agent pipe. `-pipename` can target Pageant's pipe (untested by the author). It requires the Windows OpenSSH Authentication Agent service — [mame/wsl2-ssh-agent](https://github.com/mame/wsl2-ssh-agent)
- **`wsl2-ssh-pageant`.** `socat UNIX-LISTEN:"$SSH_AUTH_SOCK,fork" EXEC:"$wsl2_ssh_pageant_bin"` relays to a Windows exe that talks to a Pageant-style agent (also GnuPG). Archived 2022-07-22 — [BlackReloaded/wsl2-ssh-pageant](https://github.com/BlackReloaded/wsl2-ssh-pageant)
- **Windows AF_UNIX.** Arrived in Insider build 17063 (Dec 2017). Stream sockets only, no ancillary data (no SCM_RIGHTS/SCM_CREDENTIALS), no socketpair, no autobind. Security relies on filesystem permissions: binding needs write on the directory and connecting needs write on the socket file — [Microsoft devblog: AF_UNIX comes to Windows](https://devblogs.microsoft.com/commandline/af_unix-comes-to-windows/). The Win32↔WSL interop over AF_UNIX was described for WSL1 in Feb 2018 — [Microsoft devblog: Windows/WSL interop with AF_UNIX](https://devblogs.microsoft.com/commandline/windowswsl-interop-with-af_unix/) (search snippet)
- PuTTY docs call the `--unix` socket "integrating with WSL 1" — [PuTTY manual, Pageant chapter](https://the.earth.li/~sgtatham/putty/0.85/htmldoc/Chapter9.html)
- **Dart 3.11** "Added support for Unix domain sockets (AF_UNIX) on Windows". There is no datagram, ancillary data or abstract address support, and `File(socketPath).existsSync()` returns false on Windows (reparse point), so use `FileSystemEntity.typeSync()` — [Dart SDK CHANGELOG 3.11.0](https://github.com/dart-lang/sdk/blob/main/CHANGELOG.md)

### Inferences
- **Git for Windows (MSYS2).** The bundled ssh is Cygwin-derived, so the Cygwin socket file format should work (KeeAgent says "try Cygwin first"). The simpler route, which 1Password and Bitwarden document, is `core.sshCommand = C:/Windows/System32/OpenSSH/ssh.exe` with the OpenSSH pipe. Offer the Cygwin socket as an opt-in for users who want MSYS2 `ssh`/`ssh-add` in Git Bash.
- **The Cygwin cookie is weak protection.** Any local process that can read the file gets the cookie, and the TCP port is reachable by all local users. Keep the file ACL user-only and identify the peer via `GetExtendedTcpTable` (TCP port → PID → process token user SID), rejecting other users' processes. Without that check, other logged-in users could use the agent (KeeAgent's documented danger).
- **WSL2 recommendation for Kee Vault.** Document the `ssh.exe` interop route (zero code). Optionally document `wsl2-ssh-agent` with `-pipename` pointed at Kee Vault's pipe. Shipping a Linux-side bridge is extra scope. npiperelay + socat usage (`socat UNIX-LISTEN:$SSH_AUTH_SOCK,fork EXEC:"npiperelay.exe -ei -s //./pipe/openssh-ssh-agent",nofork`) is from prior knowledge, not re-verified this session.
- **The WSL1 AF_UNIX socket** can be served from Dart directly (`ServerSocket.bind(InternetAddress(path, type: InternetAddressType.unix), 0)`) on Dart ≥ 3.11, provided Flutter 3.50's Dart is ≥ 3.11 (very likely, not checked). The file ACL would still need FFI or the runner (Dart has no ACL API). WSL1 usage is small in 2026, so this is low priority.

### Gaps
- I did not verify whether current MSYS2/Cygwin runtimes (2025–2026) still use the `!<socket >` format by default, or whether Cygwin's newer AF_UNIX-over-named-pipe implementation is enabled.
- microsoft/WSL issue 5961 (AF_UNIX interop in WSL2) was not read directly. The claim that WSL2 can't reach Windows AF_UNIX rests on KeeAgent's and PuTTY's docs.
- Windows AF_UNIX peer-credential APIs (for example `SIO_AF_UNIX_GETPEERPID`) were not verified this session.
- npiperelay and rupor-github/wsl-ssh-agent READMEs were not fetched.

## How KeeAgent, 1Password, Bitwarden and KeePassXC implement Windows agents

### Takeaway
**KeeAgent** (via SshAgentLib) is the only one of these that serves every transport: the Pageant window, the OpenSSH pipe, Cygwin, msysGit and WSL1 AF_UNIX. It does not serve Pageant's newer named pipe.

**1Password and Bitwarden** serve only `\\.\pipe\openssh-ssh-agent` and require disabling the Windows service. They have no Pageant support. 1Password covers WSL through `ssh.exe` interop.

**KeePassXC** is a client that loads keys into Pageant or the OpenSSH agent, not an agent itself (from prior knowledge; its docs were not fetched).

### Cited Findings
- **KeeAgent transports and options.**
  - "Enable agent for Windows OpenSSH" (default disabled).
  - "Create Cygwin compatible socket file", "Create msysGit compatible socket file" and "Create WSL1 compatible socket file", each with a path.
  - Agent Mode: Auto ("Detects if another ssh agent (i.e. Pageant on windows ...) is running. If another agent is running, then it starts in Client mode"), Agent, or Client (load KeePass keys into Pageant).
  - "Show selection dialog when a client program requests a list of keys", because "Many SSH servers will refuse to connect if there are more than 6 keys loaded".

  — [KeeAgent options.rst](https://github.com/dlech/KeeAgent/blob/HEAD/doc/usage/options.rst)
- **SshAgentLib sources.** `PageantAgent.cs` (window, `AGENT_COPYDATA_ID = 0x804e50ba`, class "Pageant"), `WindowsOpenSshPipe.cs`, `CygwinSocket.cs`, `MsysSocket .cs`, `WslSocket.cs`. A search for `pageant.` pipe naming or CryptProtectMemory found nothing, so the Pageant named pipe is not implemented — [dlech/SshAgentLib](https://github.com/dlech/SshAgentLib)
- **KeeAgent's OpenSSH pipe** is a .NET `NamedPipeServerStream("openssh-ssh-agent", InOut, MaxAllowedServerInstances, Byte, WriteThrough|Asynchronous)`. Its `PipeSecurity` grants the current user `ReadWrite | CreateNewInstance`. It calls `GetNamedPipeClientProcessId` → `Process.GetProcessById` to pass the client process to the confirm UI — [SshAgentLib WindowsOpenSshPipe.cs](https://github.com/dlech/SshAgentLib/blob/HEAD/SshAgentLib/WindowsOpenSshPipe.cs)
- **Bitwarden (Rust, `desktop_native/ssh_agent`, 2026 layout).**
  - `const PIPE_NAME: &str = r"\\.\pipe\openssh-ssh-agent"`; tokio `ServerOptions::new().create(PIPE_NAME)`.
  - "Create the next server instance before handing off the current one, so the pipe name remains available ... without a gap".
  - `GetNamedPipeClientProcessId` → `PeerInfo::from_pid` (the sysinfo process name) for the approval UI.
  - No "pageant" string anywhere in `desktop_native`.
  - Features: list, sign, forwarding, session-bind with fail-closed host-cert behaviour, optional approval UI via napi/Electron.

  — [bitwarden/clients ssh_agent listener/windows.rs](https://github.com/bitwarden/clients/blob/main/apps/desktop/desktop_native/ssh_agent/src/server/listener/windows.rs), [ssh_agent README](https://github.com/bitwarden/clients/blob/main/apps/desktop/desktop_native/ssh_agent/README.md)
- **Bitwarden user docs** require disabling the OpenSSH Authentication Agent service and setting Git's `core.sshCommand`. They don't mention Pageant or WSL — [Bitwarden Help: SSH agent](https://bitwarden.com/help/ssh-agent/)
- **1Password** listens on `\\.\pipe\openssh-ssh-agent`, needs the service disabled, works "only with SSH clients that support Microsoft OpenSSH", and covers WSL via `ssh.exe` interop — [1Password get-started](https://www.1password.dev/ssh/get-started), [1Password WSL](https://www.1password.dev/ssh/integrations/wsl)
- **derivepassphrase:** "The OpenSSH agent runs as a system-wide service; no documented way to start it outside that context" — [derivepassphrase windows-ssh-agent-support](https://git.schokokeks.org/derivepassphrase.git/raw/acdadd63687db5b718f64d2fd6d9d2577f4d1915/windows-ssh-agent-support.md)

### Inferences
- 1Password users who need PuTTY or WinSCP commonly run a third-party Pageant-to-OpenSSH-pipe bridge (for example `winssh-pageant`). A 1Password community thread exists, but I could not fetch it. Serving Pageant natively would set Kee Vault apart from 1Password and Bitwarden.
- KeeAgent's Pageant window and OpenSSH pipe are started from the same `PageantAgent` object. This shows one app can serve all transports with one key store and one confirm UI. That is the model to copy, adding the Pageant named pipe.

### Gaps
- I did not fetch KeePassXC's "OpenSSH Agent and Pageant on Windows" section; the WebFetch got only the table of contents. The claim that KeePassXC is client-only needs checking against [KeePassXC User Guide](https://keepassxc.org/docs/KeePassXC_UserGuide#_ssh_agent).
- I did not determine whether 1Password or Bitwarden handle the service still running (detection or error UI) beyond their documentation's instructions.

## Implementing in Dart/Flutter: dart:io limits, package:win32 FFI, C++ in the runner, or Rust

### Takeaway
`dart:io` has no named-pipe server API, and its Windows AF_UNIX support (Dart 3.11+) does not help because Windows OpenSSH and PuTTY use pipes. The pipe servers, the Pageant window and the Cygwin peer lookup therefore need native code. The two realistic designs:

**(a) C++ in `windows/runner/`** (where `secure_clipboard`, `os_lock` and `window_theme` already live). Overlapped pipe servers and a hidden-window thread pass framed agent requests to Dart over a MethodChannel or FFI and block per connection for the reply. This is recommended because it matches the existing native-channel pattern and keeps threads and HWNDs out of Dart.

**(b) Dart FFI with `package:win32`** inside a dedicated isolate using overlapped I/O. It is feasible for the pipes, since `package:win32` 6.4.0 binds `CreateNamedPipe`, `ConnectNamedPipe`, `GetNamedPipeClientProcessId`, `GetOverlappedResult`, `CancelIoEx`, `CryptProtectMemory` and `ChangeWindowMessageFilterEx`. It is awkward for the WM_COPYDATA window: a window procedure in Dart needs a synchronous native callback on the window thread.

A Rust crate via flutter_rust_bridge works too (Bitwarden's tokio pipe code is a model) but adds a toolchain.

### Cited Findings
- Dart's only new Windows socket transport is AF_UNIX (3.11). The CHANGELOG mentions no named-pipe support — [Dart SDK CHANGELOG](https://github.com/dart-lang/sdk/blob/main/CHANGELOG.md)
- Python faced the same gap: "Stock Python cannot connect to named pipes", worked around with `CreateFileW` via ctypes — [derivepassphrase](https://git.schokokeks.org/derivepassphrase.git/raw/acdadd63687db5b718f64d2fd6d9d2577f4d1915/windows-ssh-agent-support.md)
- `package:win32` 6.4.0 (pub cache) has bindings for `CreateNamedPipe`, `ConnectNamedPipe`, `GetNamedPipeClientProcessId`, `GetOverlappedResult`, `CancelIoEx`, `CryptProtectMemory` and `ChangeWindowMessageFilterEx`. A grep did not find `CreateFileMapping`, `OpenFileMapping`, `GetSecurityInfo` or `ConvertStringSecurityDescriptorToSecurityDescriptor`, which would need hand-written FFI — [pub.dev win32](https://pub.dev/packages/win32) (checked in local `~/.pub-cache/hosted/pub.dev/win32-6.4.0`)
- PuTTY's own design answers WM_COPYDATA on a separate thread with its own message loop. That thread signals `ev_msg_ready` and waits for `ev_reply_ready` while the main loop computes the answer — [PuTTY windows/pageant.c](https://git.tartarus.org/?p=simon/putty.git;a=blob;f=windows/pageant.c). KeeAgent likewise runs the window in its own thread "so that it does not block the UI thread" — [SshAgentLib PageantAgent.cs](https://github.com/dlech/SshAgentLib/blob/HEAD/SshAgentLib/PageantAgent.cs)
- Kee Vault's runner already has a `GetMessage` loop in `windows/runner/main.cpp` and per-feature native channel files (`secure_clipboard.cpp`, `os_lock.cpp`, `window_theme.cpp`) — local repo `/home/luckyrat/dev/flutter/keevault2/windows/runner/`
- Bitwarden's Rust pattern: always keep a pending server instance (create the next before handing off), and get the peer PID per connection — [bitwarden ssh_agent windows.rs](https://github.com/bitwarden/clients/blob/main/apps/desktop/desktop_native/ssh_agent/src/server/listener/windows.rs)
- Win32-OpenSSH uses an overlapped `ConnectNamedPipe` with `WaitForMultipleObjects` on {stop event, connect event} — [openssh-portable agent.c](https://github.com/PowerShell/openssh-portable/blob/HEAD/contrib/win32/win32compat/ssh-agent/agent.c)

### Inferences
**Threading in design (a), C++ runner:**
- One I/O thread (or the thread pool via `CreateThreadpoolIo`) runs overlapped `ConnectNamedPipe`/`ReadFile`/`WriteFile` for both pipes, re-arming a fresh instance after each connect.
- One "Pageant" thread runs `RegisterClass("Pageant")`, `CreateWindowEx` (hidden top-level), `ChangeWindowMessageFilterEx(WM_COPYDATA, MSGFLT_ALLOW)` and a `GetMessage` loop. Its WndProc validates the mapping, then blocks on an event with a timeout while the request goes to Dart.
- Requests reach Dart by posting a task to the platform thread (`FlutterDesktopMessenger`/MethodChannel). Never block the platform thread itself: it is where Dart method-channel handlers run, so blocking it deadlocks.
- Apply a timeout (for example 60 s for a user approval) and return `SSH_AGENT_FAILURE` on expiry. Some clients' `SendMessage` will hang that long, which is acceptable.

**Design (b), pure Dart:**
- Use a long-lived background isolate doing blocking or overlapped pipe calls via FFI. It sends framed requests to the main isolate over `SendPort`, and replies come back on a `ReceivePort`.
- WM_COPYDATA from Dart would need a window procedure as an FFI callback on the window's thread. `NativeCallable.isolateLocal` must run on the isolate's own thread, so the window must be created by and pumped in that background isolate. This is possible but fragile: a blocking `GetMessage` stalls that isolate's event loop.
- Hybrid recommendation: native C++ for both Pageant transports and the OpenSSH pipe. Keep the agent protocol parsing, key handling and approval logic in Dart, so the protocol code can be shared with the macOS and Linux transports (where `dart:io` Unix sockets suffice).

**Other points:**
- The agent protocol (ssh-agent framing: 4-byte big-endian length + type) is identical across all transports. Native code only needs to frame messages: read the 4-byte length, read the body, pass it up, write the reply. Cap at 256 KiB like PuTTY.
- PuTTY's pipe-name hash needs SHA-256 (Windows CNG `BCryptHash`, or Dart's `package:crypto`) and `CryptProtectMemory` (via FFI or C++). Compute it once at startup.
- Process exit: close listeners and remove socket files (Cygwin/WSL1). Kee Vault's `window_controller.dart` close path (save, lock, clear clipboard, quit) is where to stop the agent.

### Gaps
- I did not check whether Flutter 3.50 (`.fvmrc`) bundles Dart ≥ 3.11. It is very likely but unverified.
- `NativeCallable` threading constraints were not re-verified in the Dart docs this session.
- I found no existing pub.dev package that implements a Windows named-pipe server or Pageant (not searched exhaustively).

## Security: pipe ACLs, identifying the client process, UIPI/integrity, elevated clients

### Takeaway
- Create every pipe with an explicit protected DACL granting only the current user's SID (`GENERIC_READ|GENERIC_WRITE`; do not give SYSTEM or Administrators `FILE_CREATE_PIPE_INSTANCE`). Use `FILE_FLAG_FIRST_PIPE_INSTANCE` on the first instance and `PIPE_REJECT_REMOTE_CLIENTS`, as PuTTY does.
- Identify the client with `GetNamedPipeClientProcessId` (Bitwarden, KeeAgent and Win32-OpenSSH all do), then `OpenProcess`/`QueryFullProcessImageName`/`OpenProcessToken` for the approval prompt and a same-user check.
- For WM_COPYDATA, check the mapping owner SID (PuTTY), and add `ChangeWindowMessageFilterEx` only if Kee Vault might run elevated.

### Cited Findings
- **PuTTY's private descriptor:** `ea[0]` REVOKE Everyone (world SID), `ea[1]` GRANT the user SID, `ea[2]` REVOKE the NETWORK SID, via `SetEntriesInAcl`; the pipe also uses `PIPE_REJECT_REMOTE_CLIENTS` — [PuTTY windows/utils/security.c](https://git.tartarus.org/?p=simon/putty.git;a=blob;f=windows/utils/security.c), [named-pipe-server.c](https://git.tartarus.org/?p=simon/putty.git;a=blob;f=windows/named-pipe-server.c)
- **Win32-OpenSSH pipe DACL** gives AU read/write but not create-instance, and identifies the caller with `GetNamedPipeClientProcessId` plus a duplicated process token — [openssh-portable agent.c](https://github.com/PowerShell/openssh-portable/blob/HEAD/contrib/win32/win32compat/ssh-agent/agent.c)
- **KeeAgent** passes the client `Process` from `GetNamedPipeClientProcessId` to its confirm and notification UI. It handles the race where the client has already exited (`ArgumentException` → "OpenSSH pipe client already exited") — [SshAgentLib WindowsOpenSshPipe.cs](https://github.com/dlech/SshAgentLib/blob/HEAD/SshAgentLib/WindowsOpenSshPipe.cs)
- **Bitwarden** resolves the peer PID to a process name for its approval prompt. It implements `session-bind@openssh.com` to tell forwarded requests from local ones, failing closed on unverifiable binds — [bitwarden ssh_agent windows.rs](https://github.com/bitwarden/clients/blob/main/apps/desktop/desktop_native/ssh_agent/src/server/listener/windows.rs), [README](https://github.com/bitwarden/clients/blob/main/apps/desktop/desktop_native/ssh_agent/README.md)
- **UIPI** "prevents messages from being received from a lower-integrity-level sender". `ChangeWindowMessageFilterEx(hwnd, msg, MSGFLT_ALLOW)` lets a window receive a message "even it comes from a lower privileged process" (Windows 7+). Processes at or below low IL cannot change the filter — [Microsoft Learn: ChangeWindowMessageFilterEx](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-changewindowmessagefilterex)
- **PuTTY clients** set the file-mapping owner to the user SID so elevated clients can talk to an unprivileged Pageant. Pageant rejects mappings whose owner is neither the user SID nor the process default SID — [PuTTY windows/agent-client.c](https://git.tartarus.org/?p=simon/putty.git;a=blob;f=windows/agent-client.c), [windows/pageant.c](https://git.tartarus.org/?p=simon/putty.git;a=blob;f=windows/pageant.c)
- **Pipe-name secrecy.** derivepassphrase notes Pageant's pipe name "is a security capability and must be unguessable" — [derivepassphrase](https://git.schokokeks.org/derivepassphrase.git/raw/acdadd63687db5b718f64d2fd6d9d2577f4d1915/windows-ssh-agent-support.md). PuTTY's own comment says the hash is about privacy and still has value even if CryptProtectMemory fails — [PuTTY cryptoapi.c](https://git.tartarus.org/?p=simon/putty.git;a=blob;f=windows/utils/cryptoapi.c)

### Inferences
**Elevated clients.**
- An elevated `ssh.exe` or PuTTY running as the same user has the same user SID, so a user-only DACL admits it. A high-IL writer to a medium-IL pipe is allowed (no-write-up blocks only lower → higher).
- For WM_COPYDATA, UIPI blocks only lower → higher. A normal-IL Kee Vault receives messages from elevated PuTTY fine.
- `ChangeWindowMessageFilterEx` matters only if Kee Vault itself runs elevated, which it should not. Adding it is harmless and is what KeeAgent does.

**AppContainer or low-IL clients** (sandboxed apps) would be denied by a user-SID-only DACL. That is the desired default.

**Approval prompt content.** Show the executable path and name (`QueryFullProcessImageNameW`), the PID and the parent process (for example `git.exe` → `ssh.exe`), and whether the request is forwarded (session-bind).
- For WM_COPYDATA there is no direct PID. `GetWindowThreadProcessId` doesn't apply (the sender has no window), and `InSendMessageEx` doesn't give the PID. The file-mapping name embeds the client's thread id (`PageantRequest%08x`), so `OpenThread` + `GetProcessIdOfThread` can recover the PID best-effort. A malicious client can choose any name, so treat it as a hint, not authentication.
- For Cygwin TCP, map the port to a PID with `GetExtendedTcpTable` and check the owner's user SID.

**PID reuse.** A PID can be recycled between connect and lookup. Open the process handle immediately at connect and keep it, as Win32-OpenSSH does.

**Per-user isolation on multi-session machines** (RDS, fast user switching): `\\.\pipe\openssh-ssh-agent` is a single global name, so only one user session on the machine can own it at a time. Pageant's per-user pipe name and the per-session `Local\` mutex avoid this. This is another reason to also offer a per-user private pipe name.

**Pipe squatting.** If a malicious same-user process created `\\.\pipe\openssh-ssh-agent` first, `FILE_FLAG_FIRST_PIPE_INSTANCE` makes Kee Vault's create fail, so warn the user rather than silently fail.

### Gaps
- I found no official Microsoft documentation this session on the default named-pipe DACL, or on whether `FindWindow` sees message-only windows.
- I did not verify `GetProcessIdOfThread` access rights across integrity levels.

## MSIX packaging constraints (MSIX and zip distributions), AppContainer, and startup at login

### Takeaway
A full-trust (`runFullTrust`) desktop MSIX app is not in an AppContainer and has "direct access to all OS-level IPC mechanisms". Microsoft says full-trust processes can create and use named pipes and file mappings without the same-package restriction. Hidden top-level windows and WM_COPYDATA are ordinary Win32 and unaffected.

Microsoft's IPC page also says packaged-app pipe names "should include `LOCAL\` ... required for MSIX-packaged apps". That is incompatible with the fixed names clients expect (`\\.\pipe\openssh-ssh-agent`, `\\.\pipe\pageant.*`). This conflict must be tested on a real MSIX install before committing. My expectation is that it applies to AppContainer or partial-trust processes, not full trust.

### Cited Findings
- "Because Windows App SDK desktop apps run as full-trust Win32 processes, they have direct access to all OS-level IPC mechanisms. Some mechanisms have additional requirements when apps are packaged with MSIX" (page dated 2026-09-27) — [Microsoft Learn: Interprocess communication](https://learn.microsoft.com/en-us/windows/apps/develop/communication/interprocess-communication)
- Pipes: "By default, named pipes in packaged applications are supported only between processes within the same package, unless a process is full trust ... Named pipes in packaged apps should include `LOCAL\` in the pipe name ... The `LOCAL\` segment scopes the pipe to the caller's login session and is required for MSIX-packaged apps ... Windows App SDK desktop apps run as full-trust processes, so they can create and use named pipes without the same-package restriction." The comparison table lists named pipes as "None for full-trust apps" — [same page](https://learn.microsoft.com/en-us/windows/apps/develop/communication/interprocess-communication)
- Shared memory: "By default, file mappings in packaged applications are supported only between processes within the same package, unless a process is full trust ... Windows App SDK desktop apps run as full-trust processes, so they can create and use shared memory file mappings without restriction" — [same page](https://learn.microsoft.com/en-us/windows/apps/develop/communication/interprocess-communication)
- Loopback for packaged apps "blocked by default" and needs `privateNetworkClientServer` and LoopbackAccessRules. This relates to the Cygwin TCP listener — [same page](https://learn.microsoft.com/en-us/windows/apps/develop/communication/interprocess-communication)

### Inferences
- **`LOCAL\` vs fixed names.** The Microsoft text is internally inconsistent: "required for MSIX-packaged apps" vs "None for full-trust apps". Kee Vault's MSIX is full-trust (Flutter's MSIX uses `runFullTrust`), so `\\.\pipe\openssh-ssh-agent` should be creatable. 1Password and Bitwarden (also full-trust desktop apps) use the fixed name, though whether their Store builds are MSIX was not checked.
  - Validate on a real install: build the unsigned MSIX from `tool/build_desktop.sh windows`, install it, create the pipe, and connect with `ssh-add -l`.
  - Also check that the pipe is not namespace-redirected. Opt-in "Win32 app isolation" / MSIX containerization would change this, so do not opt in.
- **Cygwin TCP listener under MSIX.** The loopback rules above are about AppContainer network isolation. A full-trust process listening on 127.0.0.1 for unpackaged clients (Cygwin ssh) should work, but this should be tested too.
- **Startup at login.** An unpackaged zip build would use `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`. A packaged build should use the `windows.startupTask` manifest extension (user-controllable in Settings → Startup), since MSIX registry writes are virtualized. An agent only helps while Kee Vault runs, so offer "start at login (minimised to tray)", and make clear that keys are served only while the vault is unlocked or after a prompt. (From prior knowledge; not re-verified this session.)
- **Per-user data paths.** Under MSIX, writes to `%LOCALAPPDATA%` may be virtualized to the package's private folder. Cygwin/WSL socket files and any `ssh_config` `Include` snippet must therefore go to a user-visible path, such as `%USERPROFILE%\.ssh\keevault-agent.conf` (as PuTTY's `--openssh-config` does), or clients won't find them. Writes to `%USERPROFILE%\.ssh` (outside AppData) are not virtualized (inference).

### Gaps
- I did not find a first-hand test or report of a full-trust MSIX app creating `\\.\pipe\openssh-ssh-agent`, or of a third-party Pageant window inside MSIX.
- I did not check the `windows.startupTask` details and the MSIX AppData virtualization rules against Microsoft docs this session.
- I did not determine whether 1Password's or Bitwarden's Microsoft Store builds are MSIX and serve the pipe from there.
