# Password-manager SSH agents: comparative survey (as of 4 December 2026)

Scope: 1Password, Bitwarden, Proton Pass, KeePassXC, KeeAgent (KeePass 2 plugin), Strongbox, Secretive (reference for approval UX), Keeper. Dashlane, NordPass, Enpass and LastPass were checked, and no shipped agent was found for them.

How to read these notes: everything under "Cited Findings" comes from the linked source, read during this session (4 Dec 2026). Bitwarden and KeePassXC source code was read on their `main`/`develop` branches on that date. Anything not checked against a source is marked as inference or listed under Gaps. Where a fact came only from a search-result summary and the page itself was not opened, the bullet says "(search summary)".

## Q1. Product by product: release date, platforms, key types, import and generation, item data model, export

### Takeaway
Every vault-backed agent stores the private key as a field of a vault item, and all but KeePassXC also keep the public key and fingerprint on the item. The products split two ways. **1Password, Bitwarden, Keeper, Strongbox and Proton's `pass-cli start` are the agent themselves**: they own the socket or named pipe and sign inside their own process. **KeePassXC, the KeeAgent client mode and `pass-cli load` are clients of the system agent**: they push keys into the OS agent on unlock. Ed25519 and RSA are universal. ECDSA support is uneven, and no product documents FIDO `-sk` keys. The KeePass family (KeeAgent, KeePassXC, Strongbox) shares one interoperable per-entry format: an XML attachment named `KeeAgent.settings`.

### Cited Findings

**1Password**
- Launched 15 March 2022 ("SSH and Git, meet 1Password", Dave Teare blog post) — [1Password blog](https://1password.com/blog/1password-ssh-agent) (search summary). The first release containing the agent was 1Password 8.6.0 on Windows and Linux — [Secfault Security audit report v1.0, 27 Apr 2022, customer-feedback §6.7/6.8](https://bucket.agilebits.com/security/SecfaultSecurity_Report_OP_Security_Assessment_v1.0.pdf)
- Platforms: Mac, Windows and Linux desktop apps. "The 1Password SSH agent doesn't work with Flatpak or Snap Store installations of 1Password." Approval can use Touch ID, Apple Watch, Windows Hello or system authentication — [1Password SSH agent docs](https://www.1password.dev/ssh/agent/)
- Keys must be in the dedicated **SSH Key** item type, Ed25519 or RSA. By default only keys in the built-in Personal, Private or Employee vaults are eligible. Keys in shared or custom vaults need an `agent.toml` override. Archived and deleted items are excluded — [1Password SSH agent docs](https://www.1password.dev/ssh/agent/)
- Generation: Ed25519 (the default suggestion) or RSA 2048/3072/4096. Import accepts the same types in PKCS#1, PKCS#8 or OpenSSH format, encrypted with AES or 3DES (any format) or ChaCha20-Poly1305 (OpenSSH only). The passphrase is entered once at import, and after that the key is protected only by 1Password's encryption. Import works by drag-and-drop or paste — [1Password manage keys](https://www.1password.dev/ssh/manage-keys/)
- Not supported: "Other key lengths and other key types, such as DSA or ECDSA keys", RSA keys with a public exponent below 65537, and "PuTTYgen `.ppk`" files. Keys encrypted with old ciphers such as RC4 may fail — [1Password manage keys](https://www.1password.dev/ssh/manage-keys/)
- The item computes and stores the public key and fingerprint. Export is OpenSSH or PKCS#8 (plus PKCS#1 if the key was imported that way), and a passphrase can be applied to OpenSSH exports only — [1Password manage keys](https://www.1password.dev/ssh/manage-keys/)
- Public keys of eligible keys are stored **unencrypted on disk** so prompts can appear while the app is locked. Key titles are also stored unencrypted, but only if "Display key names when authorizing connections" is on (it is off by default) — [1Password agent security](https://www.1password.dev/ssh/agent/security/)

**Bitwarden**
- Shipped in the 2025.1 release cycle. The German help page gives desktop **2025.1.2** as the minimum version, and Business Wire carried the announcement on **28 Jan 2025** — [Business Wire](https://www.businesswire.com/news/home/20250128318950/en/Bitwarden-Secure-Shell-SSH-Agent-Enhances-Secure-Key-Management-Within-Password-Manager); [Bitwarden release notes](https://bitwarden.com/help/releasenotes/) (search summary)
- The agent runs in the **desktop app only** (Windows, macOS App Store and DMG builds, Linux including Snap and Flatpak). Users point `SSH_AUTH_SOCK` at a socket in the app's data directory. On Windows they must disable the OpenSSH Authentication Agent service because both use the same pipe — [Bitwarden SSH agent help](https://bitwarden.com/help/ssh-agent/)
- Dedicated **SSH key** item type with fields key name, private key, public key and fingerprint. "The key material itself cannot be modified after creation." Folders, master-password re-prompt, notes, attachments and custom fields all apply, and keys can be shared through organisation collections — [Bitwarden About SSH](https://bitwarden.com/help/about-ssh.md)
- API model `SshKeyApi` has exactly `privateKey`, `publicKey` and `keyFingerprint` — [bitwarden/clients libs/common ssh-key.api.ts](https://github.com/bitwarden/clients/blob/main/libs/common/src/vault/models/api/ssh-key.api.ts)
- Import: OpenSSH or PKCS#8 from the clipboard. "imported SSH keys from PuTTy are not compatible." Generation: "Bitwarden can only generate `ED25519` type SSH keys." Items can be created in the desktop app, web app and browser extension. The extension can autofill a public key into sites such as GitHub — [Bitwarden About SSH](https://bitwarden.com/help/about-ssh.md)
- Key types: the help page lists Ed25519 and RSA (SHA-256 and SHA-512 signatures) — [About SSH](https://bitwarden.com/help/about-ssh.md). The current agent README also lists **ECDSA**, and its `Cargo.toml` enables the `p256`/`p384`/`p521` features — [bitwarden/clients ssh_agent README](https://github.com/bitwarden/clients/blob/main/apps/desktop/desktop_native/ssh_agent/README.md). The docs therefore lag the code. A 2024 community thread requesting `ed25519-sk`/`ecdsa-sk` support exists, and no shipped `-sk` support was found — [Bitwarden community](https://community.bitwarden.com/t/support-ssh-key-type-ed25519-sk-and-ecdsa-sk/77325)

**Proton Pass**
- Available on all paid Pass plans except Pass Essentials. It is enabled under desktop app Settings → General → SSH Agent ("Use Proton Pass as SSH agent"), which produces a setup command to paste into a terminal. Windows needs extra steps — [Proton support: SSH agent](https://proton.me/support/ssh-agent)
- Item: **SSH key** item type. Desktop and web capture name, public key, private key, username and host domain. Android and iOS capture name, public key, host and custom fields. **Mobile can generate keys but cannot import them; desktop and web can import but cannot generate** — [Proton support](https://proton.me/support/ssh-agent)
- `pass-cli` key listing shows RSA, Ed25519, ECDSA and DSA. A passphrase-protected key can be imported as-is with a **Hidden custom field** holding the passphrase ("You can name it `Password` or `Passphrase`"; the CLI tries every hidden field) — [pass-cli ssh-agent docs](https://protonpass.github.io/pass-cli/commands/ssh-agent)
- Release date: no launch post found. A spring/summer 2026 roadmap post describes the agent as still rolling out. A vendor page says an independent audit of the CLI was done by Recurity Labs between January and April 2026 — [Proton roadmap](https://proton.me/blog/pass-roadmap-spring-summer-2026); [Proton Pass for Business](https://proton.me/business/pass/secrets-manager) (both search summary)

**Keeper**
- **Keeper Desktop** has a built-in agent (documented under KeeperPAM) on Windows, macOS and Linux. It is turned on under Settings → Developer, and the user picks which keys to expose from a list. It can launch at login. Linux and macOS use a socket in `SSH_AUTH_SOCK`, and Windows uses a named pipe — [Keeper docs: SSH agent](https://docs.keeper.io/keeperpam/privileged-access-manager/ssh-agent)
- Keys can live in `SSH Key`, `Server` or `PAM User` records, in the `Private Key` field (with a `Passphrase` field if encrypted), or as a custom field or file attachment. Accepted formats are PEM, OpenSSH and PKCS#8. No release date is given — [Keeper docs](https://docs.keeper.io/keeperpam/privileged-access-manager/ssh-agent)

**KeePassXC** (KDBX, the closest analogue to Kee Vault)
- "SSH Agent integration does not provide an agent itself but works as a client for any agent implementation that is OpenSSH compatible." It talks to the OpenSSH agent on Linux and macOS (with an override for `SSH_AUTH_SOCK`), and on Windows to Pageant (the default) or OpenSSH for Windows. GnuPG's agent is incompatible "as it does not support removing keys". The old GNOME Keyring agent (before 3.27.92) did not support constraints — [KeePassXC User Guide, SSH Agent](https://keepassxc.org/docs/KeePassXC_UserGuide)
- "KeePassXC only supports keys in the OpenSSH format". PuTTYgen keys must be converted. The key file goes in an **entry attachment** (or an external file path), and the entry's **password field holds the key passphrase**. Keys are generated outside the app with `ssh-keygen` or PuTTYgen — [KeePassXC User Guide](https://keepassxc.org/docs/KeePassXC_UserGuide)
- Per-entry settings are serialised as XML (`<EntrySettings>` with `AllowUseOfSshKey`, `AddAtDatabaseOpen`, `RemoveAtDatabaseClose`, `UseConfirmConstraintWhenAdding`, `UseLifetimeConstraintWhenAdding`, `LifetimeConstraintDuration` (default 600), and `<Location>` with `SelectedType` attachment|file, `AttachmentName`, `SaveAttachmentToTempFile`, `FileName`). They are stored in an entry attachment named **`KeeAgent.settings`** for KeeAgent compatibility — [keepassxc src/sshagent/KeeAgentSettings.cpp](https://github.com/keepassxreboot/keepassxc/blob/develop/src/sshagent/KeeAgentSettings.cpp)

**KeeAgent** (KeePass 2.x plugin by David Lechner)
- "can either act as a stand-alone agent or it can interface with an external agent". Copyright runs 2012–2024. At fetch time the repo had 69 open issues — [dlech/KeeAgent](https://github.com/dlech/KeeAgent)
- Global options: mode Auto/Agent/Client; "Always require confirmation"; a notification on every key use (default on, Windows only); "Unlock all databases when a client sends a request" (default on); a key **selection dialog** when a client lists keys (default off, offered as a fix for servers that refuse more than 6 keys); Cygwin, msysGit and WSL1 socket files; Windows OpenSSH support. Per entry: confirm constraint and lifetime constraint — [KeeAgent options](https://keeagent.readthedocs.io/en/latest/usage/options.html); [KeeAgent Manager](https://keeagent.readthedocs.io/en/latest/usage/keeagent-manager.html)

**Strongbox**
- Pro feature, **KeePass 2.x databases on macOS only**. RSA or Ed25519 in OpenSSH format, and legacy `BEGIN RSA` PEM must be converted first. Keys can be generated in the app ("Generate SSH Key") and exported as OpenSSH, optionally with a passphrase. An entry must be in a searchable group (not the Recycle Bin) and have "Enabled for SSH Agent" switched on — [Strongbox KB](https://strongbox.reamaze.com/kb/ssh-agent/ssh-agent)
- "We use the same KeeAgent.settings XML configuration file stored as an attachment with the entry." Not supported: external key files ("All Keys must be stored within the database"), timed constraints, and add/remove constraints. The socket is `~/Library/Group Containers/group.strongbox.mac.mcguill/agent.sock`, symlinked to `~/.strongbox/agent.sock` for `IdentityAgent` — [Strongbox KB](https://strongbox.reamaze.com/kb/ssh-agent/ssh-agent)

**Secretive** (not a password manager)
- macOS. Keys are generated in the Secure Enclave or used from a smart card such as a YubiKey. They are **non-exportable by design** ("it's impossible to export them") and so cannot be backed up or moved to a new Mac. Keychain restricts reads to the creating bundle ID. Since v3.0, releases carry GitHub Artifact Attestations — [maxgoedjen/secretive](https://github.com/maxgoedjen/secretive)

**Dashlane, NordPass, Enpass, LastPass**
- An extended search found no evidence that any of them has an SSH agent — [web search, Dec 2026](https://www.techrepublic.com/article/enterprise-password-managers/) (roundup sources only)

### Inferences
- A dedicated "SSH key" item type with private key, public key and fingerprint is the industry norm (1Password, Bitwarden, Proton, Keeper). The KeePass world puts the key in an attachment and the passphrase in the password field instead. Kee Vault could make both readable: keep the KeeAgent attachment convention so KDBX files round-trip with KeePassXC, KeeAgent and Strongbox, and present it in the UI as a first-class "SSH key" entry.
- No product documents FIDO/U2F `-sk` keys. Such keys need the hardware token to sign, so a password manager adds little for them. Supporting them would make Kee Vault unusually broad, not a gap it needs to close to match others.
- The gap in Proton's mobile and desktop key handling suggests in-app generation and import should both be available on every platform the vault UI runs on.

### Gaps
- KeePassXC's first release with SSH agent integration (believed to be about 2.2/2.3, 2017) was not verified.
- Strongbox's and Keeper's release dates were not found.
- Whether Bitwarden's help page has been updated for ECDSA was not determined beyond the conflict noted above.
- No current source confirmed whether 1Password supports ECDSA as of Dec 2026 (the docs still say no).

## Q2. Approval UX, remembered decisions and lock-state behaviour

### Takeaway
1Password set the reference model: approval per key, per application (process tree), remembered until lock or quit or for a configurable time, with alternative scopes (per terminal session, per request, all apps). Bitwarden uses a simpler three-way setting (Always / Never / Remember until lock) and keys remembered decisions by **local vs forwarded plus the server's host-key fingerprint**. The common behaviour when locked is: answer list requests, and on a sign request prompt to unlock rather than fail.

### Cited Findings
- **1Password scopes:** (1) per key, per application (the default; covers the app and its subprocesses); (2) per key, per application, per terminal session (each tab approves separately); (3) per key, per request (no session); (4) per key, for all processes, via "Approve for all applications" ("Access is only restricted by file permissions on the agent socket or named pipe"). An approval lasts "until 1Password locks or quits, or for the amount of time set in the options you've configured" (example: 4 hours) — [1Password agent security](https://www.1password.dev/ssh/agent/security/)
- 1Password's prompt shows the requesting process and the key, by name only if "Display key names" is on, otherwise as a truncated fingerprint. While locked the agent still prompts, and a remembered timed approval means the user is only asked to unlock. "The SSH agent doesn't keep your private keys in memory when 1Password is locked, only your authorization." — [1Password agent security](https://www.1password.dev/ssh/agent/security/)
- **Bitwarden** has one setting, "Ask for authorization when using SSH agent", with values `always`, `never` and `rememberUntilLock` — [ssh-agent-setting.ts](https://github.com/bitwarden/clients/blob/main/apps/desktop/src/autofill/models/ssh-agent-setting.ts)
- Bitwarden's remembered approvals are a map from cipher ID to a set of keys: `forwarded:<hostfp>`, `local:<hostfp>` or `local` (for signing with no host, such as git signing). They are cleared whenever the vault is not unlocked and on account switch. Before prompting, the app focuses its window and shows a dialog with the cipher name, the application (or "unknown application"), whether the request is forwarded, and the SSHSIG namespace. If the vault is locked it shows "unlock required" and waits **60 s** for an unlock before failing. A sign request for a key no longer in the active vault is refused — [ssh-agent.service.ts](https://github.com/bitwarden/clients/blob/main/apps/desktop/src/autofill/services/ssh-agent.service.ts)
- Bitwarden's lock-state table: logged out, agent not running; locked before first unlock, lists work and signing prompts to unlock; locked after unlock, "Prompts to unlock vault, then prompts to authorize"; unlocked, everything works — [Bitwarden SSH agent help](https://bitwarden.com/help/ssh-agent/). Keys stay in the agent's in-memory **encrypted** keystore across vault lock "so `ssh-add -L` still works locked". The auth policy allows list once the keystore is initialised, and otherwise asks for list approval (the before-first-unlock case) — [ssh-agent.service.ts](https://github.com/bitwarden/clients/blob/main/apps/desktop/src/autofill/services/ssh-agent.service.ts); [authorization.rs](https://github.com/bitwarden/clients/blob/main/apps/desktop/desktop_native/ssh_agent/src/authorization.rs)
- Bitwarden identifies the requesting process from the socket peer's PID: `proc_pidpath` on macOS (which works in the App Store sandbox), otherwise `sysinfo`. It shows the **basename** only, and notes the name is "often unavailable in sandboxed environments" — [peer_info.rs](https://github.com/bitwarden/clients/blob/main/apps/desktop/desktop_native/ssh_agent/src/server/peer_info.rs); [auth_policy.rs](https://github.com/bitwarden/clients/blob/main/apps/desktop/desktop_native/ssh_agent/src/server/auth_policy.rs)
- Users complain about Bitwarden prompting on every scripted SSH command, and that the forwarding warning prompt is never remembered — [community thread 84243](https://community.bitwarden.com/t/ssh-agent-bitwarden-always-asks-authorization-when-script-uses-a-ssh-command-how-to-not-ask-every-time/84243); [community thread 80435](https://community.bitwarden.com/t/ssh-agent-dont-prompt-for-authorization-when-vault-is-unlocked/80435?page=2) (search summaries)
- **Keeper**: an authorization dialog names the key, with Authorize and "Don't ask again" for that key. Windows shows an "Allow Access" dialog instead. Keys are available "while the vault is unlocked" — [Keeper docs](https://docs.keeper.io/keeperpam/privileged-access-manager/ssh-agent)
- **Strongbox**: approval is required for each use by default and shows the requesting process and key. If approval is turned off, keys are available while the database is unlocked. It recommends auto-lock instead of timed constraints — [Strongbox KB](https://strongbox.reamaze.com/kb/ssh-agent/ssh-agent)
- **KeeAgent**: optional global "Always confirm" and per-entry confirm. The default "Unlock all databases when a client sends a request" opens the KeePass unlock dialog when a client connects — [KeeAgent options](https://keeagent.readthedocs.io/en/latest/usage/options.html)
- **KeePassXC**: confirmation is the OpenSSH `confirm` constraint, so the **system agent** asks through `SSH_ASKPASS`. On systems without an askpass helper the confirmation fails silently, and toggling the checkbox does not update keys already loaded — [blog: KeePassXC SSH signing "agent refused"](https://matheus-sbs.pages.dev/til/keepassxc-ssh-signing-agent-refused) (search summary)
- **Proton pass-cli**: the docs describe no approval prompt. Keys are rescanned every 3600 s by default. Keys removed with `ssh-add -D` come back at the next refresh. The daemon "uses the credentials already stored in your system keychain" — [pass-cli ssh-agent](https://protonpass.github.io/pass-cli/commands/ssh-agent). The desktop agent unlocks key access when the vault is unlocked, and its prompts are not documented — [Proton support](https://proton.me/support/ssh-agent)
- **Secretive**: notifies "whenever your keys are accessed", and each key can require Touch ID or Apple Watch before use — [Secretive README](https://github.com/maxgoedjen/secretive)

### Inferences
- A competitive default is 1Password's: approve per key and per requesting application, remember until lock, with a stricter "every request" mode. The cache key should include the **destination host-key fingerprint and the forwarded flag** (Bitwarden's idea) so that approving `git push` locally does not silently approve a forwarded request on a server.
- "Prompt to unlock" beats "fail" when locked. A bounded wait (Bitwarden's 60 s) prevents hung SSH clients.
- Answering list requests while locked needs public keys stored outside the encrypted vault. 1Password stores them unencrypted on disk, and Bitwarden keeps them in memory only, after first unlock. For Kee Vault the safer choice is to keep them only in process memory after first unlock, and before first unlock either ask for an unlock on list (Bitwarden's before-first-unlock path) or return an empty list.
- An approve-all-processes option weakens the model to "anything running as this user". If offered at all, it should be off by default and clearly labelled.

### Gaps
- Whether 1Password identifies a process by its process tree, by code signature, or by both was not documented on the pages read.
- Secretive's current process identification and approval-memory options (believed to have expanded in v3.x) were not verified. The README read did not describe them.

## Q3. Which keys the agent offers: MaxAuthTries=6, per-host selection and configuration

### Takeaway
Every vault agent hits OpenSSH servers' default `MaxAuthTries` of 6. The fixes, from weakest to strongest: tell the user to use `IdentityFile <pubkey>` plus `IdentitiesOnly yes` (Bitwarden, Strongbox, Proton); order and limit the offered keys (1Password `agent.toml`, Keeper's key picker and move-to-top); map hosts to keys in the app (1Password SSH Bookmarks); ask the user which key when a client lists (KeeAgent's selection dialog).

### Cited Findings
- 1Password: "If you have more than six SSH keys available in the agent", edit `~/.ssh/config` or use **SSH Bookmarks** to match keys to hosts — [1Password SSH agent](https://www.1password.dev/ssh/agent/)
- 1Password `agent.toml` lives at `~/.config/1Password/ssh/agent.toml` (Windows: `%LOCALAPPDATA%/1Password/config/ssh/agent.toml`) and is **not synced**. It is a list of `[[ssh-keys]]` sections with `item`, `vault` and `account` filters combined with AND. Section order sets the order keys are offered, to "minimize the number of authentication attempts". The file's mere existence (even empty) replaces the defaults. A syntax error **stops the agent** and shows the error in Developer settings. A section that matches nothing is ignored — [1Password agent config](https://www.1password.dev/ssh/agent/config/)
- Bitwarden: "the agent tries each vault key until one succeeds", and per-host selection is not supported. Its workaround is `IdentityFile`. Keys cannot be added, removed or constrained with `ssh-add` — [About SSH](https://bitwarden.com/help/about-ssh.md). The community thread "SSH-agent: allow specifying/limiting private key offers" is a long-running request — [Bitwarden community 79954](https://community.bitwarden.com/t/ssh-agent-allow-specifying-limiting-private-key-offers/79954) (search summary)
- Keeper: "6 keys" is an OpenSSH limit it can't change. It moves a tunnel's key to the top of the list, and the user chooses which keys to expose — [Keeper docs](https://docs.keeper.io/keeperpam/privileged-access-manager/ssh-agent)
- Strongbox: "most SSH servers will only let you try 6 different keys". It advises a per-host `IdentityFile` pointing at the `.pub` file with `IdentitiesOnly yes`, and notes that `IdentityAgent` can be scoped per host — [Strongbox KB](https://strongbox.reamaze.com/kb/ssh-agent/ssh-agent)
- Proton: "Many loaded keys" can exceed server limits and break `ssh-copy-id`. The workaround is `-o PreferredAuthentications=password -o PubkeyAuthentication=no`. Vault scoping uses `--vault-name` / `--share-id` — [pass-cli ssh-agent](https://protonpass.github.io/pass-cli/commands/ssh-agent)
- KeeAgent offers an optional selection dialog when a client asks for the key list, which "can help with servers that refuse connections when more than 6 keys are loaded" — [KeeAgent options](https://keeagent.readthedocs.io/en/latest/usage/options.html)
- Proton's item model has a **host** field (on desktop and mobile) — [Proton support](https://proton.me/support/ssh-agent). Bitwarden users point out that agents receive no hostname when listing keys — [Bitwarden community 79954](https://community.bitwarden.com/t/ssh-agent-allow-specifying-limiting-private-key-offers/79954) (search summary)
- Bitwarden warns that if its agent is unavailable the SSH client may silently fall back to a native agent, and that with "Never" or "Remember until lock" nothing shows which agent answered — [About SSH](https://bitwarden.com/help/about-ssh.md)

### Inferences
- With `session-bind@openssh.com` (OpenSSH 8.9+) the agent *does* learn the destination host key, but only on the connection, after the list request has already been answered on that same connection in OpenSSH's flow. Per-host key ordering therefore cannot rely on it alone. A host-to-key mapping stored per entry, from which the app generates an `~/.ssh/config` snippet (`Host`, `IdentityFile <exported .pub>`, `IdentitiesOnly yes`, `IdentityAgent`), is the robust approach. Proton's "host" field and 1Password's Bookmarks are steps in this direction.
- Kee Vault should let users choose per entry whether a key is offered (KeePassXC's `AllowUseOfSshKey`/`AddAtDatabaseOpen` already encode this) and should order keys deterministically. An invalid configuration should not take the agent down silently, as 1Password's does.
- Exporting public key files to `~/.ssh` (or a Kee Vault folder) is a cheap, high-value helper, because every vendor's 6-key workaround depends on public key files on disk.

### Gaps
- 1Password SSH Bookmarks and 1Password's `~/.ssh/config` generation were not read in detail. The only source here is the line on the agent page.
- Whether OpenSSH sends session-bind before or after the identities request was not verified against OpenSSH source in this session.

## Q4. Agent forwarding, session-bind, git commit signing and SSHSIG namespaces

### Takeaway
Bitwarden is the only product found that verifies `session-bind@openssh.com`, uses it to label requests as forwarded and to scope approvals by host, and fails closed when the bind is bad. 1Password's forwarding docs describe no session-bind and admit that one approval covers the whole remote environment. Git signing works with all of them through `gpg.format=ssh`. 1Password ships a dedicated signer (`op-ssh-sign`), and Bitwarden shows the SSHSIG namespace in its prompt.

### Cited Findings
- Bitwarden supports `session-bind@openssh.com` with Ed25519, RSA (`rsa-sha2-256/512`) and ECDSA P-256/384/521 host keys, and verifies the host's signature over the session ID. "A session-bind that is malformed, fails verification, or uses an unsupported host key type closes the connection, so requests on it are never treated as local." Host **certificates** (`*-cert-v01@openssh.com`) are not supported, so agent auth to `@cert-authority` hosts fails, "intentional fail-closed behavior: these connections were previously served as local, which bypassed the forwarded-host approval" — [Bitwarden ssh_agent README](https://github.com/bitwarden/clients/blob/main/apps/desktop/desktop_native/ssh_agent/README.md)
- Bitwarden's `session_bind.rs` also rejects trailing data and a signature algorithm that doesn't match the key, and a later bind cannot unset `is_forwarding` ("subsequent session bind extensions can't unset is_forwarding") — [session_bind.rs](https://github.com/bitwarden/clients/blob/main/apps/desktop/desktop_native/ssh_agent/src/server/session_bind.rs)
- Bitwarden's `SignRequest` carries an optional parsed SSHSIG `namespace` ("For authentications to a server, this is `None`") and a `ConnectionContext` with the process name and session-bind context (`is_forwarding`, `host_fingerprint`) — [auth_policy.rs](https://github.com/bitwarden/clients/blob/main/apps/desktop/desktop_native/ssh_agent/src/server/auth_policy.rs). The approval dialog is passed the namespace and the forwarding flag — [ssh-agent.service.ts](https://github.com/bitwarden/clients/blob/main/apps/desktop/src/autofill/services/ssh-agent.service.ts)
- 1Password forwarding: "authorize the request with biometrics without your private keys ever leaving the local 1Password process". But once a key is approved, "any new connection made within the remote environment using the same key is also authorized", and for IDEs "the entire IDE will be authorized". 1Password recommends `ForwardAgent yes` only for specific trusted hosts, never `Host *`. Windows users are pointed to the WSL integration. `op-ssh-sign` switches to the forwarded socket when `SSH_AUTH_SOCK` and `SSH_TTY` are both set — [1Password agent forwarding](https://www.1password.dev/ssh/agent/forwarding/)
- 1Password git signing: set `gpg.format=ssh` and `gpg.ssh.program` to its signer (macOS: `/Applications/1Password.app/Contents/MacOS/op-ssh-sign`), so `SSH_AUTH_SOCK` isn't needed. Signing asks for authorization like an unlock (Touch ID or Windows Hello). Requires Git 2.34+. The app's "Configure Commit Signing" writes the config — [1Password git signing](https://www.1password.dev/ssh/git-commit-signing/)
- Bitwarden git signing: Git 2.34+, OpenSSH 8.8+, `gpg.format=ssh`, `user.signingkey`, `commit.gpgsign`, and `gpg.ssh.allowedSignersFile` for verification. On Windows, `core.sshCommand`/`gpg.ssh.program` may need to point at Microsoft's OpenSSH — [Bitwarden SSH agent help](https://bitwarden.com/help/ssh-agent/)
- Strongbox: git ignores `IdentityAgent` for signing, so `SSH_AUTH_SOCK` must point at Strongbox. Strongbox provides a LaunchAgent plist to set it for GUI apps — [Strongbox KB](https://strongbox.reamaze.com/kb/ssh-agent/ssh-agent)
- A third-party blog says 1Password's agent lacks destination constraints ("It needs an agent that supports constraints, and 1Password's SSH agent doesn't") and recommends filtering tools such as ssh-agent-filter. It recalls the Matrix.org breach, where an attacker hijacked a forwarded agent on a build host — [Kim's blog: SSH agent forwarding is dangerous](https://kimhq.net/blog/secure-ssh-agent-forwarding/) (search summary)

### Inferences
- Best practice for Kee Vault: implement and verify session-bind, show "Forwarded from <host fingerprint>" (and the known-hosts name if one can be resolved locally) in the prompt, never treat an unverifiable bind as local, and never let a remembered local approval satisfy a forwarded request.
- Parse SSHSIG requests (the data begins with the `SSHSIG` magic) and show the namespace ("git", "file", or a custom one) so the user can tell a commit signature from a login. This also blocks a "sign this login challenge" request disguised as a git signature, and the reverse. Optionally restrict particular keys to signing only or to auth only.
- A small `kee-ssh-sign`-style helper is optional. The Bitwarden and Strongbox experience shows that pointing `SSH_AUTH_SOCK` at the agent is enough for signing. The main cost is the macOS GUI-app environment (LaunchAgent).

### Gaps
- No source confirmed whether 1Password now uses session-bind internally (its forwarding docs are silent).
- OpenSSH-native destination constraints (`ssh-add -h`) as used by KeePassXC and the system agent were not researched here.

## Q5. Known security incidents, audits, criticisms and design flaws

### Takeaway
No public CVE or exploited incident specific to a password-manager SSH agent was found. The substantive material is (a) 1Password's 2022 pre-release audit, which found that **PID-based peer identification can be fooled through fd passing and PID reuse** and that **unauthenticated key titles can mislead the prompt**, and (b) Bitwarden's own fixed fail-open handling of host certificates in session-bind. The recurring operational problems are socket and named-pipe conflicts between agents and silent fallback to another agent.

### Cited Findings
- Secfault Security assessed the 1Password CLI and SSH agent between 14 Feb and 1 Mar 2022 (15 person-days). Final report 27 Apr 2022. Its summary: "One of the more severe issues might allow sufficiently-privileged local attackers to trick the user into granting SSH agent authorization for malicious processes" — [Secfault report](https://bucket.agilebits.com/security/SecfaultSecurity_Report_OP_Security_Assessment_v1.0.pdf)
- Finding 4.2.1, "Insufficient Peer Verification on Unix Sockets" (Design, exploitability Medium, impact High): the agent identified the peer by `SO_PEERCRED` PID, but a socket fd can be passed to another process and outlives the opener. An attacker holds such connections, waits for an **approved process to reuse the PID**, then signs under that approval. A PoC was demonstrated. The recommended fix was to record the peer's **process start time** at connect and abort if it changes. AgileBits fixed it in 8.6.0 for Linux, the first agent release — [Secfault report §4.2.1, §6.8](https://bucket.agilebits.com/security/SecfaultSecurity_Report_OP_Security_Assessment_v1.0.pdf)
- Finding 4.1.7, a ToCToU in Windows named-pipe peer verification (`GetNamedPipeClientProcessId` → `QueryFullProcessImageNameW` → Authenticode check), concerned the CLI-to-app pipe and was fixed in 8.6.0 for Windows — [Secfault report §4.1.7, §6.7](https://bucket.agilebits.com/security/SecfaultSecurity_Report_OP_Security_Assessment_v1.0.pdf)
- Finding 4.2.2 and observations 5.1–5.4: plaintext key titles shown in the prompt can be changed by anyone who can write to the local database. AgileBits largely did not accept this under its threat model. Keys with duplicate titles were allowed; the auditors recommended uniqueness and a vault-name prefix. The auditors suggested checking the title shown against the decrypted title before signing. The **private key could be copied in plaintext, including via the web print view**; they recommended passphrase-wrapped export by default. And the agent **prompted for an unknown key** (showing only a fingerprint), which could confuse users — [Secfault report §4.2.2, §5.1–5.4, §6.9](https://bucket.agilebits.com/security/SecfaultSecurity_Report_OP_Security_Assessment_v1.0.pdf)
- Bitwarden previously treated connections with host-certificate session-binds as local, "which bypassed the forwarded-host approval". It now fails closed — [Bitwarden ssh_agent README](https://github.com/bitwarden/clients/blob/main/apps/desktop/desktop_native/ssh_agent/README.md)
- Bitwarden documents a risk of silent fallback to a native agent — [About SSH](https://bitwarden.com/help/about-ssh.md). Users report Bitwarden claiming the Windows `openssh-ssh-agent` pipe even with the feature off, which breaks 1Password's agent — [Bitwarden community "Cannot disable SSH Agent"](https://community.bitwarden.com/t/cannot-disable-ssh-agent/80176) (search summary)
- 1Password's own caveat: with "approve for all applications", "Access is only restricted by file permissions on the agent socket or named pipe" — [1Password agent security](https://www.1password.dev/ssh/agent/security/)
- A general caution: identifying an agent by process name can be evaded by renaming a binary. Binding to PID plus start time is recommended — [DEV Community: process-tree agent detection](https://dev.to/jaspernoboxdev/how-we-built-process-tree-agent-detection-2pgg) (search summary)
- Client-mode design risk: KeePassXC's confirmation depends on the system agent's `SSH_ASKPASS`. It fails silently when absent, and changing settings doesn't update keys already loaded — [blog](https://matheus-sbs.pages.dev/til/keepassxc-ssh-signing-agent-refused) (search summary). gpg-agent cannot remove keys, so KeePassXC cannot manage key lifetime with it — [KeePassXC User Guide](https://keepassxc.org/docs/KeePassXC_UserGuide)
- Proton's agent re-adds keys every refresh, so `ssh-add -D` does not stick — [pass-cli ssh-agent](https://protonpass.github.io/pass-cli/commands/ssh-agent)

### Inferences
- Lessons for Kee Vault:
  - Identify peers by PID **plus process start time** (or a pidfd on Linux) and re-check on every request.
  - Show the full executable path, not only a basename that can be spoofed.
  - Never prompt for a key the agent does not hold: refuse it.
  - Make key labels in the prompt unambiguous (title plus group or vault, plus fingerprint).
  - Wrap plaintext private-key export behind a deliberate step, with passphrase export as the default.
  - Fail closed on any session-bind anomaly.
  - Detect and warn about socket or pipe conflicts instead of silently failing.
- Being the agent (owning the socket) gives Kee Vault control over prompts and approvals. Pushing keys into the system agent (KeePassXC style) gives up both and depends on askpass, which is the main reason to prefer the agent model on desktop.

### Gaps
- No public third-party audits of Bitwarden's, Proton's or Keeper's SSH agents were found (the Proton CLI audit is vendor-reported, not read).
- No CVEs for any of these agents were found. This is absence of evidence from searches, not proof.

## Q6. Architectures of the open implementations (Bitwarden, KeePassXC, Strongbox, KeeAgent, Proton CLI)

### Takeaway
Bitwarden is a native Rust agent server inside the Electron desktop app, with UI approvals over N-API and IPC. KeePassXC, the KeeAgent client mode and Proton's `pass-cli ssh-agent load` are clients of the system agent, using OpenSSH constraints. Strongbox and KeeAgent's agent mode are their own agents speaking the KDBX-native `KeeAgent.settings` convention. For a Flutter app, Bitwarden's split (a native agent core with an approval interface, and the vault UI supplying keys and decisions) maps directly onto a Dart-side policy plus a platform transport.

### Cited Findings
- Bitwarden: "primarily implemented in the Rust language, as a server that accepts ssh client connections over the SSH Agent protocol. This server interfaces with the Desktop UI through napi bindings and the Electron services." The Electron renderer and main processes communicate over Electron IPC, and main talks to the Rust `ApprovalRequester` over Node-API. "The Electron app replaces the keys in the agent's keystore when there are vault changes to SSH key items." Each client connection is handled in its own thread or task — [Bitwarden ssh_agent README](https://github.com/bitwarden/clients/blob/main/apps/desktop/desktop_native/ssh_agent/README.md)
- Bitwarden's module layout: `server/` (listener with `unix.rs` and `windows.rs`, `connection.rs`, `protocol.rs`, `session_bind.rs`, `peer_info.rs`, the `auth_policy.rs` trait), `storage/` (`keystore.rs` with an `InMemoryEncryptedKeyStore`, and `keydata.rs`, which parses **OpenSSH PEM** private keys and skips unparseable ones), `approval.rs` (the `ApprovalRequester` trait with `request_sign_approval` and `request_list_approval`, plus `Timeout`/`HandlerFailed` errors), and `authorization.rs` (`BitwardenAuthPolicy`: allow list once initialised; **always** delegate sign to the approver, which applies the user's prompt setting) — [repo tree](https://github.com/bitwarden/clients/tree/main/apps/desktop/desktop_native/ssh_agent); [authorization.rs](https://github.com/bitwarden/clients/blob/main/apps/desktop/desktop_native/ssh_agent/src/authorization.rs); [keydata.rs](https://github.com/bitwarden/clients/blob/main/apps/desktop/desktop_native/ssh_agent/src/storage/keydata.rs)
- Bitwarden crates: `ssh-key` 0.6.7 (with encryption, ed25519, p256/384/521 and rsa features), `rsa` 0.9.6, `tokio`, `sysinfo`, a `secure_memory` crate, and the `windows` crate (`Win32_System_Pipes`) on Windows. `ssh-agent-lib` is **not** a dependency of the current crate — [Cargo.toml](https://github.com/bitwarden/clients/blob/main/apps/desktop/desktop_native/ssh_agent/Cargo.toml)
- Bitwarden transports: a Unix socket on macOS and Linux (users set `SSH_AUTH_SOCK`), and on Windows the OpenSSH named pipe (the system service must be disabled) — [Bitwarden SSH agent help](https://bitwarden.com/help/ssh-agent/). WSL is not supported natively, and "Native Support for SSH Agent in WSL" is an open request — [Bitwarden community 83831](https://community.bitwarden.com/t/ssh-agent-native-support-for-ssh-agent-in-wsl/83831) (search summary)
- KeePassXC adds keys to the system agent according to `AddAtDatabaseOpen` and removes them according to `RemoveAtDatabaseClose`, with optional confirm and lifetime constraints. A key can be loaded by hand from the entry context menu. A key file can come from an attachment (optionally written to a temp file) or an external path with environment-variable substitution — [KeePassXC User Guide](https://keepassxc.org/docs/KeePassXC_UserGuide); [KeeAgentSettings.cpp](https://github.com/keepassxreboot/keepassxc/blob/develop/src/sshagent/KeeAgentSettings.cpp)
- KeeAgent: agent and client modes; transports are Pageant, Cygwin, msysGit, WSL1 and Windows OpenSSH; depends on the `SshAgentLib` submodule — [dlech/KeeAgent](https://github.com/dlech/KeeAgent); [KeeAgent options](https://keeagent.readthedocs.io/en/latest/usage/options.html)
- Strongbox is its own agent (a macOS group-container socket) using `KeeAgent.settings` and in-database keys only — [Strongbox KB](https://strongbox.reamaze.com/kb/ssh-agent/ssh-agent)
- Proton `pass-cli`: `ssh-agent load` (push into an existing agent; skips keys already loaded), `start` (its own agent, socket `~/.ssh/proton-pass-agent.sock`; on **Windows always `\\.\pipe\openssh-ssh-agent`**), and `daemon start|status|stop` (detached, with a PID file). `--create-new-identities` (since v1.3.0) **saves keys added with `ssh-add` into a vault**, titled from the comment or fingerprint. Only some `ssh-add` operations are supported — [pass-cli ssh-agent](https://protonpass.github.io/pass-cli/commands/ssh-agent)

### Inferences
- An architecture for Kee Vault that mirrors Bitwarden's:
  - The transport (Unix socket, Windows named pipe) and the peer lookup live in native code, or in Dart `dart:io` for Unix sockets.
  - The protocol parser, session-bind verification and SSHSIG parsing are pure Dart and unit-testable (Kee Vault already does golden and vector tests for KPRPC).
  - The policy (list/sign approval, remembered decisions) lives in a cubit.
  - Decrypted keys are held only while unlocked, or encrypted in memory under a session key if list-while-locked is wanted.
- Kee Vault already runs a loopback WebSocket server with SRP pairing for the Kee browser extension (KPRPC). The SSH agent is a second local IPC surface with similar concerns: per-OS transport, peer identification, single instance, and "never log payloads". It can reuse the same desktop-only capability gating (`PlatformCapabilities`).
- Proton's `--create-new-identities` (keys added with `ssh-add` are captured into the vault) is a novel onboarding path worth considering, with a confirmation step.

### Gaps
- Strongbox's internals (closed source) and Keeper's are unknown.
- The details of Bitwarden's `InMemoryEncryptedKeyStore` (which cipher, where the key is held) were not read.

## Q7. What users ask for most (feature requests and issue trackers)

### Takeaway
The recurring requests across products are: control over which keys are offered per host or vault (the 6-key problem), WSL support on Windows, an agent without the GUI (CLI or headless), support for multiple accounts or vaults, fewer prompts for scripts (remembering decisions), hardware `-sk` keys, and coexisting with other agents on the Windows pipe.

### Cited Findings
- Bitwarden: "SSH-agent: allow specifying/limiting private key offers" (a long thread) — [community 79954](https://community.bitwarden.com/t/ssh-agent-allow-specifying-limiting-private-key-offers/79954); "SSH Agent: Native Support for SSH Agent in WSL" (last activity 4 Feb 2026, unresolved) — [community 83831](https://community.bitwarden.com/t/ssh-agent-native-support-for-ssh-agent-in-wsl/83831); "SSH Agent support in CLI (bw) — unlock and serve SSH keys without Desktop app" — [community 94250](https://community.bitwarden.com/t/ssh-agent-support-in-cli-bw-unlock-and-serve-ssh-keys-without-desktop-app/94250); "Specify a Bitwarden account for the SSH agent when using multiple accounts" — [community 96234](https://community.bitwarden.com/t/specify-a-bitwarden-account-for-the-ssh-agent-when-using-multiple-accounts/96234); a request for an SSH_ASKPASS implementation — [community 82396](https://community.bitwarden.com/t/bitwarden-ssh-agent-implement-ssh-askpass-feature/82396); a request for `ed25519-sk`/`ecdsa-sk` — [community 77325](https://community.bitwarden.com/t/support-ssh-key-type-ed25519-sk-and-ecdsa-sk/77325); and complaints about prompting on every scripted SSH command — [community 84243](https://community.bitwarden.com/t/ssh-agent-bitwarden-always-asks-authorization-when-script-uses-a-ssh-command-how-to-not-ask-every-time/84243) (all search summaries)
- Bitwarden's multi-account behaviour: only the active account's keys are loaded, and the Enable setting is global — [About SSH](https://bitwarden.com/help/about-ssh.md)
- 1Password community threads on WSL2 and on Mac minis without biometrics (prompt fallback) — [1Password community: SSH and WSL2](https://www.1password.community/developers-69/ssh-and-wsl2-20006); [1Password community: Mac mini without biometrics](https://www.1password.community/developers-69/cannot-use-1password-ssh-agent-from-a-mac-mini-without-biometrics-20015) (search summaries). 1Password's forwarding docs point Windows users to its WSL integration — [1Password forwarding](https://www.1password.dev/ssh/agent/forwarding/)
- KeePassXC users bridge to WSL with third-party relays (wsl-ssh-agent, npiperelay) — [mendhak: WSL2 + KeePassXC SSH](https://code.mendhak.com/wsl2-keepassxc-ssh/) (search summary). A Flatpak socket-visibility bug was fixed by a PR — [flathub/org.keepassxc.KeePassXC#117](https://github.com/flathub/org.keepassxc.KeePassXC/issues/117) (search summary). A third-party proxy exists to trigger KeePassXC unlock via Touch ID when an SSH request arrives, suggesting demand for "prompt to unlock" — [PyPI keepassxc-ssh-agent](https://pypi.org/project/keepassxc-ssh-agent/) (search summary)
- Windows pipe contention between agents (Bitwarden vs 1Password) — [Bitwarden community 80176](https://community.bitwarden.com/t/cannot-disable-ssh-agent/80176) (search summary)

### Inferences
- These are the minimum requirements to compete:
  - Per-key enable/disable with deterministic ordering, and per-host mapping with a config helper.
  - A prompt-to-unlock path.
  - "Remember for this app until lock".
  - A Windows OpenSSH pipe that detects conflicts.
  - Documented WSL bridging (or a built-in relay).
- Headless and CLI use and `-sk` keys are differentiators, not table stakes.

### Gaps
- KeePassXC's GitHub issue tracker was not searched directly (the search tools returned guides, not issues). Its most-upvoted SSH requests are not quantified here.
- No vote counts were obtained for any request.

## Q8. Lessons and best practices for a Kee Vault 2 SSH agent

### Takeaway
To compete, Kee Vault should be its own agent (not a client of the system agent) on desktop. It should store keys interoperably in KDBX (the `KeeAgent.settings` convention), approve per key and per application with decisions remembered until lock and scoped by local vs forwarded host, verify session-bind and fail closed, show SSHSIG namespaces, identify peers robustly (PID plus start time), and solve the 6-key problem with per-entry enablement, ordering and generated `~/.ssh/config` snippets.

### Cited Findings
- The approval-scope model and remember-until-lock behaviour — [1Password agent security](https://www.1password.dev/ssh/agent/security/)
- Host- and forwarding-scoped remembered approvals, cleared on lock and account switch — [Bitwarden ssh-agent.service.ts](https://github.com/bitwarden/clients/blob/main/apps/desktop/src/autofill/services/ssh-agent.service.ts)
- Fail-closed session-bind verification — [Bitwarden ssh_agent README](https://github.com/bitwarden/clients/blob/main/apps/desktop/desktop_native/ssh_agent/README.md)
- PID plus start-time peer verification, refusing unknown keys, unambiguous labels and wrapped export — [Secfault report](https://bucket.agilebits.com/security/SecfaultSecurity_Report_OP_Security_Assessment_v1.0.pdf)
- KDBX interoperability through the `KeeAgent.settings` attachment, shared by KeePassXC, Strongbox and KeeAgent — [KeeAgentSettings.cpp](https://github.com/keepassxreboot/keepassxc/blob/develop/src/sshagent/KeeAgentSettings.cpp); [Strongbox KB](https://strongbox.reamaze.com/kb/ssh-agent/ssh-agent)
- Ordering and limiting keys (`agent.toml`), key picker (KeeAgent), `IdentitiesOnly` guidance (Strongbox, Bitwarden) — [1Password agent config](https://www.1password.dev/ssh/agent/config/); [KeeAgent options](https://keeagent.readthedocs.io/en/latest/usage/options.html); [Strongbox KB](https://strongbox.reamaze.com/kb/ssh-agent/ssh-agent)
- Notifications on every key use — [Secretive](https://github.com/maxgoedjen/secretive); [KeeAgent options](https://keeagent.readthedocs.io/en/latest/usage/options.html)

### Inferences
- **Storage**:
  - Read and write `KeeAgent.settings` and attachment-held OpenSSH keys, with the passphrase in the password field, for round-trips with KeePassXC, KeeAgent and Strongbox.
  - Also accept a key pasted into a protected custom field. This would be a Kee Vault extension, ideally mirrored into the attachment convention for compatibility.
  - Store the public key and fingerprint for display.
  - Import OpenSSH, PKCS#1 and PKCS#8, encrypted or not, and convert PuTTY `.ppk` (a gap in 1Password, Bitwarden and KeePassXC, so an easy differentiator).
  - Generate Ed25519 by default, with RSA 3072/4096 and ECDSA optional.
- **UX**:
  - A prompt showing key title, group and fingerprint; the full requesting executable path; local vs "forwarded via <host>"; and the namespace for signing.
  - Options: approve once / for this app until lock / deny, plus a global "always ask" mode.
  - A notification on every use, even when approval is remembered.
  - Prompt to unlock with a timeout when locked.
- **Security**:
  - Peer identification by PID plus start time.
  - Refuse unknown keys without prompting.
  - Never treat a failed or unknown session-bind as local.
  - Clear decrypted keys and remembered approvals on lock.
  - Restrictive socket permissions (0600 inside a 0700 directory).
  - Detect conflicts with an existing agent on the Windows pipe.
  - Export private keys only deliberately, passphrase-wrapped by default.
- **Configuration**: per-entry "offer to agent" and ordering; a per-entry host list that generates a `~/.ssh/config` block (`Host`, `IdentityFile <.pub>`, `IdentitiesOnly yes`, `IdentityAgent <socket>`); and a "Configure git signing" helper (`gpg.format=ssh`, `user.signingkey`, `allowedSignersFile`).
- **Scope for v1**: desktop agent only (Windows pipe, macOS and Linux sockets). Web and mobile can manage key entries but not serve the agent; an Android agent is out of scope, as no competitor offers one.

### Gaps
- No usability studies comparing approval-fatigue across these products were found. The "remember until lock" default rests on 1Password's and Bitwarden's choices and on user complaints, not on measured data.
