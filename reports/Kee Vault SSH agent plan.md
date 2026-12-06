# Serve SSH keys straight from the unlocked vault

Kee Vault 2 should become its **own SSH agent on Windows, macOS and Linux**, rather than a client that pushes keys into another agent. It should serve a socket or pipe from a plain-Dart agent core and sign only with keys that are in the unlocked vault. The core copies the shape of the existing KeePassRPC server in `lib/kprpc/`: a controller, a narrow vault port, a UI delegate and conditional-import transports. Keys stay in the **KeeAgent format**: a `KeeAgent.settings` XML attachment that points at an OpenSSH private-key attachment, with the passphrase in the entry's Password field. KeeAgent, KeePassXC and Strongbox all read this format, and no competing KDBX convention exists. Kee Vault must still **read both UTF-16LE and UTF-8**, because KeePassXC 2.8.0 (October 2026) started writing UTF-8, which the original KeeAgent cannot decode. Kee Vault should keep writing UTF-16LE, and keep its own extra policy out of the XML in a separate entry custom-data key. On Linux and macOS a `dart:io` Unix socket is enough. Windows needs native transports in the C++ runner: the OpenSSH named pipe, a private pipe, Pageant's named pipe and Pageant's legacy `WM_COPYDATA` window. Serving Pageant would set Kee Vault apart from 1Password and Bitwarden, which serve neither Pageant transport.

The hardest prerequisites sit outside the agent itself. Kee Vault needs a "keep running when the window closes" tray mode, because today closing the window quits the app (`lib/desktop/window_controller.dart`). It also needs an approval model that names the requesting program, scopes remembered approvals by local versus forwarded use and by host, and uses `session-bind@openssh.com`. Mobile can manage keys but cannot serve an agent; an Android Termux bridge is the only plausible future route. **A web-only agent that ordinary `ssh` can use is not feasible in December 2026**: Direct Sockets works only in Isolated Web Apps, and those install only on admin-managed ChromeOS from an allowlist.

## Twelve decisions that shape the build

The research points to a small set of decisions. The rest of this plan carries them out. Each one is backed by evidence in the sections that follow, and each item marked "validate" is a prototype question listed at the end.

| # | Decision | Chosen option | Main reason |
|---|---|---|---|
| D1 | Agent vs client mode | Kee Vault **is the agent** (serves its own endpoint). Client mode (adding keys to the system agent or to Pageant) is an optional later phase | Kee Vault keeps control of prompts and private keys. Client mode relies on the system agent's askpass and on agents that can remove keys |
| D2 | Storage format | **KeeAgent `KeeAgent.settings`** + private-key attachment + Password-field passphrase. Read UTF-16LE and UTF-8; write UTF-16LE with no BOM; preserve unknown XML elements | The only KDBX convention, shared by KeeAgent, KeePassXC and Strongbox |
| D3 | Kee Vault-only policy | A separate entry custom-data key `KeeVault.SshAgent` (versioned JSON), never extra XML elements | KeePassXC drops unknown elements whenever it rewrites the XML |
| D4 | Key file format written by Kee Vault | OpenSSH `openssh-key-v1`, either unencrypted or bcrypt + `aes256-ctr` | The one encrypted profile that KeeAgent, KeePassXC and Strongbox all read |
| D5 | Where the agent logic lives | Pure Dart in `lib/ssh_agent/`: wire codec, key parsing, policy, session-bind, SSHSIG | Testable with a fake port, shared by every platform (including future mobile), and it sits next to the vault and the UI |
| D6 | Signing primitives | An `SshSigner` interface. A pure-Dart signer for M1 and for tests. A native signer (small Rust cdylib over FFI) as the default before general release (validate) | RFC 9987 asks agents to use side-channel-resistant crypto. PointyCastle RSA is variable-time and unblinded |
| D7 | Unix transports | `dart:io` `ServerSocket` on a Unix socket in a 0700 directory, with a peer-uid check through `getRawOption` (validate) | Supported since Dart 2.8, so no native listener is needed |
| D8 | Windows transports | C++ in `windows/runner/` frames messages and hands them to Dart over a channel. Order of work: private pipe, then the OpenSSH pipe when it is free, then the Pageant pipe and window, then an opt-in Cygwin socket | `dart:io` has no named-pipe server. A window procedure for Pageant does not fit in Dart |
| D9 | Lock lifecycle | Private-key material exists only while the vault is `VaultLoaded`. Public keys are cached in memory after the first unlock. A sign request while locked prompts an unlock and waits up to 60 s | The same model as 1Password and Bitwarden. Every lock path already ends in a non-`VaultLoaded` state |
| D10 | Approval default | Approve per key and per program, remembered until lock. Remembered approvals are scoped by local or forwarded use and by host key fingerprint. Forwarded and unknown-type requests are never auto-approved | Combines 1Password's approval scopes with Bitwarden's forwarding-aware cache |
| D11 | Background presence | A tray or menu-bar mode, plus "close locks and hides" when the agent is enabled. Start at login comes later | An agent is useless if closing the window quits the app |
| D12 | Web and mobile | Manage keys everywhere (store, generate, import, copy the public key). Serve an agent only on desktop | No browser or iOS route reaches ordinary `ssh`. The Android route is niche |

## Store keys the KeeAgent way, but write UTF-16 and keep Kee Vault policy out of the XML

### The KeeAgent format is the de facto standard, and it has just split on encoding

KeeAgent keeps per-entry settings in a binary attachment named exactly **`KeeAgent.settings`**. It holds a .NET `XmlSerializer` serialisation of `EntrySettings`, read and written with `Encoding.Unicode`, which is **UTF-16LE with no BOM**. KeeAgent decodes it as UTF-16LE unconditionally ([ExtensionMethods.cs](https://github.com/dlech/KeeAgent/blob/master/KeeAgent/ExtensionMethods.cs)). The schema has no version field.

The fields and their defaults are:

- `AllowUseOfSshKey` (false), `AddAtDatabaseOpen` (true), `RemoveAtDatabaseClose` (true).
- `UseConfirmConstraintWhenAdding` and `UseLifetimeConstraintWhenAdding` (both false), `LifetimeConstraintDuration` (600 seconds).
- Since 0.13, `UseDestinationConstraintWhenAdding` and a `DestinationConstraints` array of `<Constraint>` elements, each with from/to user, host and host keys.
- A `Location` block with `SelectedType` (`attachment` or `file`), `AttachmentName`, `SaveAttachmentToTempFile` and `FileName` ([EntrySettings.cs](https://github.com/dlech/KeeAgent/blob/master/KeeAgent/EntrySettings.cs)).

This analysis comes from the user's local `KeeAgent.plgx` (v0.13.6, built 24 December 2023) and an older v0.11.1 package, checked against GitHub. `EntrySettings.cs` has not changed since May 2022. KeeAgent's latest release is v0.13.8 (May 2024), and the project is effectively dormant ([GitHub releases](https://api.github.com/repos/dlech/KeeAgent/releases)). The format is therefore stable, and KeePassXC has become its main steward.

KeeAgent also has one database-level setting. **Meta CustomData key `KeeAgent.Settings`** holds XML with a single boolean, `AllowAutoLoadExpiredEntryKey`. Every other KeeAgent option (agent mode, sockets, Always Confirm, notifications) lives in the KeePass installation's config, not in the KDBX ([options.rst](https://github.com/dlech/KeeAgent/blob/master/doc/usage/options.rst)). Kee Vault only has to preserve this key and honour the expiry flag.

The divergence that matters arrived in **KeePassXC 2.8.0 (21 October 2026, Qt 6)**. Up to 2.7.x, its writer forced UTF-16 with the comment "real KeeAgent can only read UTF-16" ([2.7.9 source](https://github.com/keepassxreboot/keepassxc/blob/2.7.9/src/sshagent/KeeAgentSettings.cpp)). Commit bbd4423a30 removed that. Its message says: "This unfortunately breaks backwards compatibility with the _original_ KeeAgent plugin … Qt6 refuses to write XML in UTF-16 format, so we have to use UTF-8" ([commit bbd4423a30](https://github.com/keepassxreboot/keepassxc/commit/bbd4423a30da1ab194221fb34f4e16d17c5666c1)).

KeePassXC also behaves differently from KeeAgent in four ways ([KeeAgentSettings.cpp, 2.8.0](https://github.com/keepassxreboot/keepassxc/blob/2.8.0/src/sshagent/KeeAgentSettings.cpp)):

1. It reads only the 0.11-era fields and **skips, and therefore drops on rewrite, everything else**, including destination constraints.
2. Its defaults for missing elements are `false` for `AddAtDatabaseOpen` and `RemoveAtDatabaseClose`, where KeeAgent's are `true`.
3. It defaults `SelectedType` to `file`.
4. It **deletes the attachment** when the settings return to defaults, whereas KeeAgent keeps it.

KeePassXC's pull request to support destination constraints has been open since February 2024 ([PR #10252](https://github.com/keepassxreboot/keepassxc/pull/10252)).

**Strongbox** (macOS, Pro) says it uses "the same KeeAgent.settings XML configuration file stored as an attachment". It does not support external key files, timed constraints, or add/remove constraints. It accepts RSA or Ed25519 keys in OpenSSH format only ([Strongbox KB](https://strongbox.reamaze.com/kb/ssh-agent/ssh-agent)). Its write encoding is not documented.

KeeWeb, KeePassDX, KeePass2Android, MacPass and KeePassium have only open feature requests for SSH agent support. Those clients matter only because they must carry the attachments through unchanged ([KeePassium #425](https://github.com/keepassium/KeePassium/issues/425), [KeePassDX #1202](https://github.com/Kunzisoft/KeePassDX/issues/1202)).

| Client | Reads UTF-16LE | Reads UTF-8 | Writes | Destination constraints | Missing Add/Remove default | Key formats read |
|---|---|---|---|---|---|---|
| KeeAgent 0.13.x | Yes (only) | No: likely an XML exception that stops later entries from auto-loading | UTF-16LE | Yes | true | OpenSSH (`none` or `aes256-cbc`/`aes256-ctr` + bcrypt), PEM PKCS#1/SEC1, PPK v1–v3 |
| KeePassXC ≤ 2.7.x | Yes | Yes (Qt detection, inferred) | UTF-16 | Dropped on rewrite | false | OpenSSH, PEM |
| KeePassXC 2.8.0 | Very likely (validate) | Yes | **UTF-8** | Dropped on rewrite | false | OpenSSH (no AES-GCM), PEM |
| Strongbox | Must be yes, since it claims KeeAgent compatibility (validate) | Unknown (validate) | Unknown | Not supported | Unknown | OpenSSH RSA/Ed25519 only |
| **Kee Vault 2 (plan)** | Yes | Yes (sniffs a BOM, `<\0` or `<?`) | UTF-16LE, no BOM | **Enforced natively** and preserved | Write every element explicitly | OpenSSH including AEAD, PEM, PKCS#8, PPK v2/v3 |

The KeeAgent and KeePassXC key-format columns come from [OpensshPrivateKey.cs](https://github.com/dlech/SshAgentLib/blob/master/SshAgentLib/Keys/OpensshPrivateKey.cs), [SshPrivateKey.cs](https://github.com/dlech/SshAgentLib/blob/master/SshAgentLib/Keys/SshPrivateKey.cs) and [OpenSSHKey.cpp](https://github.com/keepassxreboot/keepassxc/blob/2.8.0/src/sshagent/OpenSSHKey.cpp).

### Decision D2: adopt the format, read defensively, write conservatively

The trade-off is plain. Inventing a cleaner format would mean that keys stored by Kee Vault are invisible to KeePassXC and Strongbox users, and the reverse. Matching KeePassXC 2.8's UTF-8 output would break the remaining KeeAgent users. **Kee Vault should therefore adopt `KeeAgent.settings` as the source of truth** and follow the profile below. The KeeAgent notes recommend most of it.

**Reading.** Sniff the encoding: a UTF-16LE BOM, a UTF-8 BOM, `<\0` (UTF-16LE without a BOM) or `<?` (UTF-8). Parse without depending on element order. Tolerate `xsi:nil`, missing elements (applying KeeAgent's defaults, not KeePassXC's) and unknown elements.

**Writing.** Write UTF-16LE with no BOM and KeeAgent's .NET-style declaration and namespaces. Write **every element explicitly**, including both destination-constraint elements, so the differing defaults of other readers never apply. Keep unknown elements from the parsed document. Rewrite only when a value actually changes, so the KDBX binary pool does not churn. Never delete the attachment just because its values are back at defaults.

Preserve each binary's existing protection flag. Keep any `<name>.pub` and `<name>-cert.pub` sibling attachments, and read them first: KeeAgent's public-key lookup order is `-cert.pub`, then `.pub`, then the key embedded in the private key ([ExtensionMethods.cs](https://github.com/dlech/KeeAgent/blob/master/KeeAgent/ExtensionMethods.cs)). Skip entries in the Recycle Bin. Skip expired entries unless `AllowAutoLoadExpiredEntryKey` is set.

The UTF-16 choice depends on one prototype check: that KeePassXC 2.8.0 and Strongbox both read a UTF-16LE attachment written by Kee Vault. If either does not, the fallback is to **keep whatever encoding the attachment already has**, and use UTF-16LE only for new attachments.

Do not copy KeeAgent's side effects. It silently migrates a legacy `KeeAgent.Settings` string field with `Touch(true)`, and at database open it writes a `<name>.pub` attachment, without touching the entry, for PEM keys that lack one ([ExtensionMethods.cs](https://github.com/dlech/KeeAgent/blob/master/KeeAgent/ExtensionMethods.cs)). Kee Vault should derive missing public keys in memory, and write a `.pub` only when the user edits the entry. This follows the existing rule in `CLAUDE.md` that writes "never happen as a side effect of saving".

Merge needs no change to kdbx.dart. Entry merge is whole-entry and newest-wins, covering strings, binaries and entry custom data together (`kdbx_entry.dart` `_overwriteFrom` in the kee-org fork). So the settings attachment, the key attachment and any Kee Vault custom data always travel together, provided every Kee Vault write bumps the entry's modification time.

### Decision D3: Kee Vault policy lives beside the XML, not inside it

Kee Vault needs a few per-key settings that KeeAgent's schema lacks:

- the approval mode for this key (inherit, always ask, or remember);
- whether the key may be used for authentication, for SSHSIG signing, or both;
- whether forwarded use is allowed;
- the offer order;
- a host list for generating `~/.ssh/config` snippets.

Adding these as extra XML elements would be fragile. KeeAgent ignores unknown elements, but KeePassXC **drops them the next time it saves the entry** ([KeeAgentSettings.cpp](https://github.com/keepassxreboot/keepassxc/blob/develop/src/sshagent/KeeAgentSettings.cpp)).

The plan stores them instead as one entry custom-data key, `KeeVault.SshAgent`, holding versioned JSON. kdbx.dart exposes this through `KdbxObjectCustomData` and `setCustomData`/`getCustomData`, so no fork change is needed. The merge argument above applies unchanged. Whether KeePassXC and Strongbox keep unknown entry custom data when they edit an entry is a prototype check. If they do not, losing the key only resets Kee Vault's own settings to their defaults, and the shared KeeAgent semantics survive.

There are two vault-wide preferences: "require confirmation for every key" (KeeAgent's per-installation `AlwaysConfirm`) and the default approval mode. Each should be a `SyncedSetting` in Meta custom data (`lib/vault_settings/synced_setting.dart`), shown as a row in `VaultSettingsForm`. Everything else is device-local, stored in `flutter_settings_screens` keys as `kprpcServerEnabled` is: the agent on/off switch, which transports to serve, socket path overrides and the list-while-locked behaviour.

### Decision D4: what key files Kee Vault parses and writes

**Parsing**, in priority order:

1. **OpenSSH `openssh-key-v1`**, the `ssh-keygen` default. Support cipher `none` and bcrypt_pbkdf with `aes256-ctr`/`aes256-cbc`, and handle `aes256-gcm@openssh.com` and `chacha20-poly1305@openssh.com` correctly. For those two AEAD ciphers the authentication tag sits **after** the length-prefixed encrypted string ([sshkey.c](https://github.com/openssh/openssh-portable/blob/master/sshkey.c), [PROTOCOL.key](https://github.com/openssh/openssh-portable/blob/master/PROTOCOL.key)). dartssh2's parser appears to skip that tag, so it should not be reused unchanged for these ciphers.
2. **Legacy PEM**: PKCS#1 RSA and SEC1 EC, with `DEK-Info` encryption.
3. **PuTTY PPK v2 and v3.** v3 uses Argon2 and outputs an 80-byte key, IV and MAC key, with an HMAC-SHA-256 MAC ([PuTTY appendix C](https://the.earth.li/~sgtatham/putty/0.83/htmldoc/AppendixC.html)). It can reuse `createArgon2()`.
4. **PKCS#8**, including encrypted PBES2.

Bound the cost of hostile files: at most 2^20 bcrypt rounds (OpenSSH's own limit), and a cap on Argon2 memory and passes.

**Signing types**: `ssh-ed25519`; `ecdsa-sha2-nistp256/384/521`; and RSA, signing as `rsa-sha2-256` or `rsa-sha2-512` when flags `0x02`/`0x04` are set, and as SHA-1 `ssh-rsa` only when no flag is set ([RFC 9987](https://www.rfc-editor.org/rfc/rfc9987.html)). Also support their `-cert-v01@openssh.com` forms. OpenSSH 10.3 stopped pairing agent-held certificates with on-disk keys, so the agent must hold the certificate together with its key ([release notes](https://www.openssh.org/releasenotes.html)).

**Excluded types**:

- DSA: OpenSSH 10.0 removed it.
- FIDO `sk-*` keys: the file holds only a key handle, so signing needs the hardware token ([PROTOCOL.u2f](https://github.com/openssh/openssh-portable/blob/master/PROTOCOL.u2f)).
- `ssh-mldsa44-ed25519`: enabled under that name only in OpenSSH 10.6 (October 2026), with no Dart implementation.

The parser should recognise and skip all three gracefully.

**Writing and converting.** Kee Vault should always write OpenSSH format, unencrypted or bcrypt + `aes256-ctr`, the default `ssh-keygen` profile. That is the only encrypted profile all three other clients read: KeeAgent rejects ChaCha20 and AES-GCM, and KeePassXC and Strongbox reject PPK. When a user imports a PPK, PKCS#8 or AEAD-encrypted key, Kee Vault should offer to convert it to that profile for portability, keeping the original attachment unless the user removes it.

Private-key attachments that Kee Vault creates should use `createBinary(isProtected: true, …)`. The entry editor's commit path (`lib/model/entry.dart`, around lines 510–520) currently recreates every attachment as unprotected, and needs a fix.

Bitwarden and 1Password imports already produce a protected "Private key" string field (`lib/import/formats/bitwarden.dart`, `onepassword_1pux.dart`). `lib/import/kdbx_builder.dart` (the `sshKey` branch near line 420) should turn those into the KeeAgent attachment form at import time, so imported keys work in the agent and travel to KeePassXC.

## Own the socket: one Dart agent core behind per-OS transports

### The core copies the KeePassRPC controller almost line for line

`KprpcController` (`lib/kprpc/kprpc_controller.dart`) already has the shape the agent needs:

- built after the first frame in `_KeeVaultAppState`, gated on a capability;
- reads the vault only through the synchronous `KprpcVaultPort` (`openFile` is null when locked);
- asks the UI for things through `KprpcUiDelegate`, which focuses the window, shows a `MaterialBanner` or dialog, and resolves when a request is abandoned;
- listens to `VaultCubit.stream`;
- writes through a queue to `VaultCubit.applyExternalChange`;
- is told about quit in `_beforeExit`.

The SSH agent should be a sibling built the same way. Its main pieces:

| Area | New code (proposed) | Pattern it copies |
|---|---|---|
| Capability | `supportsSshAgent: isDesktop` in `lib/config/platform_capabilities.dart`. `channel` can narrow it later (for example for `mas`) | `supportsKeeWebSocketServer` |
| Wiring | `_scheduleSshAgentInit()` in `lib/widgets/kee_vault_app.dart`, a `ValueNotifier<SshAgentController?>` scope, dispose, and `_beforeExit` | `_scheduleKprpcInit()`, `KeeControllerScope` |
| Controller | `lib/ssh_agent/ssh_agent_controller.dart`: start and stop listeners, connection sessions, a status `ValueNotifier`, `restart()` for the settings screen | `KprpcController` |
| Vault boundary | `lib/ssh_agent/service/vault_port.dart` (`SshAgentVaultPort`: `openFile`, `requestUnlock`, `focusApp`, `openEntry`, `applyChange`) and `app/vault_port_adapter.dart` over `VaultCubit` | `KprpcVaultPort`, `VaultCubitKprpcPort`, `KprpcWriteQueue` |
| Lock tracking | `app/ssh_agent_signal_tracker.dart`: edges for open, closed and saved | `KprpcSignalTracker` |
| Protocol | `protocol/`: framing (256 KiB cap), the RFC 9987 messages, the `query` and `session-bind@openssh.com` extensions | `jsonrpc/` dispatcher |
| Keys | `keys/`: OpenSSH, PEM, PKCS#8 and PPK parsers; public-key blobs; fingerprints | — |
| Format | `keeagent/`: the `KeeAgent.settings` codec (preserving encoding and unknown elements) and the `KeeVault.SshAgent` JSON | `vault_settings/` |
| Policy | `policy/`: request classifier (userauth, SSHSIG, other), session-bind verifier, approval cache, destination-constraint checks | `matching/` |
| Crypto | `crypto/`: `SshSigner` interface, Dart signer, FFI signer | `lib/kdf/` split |
| Transports | `transport/agent_listener.dart` + `_stub` + `_io` (Unix); `transport/windows_channel.dart` (EventChannel/MethodChannel `com.keevault.keevault/ssh_agent`) | `websocket_server*.dart`, `os_lock` channel |
| UI | `lib/widgets/ssh_agent/`: settings group, approval dialog, entry section beside `IntegrationSettingsWidget()` in `entry.dart`, unlock banner | `kee_settings.dart`, `kee_ui_delegate.dart`, `kprpc_pairing_dialog.dart` |
| Strings | an `sshAgent*` key family in `lib/l10n/intl_en.arb` | 46 `kee*` keys |

No pairing or SRP layer is needed: socket file modes and pipe DACLs control access. A test in the style of `test/import/web_safety_test.dart` should stop `dart:io` from reaching any non-`_io` file under `lib/ssh_agent/`, so the codec, parsers and policy stay web-safe and can be used by future mobile and web key management. The same "never log payloads, keys or tokens" rule as `lib/kprpc` applies.

The agent answers each message type as follows:

| Message | Answer | Why |
|---|---|---|
| `REQUEST_IDENTITIES` (11) | Supported | Lists the keys on offer |
| `SIGN_REQUEST` (13) | Supported, with RSA flags `0x02`/`0x04`; unknown flag bits get `FAILURE` | The core operation |
| `EXTENSION` (27) | Supported for `query` and `session-bind@openssh.com`; unknown types get an empty `FAILURE` | Learning the host and forwarding state |
| Add and remove identity (17, 18, 19, 25) | `FAILURE`; vault keys are never deleted | Vault keys are managed in the vault |
| Smartcard messages (20, 21, 26) | Always `FAILURE` | Loading PKCS#11 modules was the CVE-2023-38408 vector ([release notes](https://www.openssh.org/releasenotes.html)) |
| `LOCK` / `UNLOCK` (22, 23) | `FAILURE` in v1 | If added later, session-bind must keep working while locked, the lesson of OpenSSH 10.5 |

This is the same subset Bitwarden serves ("only … the sign and list operations").

### Decision D6: Dart owns the protocol, native code owns the private-key arithmetic

Three architectures were assessed:

1. **Pure Dart**, reusing or vendoring dartssh2.
2. **A Rust core that owns the sockets** (`ssh-agent-lib` + `ssh-key` via flutter_rust_bridge).
3. **A hybrid**: Dart for protocol and policy, native code for signing only.

No Dart agent server package exists. dartssh2 (MIT, v4.3.0) offers a wire reader, OpenSSH and PEM parsing, a 1:1 port of OpenBSD `bcrypt_pbkdf`, and a minimal `SSHKeyPairAgent` ([ssh_agent.dart](https://github.com/vicajilau/dartssh2/blob/main/lib/src/ssh_agent.dart), [bcrypt.dart](https://github.com/vicajilau/dartssh2/blob/main/lib/src/utils/bcrypt.dart)). Its crypto has known weaknesses:

- PointyCastle's RSA private operation is CRT `BigInt.modPow` with no blinding ([rsa.dart](https://github.com/bcgit/pc-dart/blob/master/lib/asymmetric/rsa.dart)), which falls short of IETF guidance that RSA exponentiation "MUST be constant time" ([draft-kario-rsa-guidance](https://datatracker.ietf.org/doc/html/draft-kario-rsa-guidance-02)).
- dartssh2 signs ECDSA with a random k, although PointyCastle supports RFC 6979 when given an HMAC ([ecdsa_signer.dart](https://github.com/bcgit/pc-dart/blob/master/lib/signers/ecdsa_signer.dart)).
- Its Ed25519 comes from pinenacl, an unaudited TweetNaCl port whose own to-do list still includes "rewrite source code for security auditing" ([pinenacl](https://pub.dev/packages/pinenacl)).
- `package:cryptography` has no pure-Dart ECDSA or RSA, so it cannot cover Windows or Linux ([cryptography](https://pub.dev/packages/cryptography)).

On the native side, Rust's `ssh-key` supports Ed25519, ECDSA P-256/384/521 and RSA signing, certificates, SSHSIG and zeroize. Its key-file encryption is limited to bcrypt with `aes256-ctr` ([docs.rs ssh-key](https://docs.rs/crate/ssh-key/latest)). `ssh-agent-lib` 0.6.0 adds Unix and Windows named-pipe listeners ([docs.rs ssh-agent-lib](https://docs.rs/crate/ssh-agent-lib/latest)). Bitwarden's production agent uses `ssh-key` with the `rsa` crate, and **does not use `ssh-agent-lib`** ([Cargo.toml](https://github.com/bitwarden/clients/blob/main/apps/desktop/desktop_native/ssh_agent/Cargo.toml)).

**The plan picks the hybrid.** Everything that decides *whether* to sign stays in Dart: framing, parsing, session-bind verification, SSHSIG parsing, approvals and the vault link. A Rust-owned listener would have to call back into Flutter for every approval anyway. Windows also needs runner code for the Pageant window regardless, and parsing PPK and AEAD keys needs Dart code that `ssh-key` lacks.

The private-key operations sit behind an `SshSigner` interface, `sign(keyHandle, data, flags) → signature`. It has two implementations:

**`DartSshSigner`** uses PointyCastle RSA with hand-added blinding (about 20 lines: multiply by r^e, exponentiate, multiply by r^-1), PointyCastle ECDSA with RFC 6979, and a vetted Ed25519 implementation. It is the reference oracle in tests and the signer for the first milestone.

**`NativeSshSigner`** is a small Rust cdylib (proposed name `kv_ssh_crypto`) called over `dart:ffi`. It holds decrypted keys in zeroizable, non-GC memory, keyed by opaque handles that are wiped on lock.

Rust carries a risk of its own: the `rsa` crate's timing advisory (RUSTSEC-2023-0071, "Marvin") was not verified this session and must be checked before RSA is routed through it. Precedent for native code exists: Kee Vault already ships per-platform native Argon2 over FFI and runs a startup known-answer self-test (`lib/kdf/argon2_self_test.dart`). The same kind of self-test should run for the native signer.

A Rust toolchain on Windows, macOS universal builds and the Flatpak builder is a real cost. The plan therefore treats it as a **phase-0 spike with a go or no-go**. If the spike fails, the fallback is to ship the blinded Dart signer, keep RFC 6979 ECDSA, and document the residual risk. That risk is limited: timing must be measured through a local, approval-gated socket, and the decrypted vault already lives in Dart memory.

Signing latency is not a concern either way. One RSA-4096 CRT operation is two 2048-bit exponentiations, an estimated tens of milliseconds on the Dart VM, once per connection. It still needs measuring.

### Linux and macOS: a dart:io Unix socket in a private directory

`ServerSocket.bind(InternetAddress(path, type: InternetAddressType.unix), 0)` has been supported on Linux, macOS and Android since Dart 2.8 ([Dart API](https://api.dart.dev/stable/2.9.0/dart-io/InternetAddressType/unix-constant.html)). Kee Vault's pubspec requires Dart ≥ 3.14 on Flutter 3.50.0 (`.fvmrc`). `bind` throws if a file already exists at the path ([unix_socket_test.dart](https://dart.googlesource.com/sdk/+/refs/heads/main/tests/standalone/io/unix_socket_test.dart)). The listener must therefore handle stale sockets itself:

1. Stat the path. If it is not a Unix socket, refuse to touch it.
2. If it is a socket, try to connect. "Connection refused" means it is stale: unlink it and bind.
3. If the connect succeeds, report a conflict.
4. On quit, delete the file explicitly. The SDK tests do not show that `close()` unlinks it.

Dart has no mode parameter. The listener creates a dedicated directory, sets it to 0700 before binding, then sets the socket to 0600. Both chmods go through libc FFI. The directory mode is the real guard.

**Peer credentials** should come from `Socket.getRawOption`, a thin `getsockopt` ([RawSocketOption](https://api.dart.dev/dart-io/RawSocketOption-class.html)):

- Linux: `SO_PEERCRED` (level 1, option 17 on x86-64 and arm64) returns pid, uid and gid.
- macOS: `SOL_LOCAL`/`LOCAL_PEERPID`, and preferably `LOCAL_PEERTOKEN`.

Whether Dart accepts these options is the first item in the Unix spike. If it does not, the fallback is a native listener in the runners, which is much more work. In every case, **reject any peer whose uid differs from our own**.

Sun_path limits are 108 bytes on Linux and 104 on macOS. Check the encoded length before binding and show a clear error if it is too long.

| Build | Socket path (stage suffix from `KEEVAULT_ID_SUFFIX`) | Peer process name | New permissions |
|---|---|---|---|
| Linux deb/AppImage/tarball | `~/.keevault<suffix>/agent.sock` (0700 directory; `~` works in `ssh_config`) | `/proc/<pid>/exe`, walking up through `PPid` | None |
| Linux Flatpak | `~/.var/app/com.keevault.keevault<suffix>/data/ssh-agent.sock`, which has the same path inside and outside the sandbox ([Flatpak permissions](https://docs.flatpak.org/en/latest/sandbox-permissions.html)) | Probably unavailable: a separate PID namespace (validate). The uid check still works | None. `--socket=ssh-auth` is needed only for client mode |
| macOS sandboxed (current entitlements) | `~/Library/Containers/<bundle-id>/Data/…/agent.sock`. Show the **real** home path, because `HOME` inside the sandbox points at the container | `proc_pidpath`, or an audit token checked through the Swift runner (Bitwarden notes `proc_pidpath` works under the App Store sandbox) | None expected (validate) |

Bitwarden's App Store build and Strongbox show that unsandboxed `ssh` can connect to a socket inside a sandbox container ([Bitwarden help](https://bitwarden.com/help/ssh-agent/), [Strongbox KB](https://strongbox.reamaze.com/kb/ssh-agent/ssh-agent)). A Group Container is needed only if a separate helper process is added later.

**Discovery.** Kee Vault should not try to take over `SSH_AUTH_SOCK`. The desktop session already owns it: launchd's agent on macOS, and `gcr-ssh-agent` at `$XDG_RUNTIME_DIR/gcr/ssh` from GNOME 46 ([Arch wiki](https://wiki.archlinux.org/title/GNOME_Keyring)). gcr's agent has known problems setting the variable at all ([gcr #55](https://gitlab.gnome.org/GNOME/gcr/-/issues/55)).

The settings screen should instead show the path with copy buttons for three snippets: a `Host *` + `IdentityAgent "<path>"` block, a per-host `IdentityAgent` block, and shell `export` lines. This is the method 1Password, Strongbox and Bitwarden all document ([1Password get started](https://www.1password.dev/ssh/get-started/)). Git signing ignores `IdentityAgent`, so it needs `SSH_AUTH_SOCK` ([Strongbox KB](https://strongbox.reamaze.com/kb/ssh-agent/ssh-agent)). Kee Vault should offer explicit, reversible helpers for that: `launchctl setenv`, or a LaunchAgent on macOS, and `environment.d` on systemd. It must never edit dotfiles silently.

### Windows needs four transports, and the C++ runner is where they belong

No single endpoint covers Windows clients:

| Priority | Transport | Endpoint | Clients served | Notes |
|---|---|---|---|---|
| 1 | Private pipe | `\\.\pipe\keevault.<user>.ssh-agent<suffix>` | Windows `ssh.exe` via `IdentityAgent "//./pipe/…"` or `SSH_AUTH_SOCK` | Never conflicts. Needs no admin. Per-user, so it works on multi-session machines |
| 2 | OpenSSH well-known pipe | `\\.\pipe\openssh-ssh-agent` | Built-in `ssh.exe` with no configuration, VS Code, Git with `core.sshCommand` set to System32 `ssh.exe`, WSL2 via `ssh.exe` | Fails while the Windows `ssh-agent` service runs, so detect that and explain how to disable it |
| 3 | Pageant named pipe | `\\.\pipe\pageant.<user>.<sha256 hex>` | PuTTY, plink, psftp ≥ 0.75, and PuTTY-derived tools | Name computed exactly as PuTTY does |
| 3 | Pageant `WM_COPYDATA` window | Hidden top-level window, class and title `"Pageant"` | Older PuTTY, PuTTY-derived tools, and the fallback in current PuTTY | Runs on its own thread with its own message loop |
| 4 (opt-in) | Cygwin socket file | `!<socket >PORT s COOKIE` file + a loopback TCP listener | Git for Windows' MSYS2 `ssh` | Map the port to a PID with `GetExtendedTcpTable` and check that user's SID |
| Docs only | WSL2 | `ssh.exe` interop, or `wsl2-ssh-agent -pipename` | Linux `ssh` inside WSL2 | WSL1 AF_UNIX (Dart 3.11+ supports AF_UNIX on Windows) is low priority |

The conflict mechanics are well understood. The built-in service creates the pipe with SDDL `D:P(A;;GA;;;SY)(A;;GA;;;BA)(A;;0x12019b;;;AU)`, which deliberately withholds `FILE_CREATE_PIPE_INSTANCE` from users ([openssh-portable agent.c](https://github.com/PowerShell/openssh-portable/blob/HEAD/contrib/win32/win32compat/ssh-agent/agent.c)). A per-user app therefore cannot serve that name while the service runs. The service is disabled by default ([Microsoft Learn](https://learn.microsoft.com/en-us/windows-server/administration/openssh/openssh_keymanagement)), and 1Password and Bitwarden both tell users to disable it ([Bitwarden help](https://bitwarden.com/help/ssh-agent/)). Windows `ssh.exe` opens `SSH_AUTH_SOCK` and `IdentityAgent` with `CreateFileW`, so they must name a pipe ([w32fd.c](https://github.com/PowerShell/openssh-portable/blob/HEAD/contrib/win32/win32compat/w32fd.c)). That makes a private pipe both possible and the safest default.

**Pageant pipe name.** It is `\\.\pipe\pageant.` + the UPN user name truncated at `@` (from `GetUserNameExA`, falling back to `GetUserName`) + `.` + the lowercase hex SHA-256 of `uint32_be(16) ‖ CryptProtectMemory(CROSS_PROCESS, "Pageant\0" padded to 16)` ([agent_named_pipe_name.c](https://git.tartarus.org/?p=simon/putty.git;a=blob;f=windows/utils/agent_named_pipe_name.c), [cryptoapi.c](https://git.tartarus.org/?p=simon/putty.git;a=blob;f=windows/utils/cryptoapi.c)).

**Pageant window.** Clients send `WM_COPYDATA` with `dwData = 0x804e50ba` and the name of a file mapping. The server must check that the mapping's owner SID is the user's SID, and must reply within `VirtualQuery().RegionSize` ([pageant.c](https://git.tartarus.org/?p=simon/putty.git;a=blob;f=windows/pageant.c)). Hold `Local\pageant-mutex.<user>` while registering, and stay off these endpoints if `FindWindow("Pageant","Pageant")` or the pipe already exists. KeeAgent serves the window and the OpenSSH pipe but not the Pageant pipe, and neither 1Password nor Bitwarden serves either Pageant transport ([SshAgentLib](https://github.com/dlech/SshAgentLib)).

**Implementation (D8).** `dart:io` has no named-pipe server ([Dart CHANGELOG](https://github.com/dart-lang/sdk/blob/main/CHANGELOG.md)), and a Pageant window procedure would need a synchronous native callback on its own thread. So the transports go in new runner files, `windows/runner/ssh_agent_pipes.cpp` and `windows/runner/pageant_window.cpp`, registered in `FlutterWindow::OnCreate` beside `os_lock` and `secure_clipboard`. The native code only frames messages: read the 4-byte length and the body, post them to Dart, and write the reply.

Rules for the pipes:

- Create every pipe with a protected DACL that grants only the user's SID, plus `FILE_FLAG_FIRST_PIPE_INSTANCE` (to detect squatting) and `PIPE_REJECT_REMOTE_CLIENTS`, as PuTTY does ([security.c](https://git.tartarus.org/?p=simon/putty.git;a=blob;f=windows/utils/security.c)).
- Never grant SYSTEM or Administrators the right to create pipe instances.
- Keep a pending instance ready before handing off the current one (Bitwarden's pattern).
- On connect, call `GetNamedPipeClientProcessId` and **open the process handle immediately**, which avoids PID reuse.
- Never block the platform thread: block the I/O or window thread on an event with a 60 s timeout, and reply `SSH_AGENT_FAILURE` when it expires.

**MSIX.** Microsoft's IPC page says full-trust packaged apps can use named pipes and file mappings "without the same-package restriction". The same page also says pipe names "should include `LOCAL\`… required for MSIX-packaged apps" ([Microsoft Learn IPC](https://learn.microsoft.com/en-us/windows/apps/develop/communication/interprocess-communication)). Those statements conflict, so the unsigned MSIX from `tool/build_desktop.sh windows` must be tested: install it, serve the fixed pipe names, and run `ssh-add -l`. No new capability is expected for pipes. The Cygwin TCP listener may need its own test under packaging. Kee Vault must not opt in to Win32 app isolation.

### Decision D1 revisited: why not client mode first

KeePassXC, KeeAgent's client mode and Proton's `pass-cli load` push decrypted keys into the system agent. That requires no client configuration, but it has four costs:

- The keys leave Kee Vault's control.
- Removal on lock is best effort, so every add needs a lifetime constraint.
- Confirmation depends on the system agent's `SSH_ASKPASS`, which fails silently where no askpass exists.
- gpg-agent cannot remove keys at all ([KeePassXC user guide](https://keepassxc.org/docs/KeePassXC_UserGuide)).

On a sandboxed Mac, client mode cannot reach the launchd agent at all, and on Flatpak it needs `--socket=ssh-auth`. Being the agent is what lets Kee Vault offer approvals, session-bind checks and destination constraints.

Client mode shares the same codec (adding identities is a small set of messages), so it becomes an optional phase for users of locked-down or exotic setups. It would add keys with confirm and lifetime constraints, and with Pageant it would add none, because "Pageant does not support constraints" ([ExtensionMethods.cs](https://github.com/dlech/KeeAgent/blob/master/KeeAgent/ExtensionMethods.cs)).

## The vault's lock state is the agent's lock state

Every lock path in Kee Vault ends in a state that is not `VaultLoaded`. That includes manual lock, idle lock, OS-lock (the Windows `WTS_SESSION_LOCK`, the macOS event channel and Linux logind/ScreenSaver over D-Bus), sign-out and quit-lock (`lib/cubit/vault_cubit.dart` `lock()`/`autoLock()`; `lib/lock/`). Every unlocked substate (`VaultRefreshing`, `VaultSaving`, `VaultUpdatingLocalFromRemote` and so on) is a `VaultLoaded`. The agent therefore subscribes once to `VaultCubit.stream` and gets correct semantics for free, using a tracker modelled on `KprpcSignalTracker`:

- **Open edge** (not loaded → `VaultLoaded`): scan entries. Select non-recycled, non-expired entries with `AllowUseOfSshKey`, parse public keys (preferring `.pub` siblings), and mark entries with `AddAtDatabaseOpen` as offered. Start any `LifetimeConstraintDuration` timers, which in agent mode mean "withdraw this key N seconds after unlock". Decrypt private keys lazily on first use, so that slow bcrypt or Argon2 key files do not stall unlock.
- **Saved or merged edge**: re-scan incrementally, matching by entry UUID and public-key blob. This picks up keys edited on another device.
- **Closed edge**: zero and drop every decrypted key (through native handles once the FFI signer is in), clear remembered approvals, cancel timers. Kee Vault always drops keys on lock, whatever `RemoveAtDatabaseClose` says, because unlike KeeAgent it is the agent. The flag is honoured only in client mode.

**While locked**, Kee Vault follows the established products. Bitwarden lists keys while locked after the first unlock and prompts unlock-then-authorise on a sign, waiting **60 s** before failing ([ssh-agent.service.ts](https://github.com/bitwarden/clients/blob/main/apps/desktop/src/autofill/services/ssh-agent.service.ts)). 1Password keeps "only your authorization", not the keys, while locked ([1Password agent security](https://www.1password.dev/ssh/agent/security/)). Kee Vault keeps the public-key list **in memory only** after the first unlock of the session, and stores nothing on disk, because 1Password's unencrypted on-disk public keys leak which keys a user holds.

Before the first unlock, a list request returns an empty list by default. A device setting can switch this to prompting for an unlock on list. A sign request while locked calls `SshAgentUiDelegate.requestUnlock()`, which reuses `KeeUiDelegate`'s focus-plus-banner pattern. The request waits for `VaultLoaded` (quick unlock makes this fast) up to the timeout, then continues to approval.

**Staying alive is the real prerequisite.** `window_controller.dart` documents that "close means quit (there is no tray)". An agent that disappears whenever the window closes is unusable; 1Password needs "Keep in the menu bar" plus "Start at login" for the same reason ([1Password get started](https://www.1password.dev/ssh/get-started/)).

The plan (D11) adds a tray or menu-bar icon. When the agent is enabled, closing the window **saves, locks, clears the clipboard and hides the window** instead of quitting. Quit moves to the tray menu and keeps today's `lockForQuit` path, which stops listeners and unlinks sockets in `_beforeExit`. This keeps the vault locked whenever the window is gone, and lets the agent wake it on demand.

Linux tray support varies, and GNOME needs an extension for StatusNotifierItem icons (background knowledge, to validate). Without a tray the window should minimise instead of hiding. Start at login is a later phase: the `windows.startupTask` extension for MSIX or the `HKCU\…\Run` key for zip builds, `SMAppService` on macOS, XDG autostart, or the Background portal on Flatpak. Keeping the socket alive after a full quit needs a separate launchd or systemd-socket helper, which neither 1Password nor Bitwarden provides, so it is out of scope.

## Approvals: per key and per program, remembered until lock, never across a forwarding hop

**Threat model.** The agent endpoint is an unauthenticated capability for anything that can open it. RFC 9987's security section asks for owner-only sockets, peer checks, caution with forwarding, side-channel-resistant crypto and no loading of token libraries ([RFC 9987 §10](https://www.rfc-editor.org/rfc/rfc9987.html)). Kee Vault's controls are layered:

1. Filesystem modes or a user-only DACL, plus a peer uid or SID check. This is the security boundary.
2. Per-request policy that knows *what* is being signed and *for whom*.
3. User approval, with a process name that is only a hint.

**Classify every SIGN_REQUEST payload before prompting.**

*SSH userauth* starts with `string session_id`, then byte 50, `user`, `"ssh-connection"`, then `"publickey"` or `"publickey-hostbound-v00@openssh.com"`, `TRUE`, the algorithm and the key blob. The hostbound form adds the server host key. Parse it exactly as OpenSSH's `parse_userauth_request` does ([ssh-agent.c](https://github.com/openssh/openssh-portable/blob/master/ssh-agent.c)).

*SSHSIG* starts with the raw magic `SSHSIG`, followed by the namespace (for example `git` or `file`), a reserved field, the hash algorithm and H(message) ([PROTOCOL.sshsig](https://github.com/openssh/openssh-portable/blob/master/PROTOCOL.sshsig)). OpenSSH's agent does not check the namespace against any list. Kee Vault shows it, and lets a key be restricted to authentication only or signing only (`KeeVault.SshAgent`).

*Anything else* (raw data, CA signing, unknown protocols) is the confused-deputy channel. It is denied by default, with an advanced per-key opt-in.

**Session-bind is the only standard way to learn the destination.** After key exchange, OpenSSH sends `session-bind@openssh.com` carrying the server host key, the session identifier, the server's signature over it and an `is_forwarding` flag ([PROTOCOL.agent](https://github.com/openssh/openssh-portable/blob/master/PROTOCOL.agent)). Kee Vault verifies this signature for Ed25519, ECDSA and RSA-SHA2 host keys. It applies OpenSSH's limits: 16 bindings per connection, a session id of at most 128 bytes, no duplicate session ids, and no rebinding after authentication. In line with Bitwarden's fix, a malformed or unverifiable binding, including a host certificate Kee Vault cannot check, **closes the connection rather than being treated as local**, and a later bind can never clear `is_forwarding` ([Bitwarden README](https://github.com/bitwarden/clients/blob/main/apps/desktop/desktop_native/ssh_agent/README.md), [session_bind.rs](https://github.com/bitwarden/clients/blob/main/apps/desktop/desktop_native/ssh_agent/src/server/session_bind.rs)).

A connection with no binding is "unknown", not "local": it may come from PuTTY, a Go or Rust client, or an old forwarding hop. Because Kee Vault is the agent, it can **enforce KeeAgent's stored `DestinationConstraints` itself**. It allows a constrained key only when the verified binding's host key is in `ToHostKeys` and the userauth user matches, and refuses constrained keys on unbound connections, as OpenSSH does. Today KeeAgent's own agent enforces these constraints; KeePassXC drops them, Strongbox does not support them, and 1Password does not offer destination constraints.

**Approval modes** are device-local, with an optional vault-wide default as a `SyncedSetting`:

| Mode | What it does |
|---|---|
| Ask every time | Matches the KeeAgent confirm constraint, which maps to it per key |
| Remember per key and per program until lock | The default, 1Password's default scope |
| Never ask | Off by default, and clearly labelled, because then "access is only restricted by file permissions" ([1Password agent security](https://www.1password.dev/ssh/agent/security/)) |

The remembered-approval cache key is (entry UUID, key fingerprint, peer identity, `local` or `forwarded:<hostfp>` or `local:<hostfp>`), copying Bitwarden's split ([ssh-agent.service.ts](https://github.com/bitwarden/clients/blob/main/apps/desktop/src/autofill/services/ssh-agent.service.ts)). Remembering a local `git push` therefore never approves a forwarded request from a server. **Forwarded requests always prompt.** The cache is cleared on every closed edge.

**Peer identity** is the PID **plus process start time**: `/proc/<pid>/stat` on Linux, the audit token on macOS, and the process handle opened at connect on Windows. Identity is re-checked on each request. This answers the 1Password audit finding that PID-only identification could be hijacked through fd passing and PID reuse ([Secfault report §4.2.1](https://bucket.agilebits.com/security/SecfaultSecurity_Report_OP_Security_Assessment_v1.0.pdf)). For Pageant `WM_COPYDATA` the only PID hint is the thread id in the mapping name, so those prompts show the program as "unverified". Under Flatpak there may be no PID at all. Prompts must read sensibly without a program name.

**Prompt content** follows the audit's advice to make labels unambiguous:

- the key's entry title, group path and SHA-256 fingerprint;
- the full executable path, PID and parent chain where known;
- "forwarded via <host fingerprint>" and any matching `known_hosts` name (hashed entries can only be tested, not reversed);
- the userauth user name;
- for signing requests, the SSHSIG namespace.

Kee Vault never prompts for a key it does not hold: it refuses such requests outright. Every use produces a notification, even when approved silently. On Wayland, and under Windows focus-stealing rules, `window.focus()` may only flash the taskbar, so a desktop notification with Approve and Deny actions is the fallback. No notification plugin exists in the codebase yet, so this is a new dependency to choose.

**The six-key problem.** OpenSSH servers default to `MaxAuthTries` 6, so every vault agent eventually offers too many keys. Kee Vault addresses this three ways:

- per-entry "offered" toggles (`AddAtDatabaseOpen`) and a deterministic offer order;
- "Export public key" plus a generated `~/.ssh/config` block (`Host`, `IdentityFile <exported .pub>`, `IdentitiesOnly yes`, `IdentityAgent`), the workaround Strongbox and Bitwarden document;
- optionally, later, KeeAgent's pick-a-key-on-list dialog ([KeeAgent options](https://keeagent.readthedocs.io/en/latest/usage/options.html)).

A "Configure Git signing" helper writes or prints `gpg.format=ssh`, `user.signingkey` and `allowedSignersFile` (Git 2.34+). On Windows it points `core.sshCommand` and `gpg.ssh.program` at the System32 OpenSSH binaries ([Bitwarden help](https://bitwarden.com/help/ssh-agent/)).

## Seven phases from spike to parity-plus

The phases are ordered so the riskiest unknowns are tested first and the shared core gets most of the test coverage. Effort sizes are this plan's own estimates, not sourced figures.

| Phase | Scope | Exit criteria (milestone) | Size |
|---|---|---|---|
| **P0 Spikes** | Six spikes: (a) Dart Unix socket + `getRawOption` peer credentials on Linux and macOS, including a sandboxed macOS build; (b) a runner C++ pipe server reached by `ssh-add -l`, on an unpacked build and on an installed unsigned MSIX; (c) write UTF-16 `KeeAgent.settings` and check reads in KeeAgent 0.13.8, KeePassXC 2.7.x and 2.8.0, and Strongbox, and whether entry custom data survives their edits; (d) build the Rust signer cdylib for Windows, macOS universal, Linux x64 and Flatpak; (e) tray and hide-on-close on all three desktops; (f) benchmark RSA-4096 signing in Dart | A written go or no-go for each spike, which fixes the open choices in D2, D6, D7 and D11 | M |
| **P1 Core library** | `lib/ssh_agent/` codec, OpenSSH and PEM parsers (AEAD tag handled), the `KeeAgent.settings` codec and `KeeVault.SshAgent` JSON, `SshSigner` with `DartSshSigner` (blinded RSA, RFC 6979 ECDSA, Ed25519), request classifier, session-bind parser and verifier. No UI | All vectors pass, fuzzed codec, web-safety test green | L |
| **P2 Linux + macOS agent (M1: "works on my laptop")** | Controller, vault port and adapter, signal tracker, Unix listener with stale-socket handling and uid check, lock lifecycle, basic approval dialog (ask every time or remember until lock), settings group with path and snippets, entry section (enable key, choose or attach key, offered flag), `supportsSshAgent`, tray and hide-on-close | `ssh`, `ssh-add -l`, `git push` and `ssh-keygen -Y sign -U` work against a vault key on Ubuntu (deb and Flatpak) and macOS (sandboxed); lock withdraws keys | L |
| **P3 Windows agent (M2: "Windows parity")** | Runner pipe server: private pipe, the OpenSSH pipe with service-conflict detection and guidance; peer identification; MSIX verified. Then the Pageant pipe and `WM_COPYDATA` window with mutex and coexistence rules | `ssh.exe`, VS Code Remote-SSH, Git with System32 `ssh`, PuTTY/plink (new and legacy transport) and WinSCP authenticate. A running Pageant or `ssh-agent` service is detected and explained | L |
| **P4 Hardening (M3: "beta")** | Session-bind fail-closed handling, forwarded-request policy, `DestinationConstraints` enforcement, SSHSIG namespace display and auth-only or sign-only keys, PID + start-time identity, notifications, switch to `NativeSshSigner` if P0(d) passed, native self-test at startup, internal security review against this section | Threat-model checklist closed. Approval cache scoping proven by tests | M |
| **P5 Key management (M4: "general release")** | Generate Ed25519 (default), RSA 3072/4096 and ECDSA P-256; import with conversion of PPK v2/v3, PKCS#8 and AEAD keys; export the public key and a passphrase-wrapped private key (plaintext export only as a deliberate step); `.ssh/config` and Git-signing helpers; Bitwarden and 1Password imports converted to attachments; the same key-management UI on web, Android and iOS with no agent; protected-attachment fix in `lib/model/entry.dart` | Keys round-trip with KeePassXC and Strongbox | M |
| **P6 Optional reach** | Client mode (Pageant client; `SSH_AUTH_SOCK` client for Flatpak with `--socket=ssh-auth` and for non-sandboxed macOS), opt-in Cygwin socket, WSL2 guide, start at login, KeeAgent-style key picker | Chosen by demand | M each |

**Testing** mirrors the KeePassRPC layers in `test/kprpc/`. There are seven layers:

1. **Unit tests per layer** against a `FakeSshAgentVaultPort`, with `PlatformCapabilities.current` swapped and restored.
2. **Cross-implementation vectors.** A `tool/ssh_agent_vectors/run.sh` script, like `tool/kprpc_vectors`, uses `ssh-keygen`, `puttygen` and `openssl` to produce key files in every supported format and cipher, and records signatures from OpenSSH's real `ssh-agent`. Ed25519 and RSA PKCS#1 v1.5 signatures are deterministic, so Kee Vault's output can be **compared byte for byte**. ECDSA is checked by verification.
3. **KeeAgent.settings fixtures** written by KeeAgent (UTF-16), KeePassXC 2.7.x (UTF-16) and 2.8.0 (UTF-8), plus Strongbox, with round-trip tests that unknown elements and destination constraints survive.
4. **A VM-only loopback end-to-end test**, like `kprpc_loopback_e2e_test.dart`. It binds a temporary socket and drives it with `ssh-add -l`, `ssh-keygen -Y sign -U`, and a real `ssh` login to a throwaway `sshd` on localhost. The OpenSSH tools are preinstalled on the ubuntu-latest and macOS runners.
5. **A Windows CI job** that runs `ssh-add.exe` against the private pipe, and a PuTTY client against both Pageant transports.
6. **Fuzzing** of the frame and key parsers, with the 256 KiB frame cap and the KDF bounds asserted.
7. **Widget tests** of the approval dialog and settings group, as in `test/kprpc/ui/`.

Linux release-bundle checks can be added beside `tool/e2e_linux/run.sh` once a test vault can be unlocked without manual input.

## Mobile and web: key management everywhere, an agent only on desktop

**Android** has no system "SSH agent provider" API, and its sandboxing blocks cross-app Unix sockets. The only working precedent is OkcAgent. A Termux-side binary (`okc-ssh-agent`) sets `SSH_AUTH_SOCK` inside Termux and relays to an Android app holding the keys. It is dormant (last release 0.2.3, November 2020) and was removed from Play ([OkcAgent](https://github.com/DDoSolitary/OkcAgent)). Neither Bitwarden nor 1Password offers a mobile agent ([Bitwarden community](https://community.bitwarden.com/t/ssh-agent-on-mobile-apps-android-ios/82725)).

A future Kee Vault route is technically possible:

- an exported, caller-checked bound service or result-returning activity (`Binder.getCallingUid()` plus a signature allowlist);
- a small Termux helper that wakes Kee Vault for each request;
- signing in the shared Dart core, with the Flutter engine started as `AutofillActivity` already does.

It would help only Termux users and any client written to call it. GUI clients such as Termius, JuiceSSH and ConnectBot keep their own key stores.

**iOS** has no inter-app socket and no credential-provider type for SSH signing. Blink, Secure ShellFish and Termius each run in-app agents over their own keychains ([Secure ShellFish](https://apps.apple.com/me/app/ssh-client-secure-shellfish/id1336634154)). Kee Vault can export keys to them but cannot be their agent.

The most realistic mobile participation is **phone as remote signer**, the pattern Krypton pioneered. A desktop shim relays sign requests, paired once (for example with the SRP pairing already used for KeePassRPC), to the phone for biometric approval. Krypton itself is unmaintained, and its successor `akr` is in beta ([krypton-ios](https://www.github.com/kryptco/krypton-ios), [akamai/akr](https://github.com/akamai/akr)). It needs a relay, push notifications and pairing, so it belongs after the desktop agent and only if there is demand.

**On the web, a usable agent is not feasible**:

- An ordinary tab or PWA cannot listen on any socket or pipe.
- Chrome's Direct Sockets API (`TCPServerSocket`) works only inside Isolated Web Apps and offers no Unix domain sockets ([Direct Sockets](https://developer.chrome.com/docs/iwa/direct-sockets)).
- IWAs install only on enterprise-managed ChromeOS, plus a developer flag ([IWA introduction](https://developer.chrome.com/docs/iwa/introduction.md.txt)). From Chrome 143 they must also be on a Google-managed allowlist, with Windows, Mac and Linux support still to come ([IWA allowlist](https://developer.chrome.com/docs/iwa/allowlist)).
- An IWA build would also live at a separate `isolated-app://` origin with its own storage, and would still need a `socat` or `npiperelay` shim because `ssh` cannot speak TCP to an agent.

Helper-based routes exist but duplicate the desktop app. A Native Messaging host bridged through the Kee extension and the existing DOM-event bridge (`lib/kprpc/transport/event_session.dart`) would need a native install per browser. A localhost WebSocket bridge would also hit Chrome's Local Network Access prompt from Chrome 142 ([Chrome LNA](https://developer.chrome.com/blog/local-network-access)) and need `connect-src` changes to the strict CSP.

The only route with no native code is niche. Chrome's Secure Shell extension accepts `--ssh-agent=<extension id>` and forwards all authentication to another extension ([nassh options](https://chromium.googlesource.com/apps/libapps/+/HEAD/nassh/docs/options.md)), so the Kee extension could relay to the Kee Vault tab. WebAuthn cannot sign SSH challenges with vault-held keys at all.

The web verdict is therefore **no agent**. The web build gets the P5 key-management UI and points users to the desktop app.

## Risks and the questions a prototype must answer

| Risk | Likelihood / impact | Mitigation |
|---|---|---|
| The Windows `ssh-agent` service, 1Password or Bitwarden already owns `\\.\pipe\openssh-ssh-agent` | High / medium | Private pipe by default. Detect with `FILE_FLAG_FIRST_PIPE_INSTANCE` and a pipe probe, and show admin steps for the service |
| MSIX `LOCAL\` rule blocks fixed pipe names | Unknown / high for MSIX users | P0(b) on a real install. The zip build is unaffected |
| No tray on GNOME, or hide-on-close confuses users | Medium / high | Minimise fallback, a clear first-run explanation, and a setting that restores "close quits" |
| Interop regressions: KeePassXC drops constraints and unknown elements, 2.8 writes UTF-8, Strongbox behaviour unknown | Certain / medium | Read both encodings, write every element, keep Kee Vault policy outside the XML, cover with fixture tests from each client |
| Pure-Dart signer side channels | Low exploitability / high | Blinding, RFC 6979, approval gating, and the native signer by P4 |
| The Rust toolchain burdens CI and Flatpak builds | Medium / medium | P0(d) decides it. Fallback is the hardened Dart signer |
| Peer identity spoofing (PID reuse, fd passing, forged argv) | Medium / medium | uid or SID is the boundary. PID plus start time and handle-at-connect. Names are information only |
| Session-bind missing (PuTTY, Go and Rust clients) or unverifiable | Certain / low–medium | Treat as unknown, never as local. Constrained keys are refused on unbound connections |
| Approval fatigue for scripts | High / medium | Remember until lock per program. Opt-in "never ask" per key. Notifications rather than prompts |
| Flatpak PID namespace hides the program name | Likely / low | Prompts written to work without a name |
| Hostile key files trigger expensive KDF work | Low / medium | Caps on bcrypt rounds and Argon2 memory, lazy decryption, progress UI |

These questions should be settled by prototype before the matching phase starts:

1. Does `getRawOption` return `SO_PEERCRED` on Linux and `LOCAL_PEERPID`/`LOCAL_PEERTOKEN` on macOS, including under the App Sandbox and inside Flatpak (where the PID is expected to be 0)?
2. Can an installed full-trust MSIX create `\\.\pipe\openssh-ssh-agent` and Pageant's pipe without redirection, and can unpackaged `ssh.exe` and PuTTY reach them?
3. Do KeePassXC 2.8.0 and Strongbox read Kee Vault's UTF-16LE `KeeAgent.settings`, and do they keep unknown entry custom data (`KeeVault.SshAgent`) on edit? Does Kee Vault 1 keep both attachments and entry custom data, and are there KDBX 3.1 vaults where entry custom data is unavailable?
4. Does OpenSSH's `ssh` send `session-bind` before or after its identity list on a connection, and does it treat a `FAILURE` reply as harmless? This decides whether host-scoped key ordering is possible.
5. How long do `ssh`, PuTTY and Git wait for an agent reply? This decides the unlock-then-approve timeout.
6. Is RUSTSEC-2023-0071 resolved for the `rsa` crate version that would be used, or should RSA stay on the blinded Dart path?
7. What does RSA-4096 signing cost in Dart on the slowest supported desktop?
8. Can a sandboxed macOS app reliably resolve the real home path for display, and does any sandboxed path exceed the 104-byte limit with long user names or stage suffixes?

## Conclusion

The research turns the agent's hard questions away from cryptography and toward **app lifecycle and interoperability**. The signing core is small: two operations and two extensions out of RFC 9987. The decisions that matter are elsewhere. Closing the window must stop meaning "quit". The KeeAgent format must be treated as a shared dialect whose other speakers lose data, so Kee Vault can be the one client that reads everything and writes conservatively. And Windows must be treated as four transports, not one. Getting those right gives Kee Vault a position no current product holds: a cross-platform KDBX agent that serves Pageant as well as OpenSSH, enforces KeeAgent's destination constraints natively, and scopes approvals by forwarding and host.

Because the policy and parsing live in pure Dart behind a vault port, the same core can later serve an Android Termux bridge or a phone-as-signer relay without rework. The agent stays desktop-only for now because that is the only place the platforms allow one, not because of how the code is structured.
