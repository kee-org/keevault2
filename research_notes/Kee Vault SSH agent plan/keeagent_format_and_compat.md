# KeeAgent KDBX storage format, behaviour, and interoperability with other KDBX clients

Research date: 2026-12-04. Primary source: the local KeeAgent plugin packages, extracted (PLGX container: 12-byte header `0x65D90719 0x3DDD0503 0x00010000`, then TLV records `ushort type, uint32 length, data`; type 4 = file record containing nested TLV 1 = path, 2 = GZip data; type 0 = EOF):

- `/home/luckyrat/keepass/Plugins/KeeAgent.plgx` → PLGX creation time `2023-12-24T21:17:03Z`, `AssemblyVersion("0.13.6.0")`, extracted to `/tmp/claude-1000/keeagent_new/` (C# sources + `Reference/SshAgentLib.dll`, `BouncyCastle.Crypto.dll`, `Konscious.Security.Cryptography.Argon2.dll`).
- `/home/luckyrat/ubuntu2020/luckyrat/Downloads/KeeAgent.plgx` → PLGX creation time `2019-09-16T15:14:54Z`, `AssemblyVersion("0.11.1.0")`, extracted to `/tmp/claude-1000/keeagent_old/`.
- `/home/luckyrat/Downloads/keeagent/CHANGELOG.txt` (ships with the 0.13.6 DLL).

Citations of the form "PLGX 0.13.6 `File.cs`" refer to those extracted files; the same files are on GitHub at `https://github.com/dlech/KeeAgent/tree/master/KeeAgent` (verified to be unchanged for `EntrySettings.cs` since 2022-05-26 and for `ExtensionMethods.cs` since 2023-12-24 via the GitHub commits API).

---

## 1. Per-entry settings attachment: name, encoding, XML schema, defaults, versioning

### Takeaway
Per-entry settings are a KDBX **entry binary attachment named exactly `KeeAgent.settings`** containing a .NET `XmlSerializer` serialisation of the `EntrySettings` class, encoded as **UTF-16LE without a BOM** (with an `encoding="utf-16"` XML declaration). There is no explicit version field; schema evolution is purely additive (unknown elements ignored, missing elements keep constructor defaults). The 0.13.x schema added `UseDestinationConstraintWhenAdding` and `DestinationConstraints` to the 0.11-era schema.

### Cited Findings
- Constants: `settingsBinaryId = "KeeAgent.settings"` ("Name of binary attachment that contains keeagent settings") and an obsolete string-field id `settingsStringId = "KeeAgent.Settings"` (capital S; "name of string entry that contains KeeAgent settings (obsolete)") — PLGX 0.13.6 `ExtensionMethods.cs`; [GitHub ExtensionMethods.cs](https://github.com/dlech/KeeAgent/blob/master/KeeAgent/ExtensionMethods.cs). Same constants in PLGX 0.11.1.
- Reading: `Encoding.Unicode.GetString(settingsBinary.ReadData())` → `XmlReader.Create(new StringReader(...))` → `if (EntrySettingsSerializer.CanDeserialize(reader)) return Deserialize(...)`; otherwise `new EntrySettings()` (defaults). `Encoding.Unicode` in .NET is UTF-16 little-endian; `GetBytes` emits no BOM. — PLGX 0.13.6 `ExtensionMethods.GetKeeAgentSettings(PwEntry)`.
- Writing: `EntrySettingsSerializer.Serialize(new StringWriter(), settings)` then `binaries.Set("KeeAgent.settings", new ProtectedBinary(false, Encoding.Unicode.GetBytes(writer.ToString())))`. Comment in source: "string is protected just to make UI look cleaner" but the `ProtectedBinary` is constructed with `bEnableProtection = false`, i.e. **not** memory-protected / not flagged protected in KDBX. — PLGX 0.13.6 `ExtensionMethods.SetKeeAgentSettings(ProtectedBinaryDictionary, EntrySettings)`.
- Write guard: "only save if there is an existing entry or AllowUseOfSshKey is checked; this way we don't pollute entries that don't have SSH keys" — `if (binaries.Get(settingsBinaryId) != null || settings.AllowUseOfSshKey)`. So an attachment, once created, is kept (with `AllowUseOfSshKey=false`) when the user disables the feature; KeeAgent never deletes it. — same file.
- The entry dialog only writes settings if they changed: `if (optionsPanel.CurrentSettings != optionsPanel.InitialSettings) pwEntryForm.EntryBinaries.SetKeeAgentSettings(...)` (hooked to the OK button gaining focus). — PLGX 0.13.6 `KeeAgentExt.WindowAddedHandler`.
- Legacy migration with a side effect on read: if the entry has a string field `KeeAgent.Settings`, `GetKeeAgentSettings` moves it to the `KeeAgent.settings` binary (UTF-16 bytes), removes the string, and calls `entry.Touch(true)`. — PLGX 0.13.6 `ExtensionMethods.cs`. CHANGELOG Beta v0.5.0 (2014-04-22): "KeeAgent settings are now stored in a binary attached to each entry instead of in a string (Important: settings will be lost if you downgrade KeeAgent)" — `/home/luckyrat/Downloads/keeagent/CHANGELOG.txt`.
- `EntrySettings` properties, in declaration order, with constructor defaults (PLGX 0.13.6 `EntrySettings.cs`; [GitHub](https://github.com/dlech/KeeAgent/blob/master/KeeAgent/EntrySettings.cs)):
  - `AllowUseOfSshKey` (bool) = `false`
  - `AddAtDatabaseOpen` (bool) = `true`
  - `RemoveAtDatabaseClose` (bool) = `true`
  - `UseConfirmConstraintWhenAdding` (bool) = `false`
  - `UseLifetimeConstraintWhenAdding` (bool) = `false`
  - `LifetimeConstraintDuration` (uint, seconds) = `600`
  - `UseDestinationConstraintWhenAdding` (bool) = `false` *(new in 0.13.x)*
  - `DestinationConstraints` (`DestinationConstraint[]`, getter never returns null) = empty *(new in 0.13.x)*
  - `Location` (`LocationData`) = `new LocationData()`:
    - `SelectedType` (`LocationType?`, nullable) = `null`; enum values serialised via `[XmlEnum(Name = "attachment")]` / `[XmlEnum(Name = "file")]`
    - `AttachmentName` (string) = `""`
    - `SaveAttachmentToTempFile` (bool) = `false`
    - `FileName` (string) = `""`
- `DestinationConstraint` is annotated `[XmlType("Constraint")]` (so each array item element is `<Constraint>`) with properties `FromHost` (string), `FromHostKeys` (`KeySpec[]`), `ToUser` (string), `ToHost` (string), `ToHostKeys` (`KeySpec[]`); `KeySpec` has `HostKey` (string) and `IsCA` (bool). `HostKey` is parsed with `SshPublicKey.Parse(f.HostKey)` (an OpenSSH one-line public key such as `ssh-ed25519 AAAA... comment`; `SshPublicKey.Read` accepts OpenSSH one-line or RFC 4716 `---- BEGIN SSH2 PUBLIC KEY ----`). — PLGX 0.13.6 `EntrySettings.cs`, `ExtensionMethods.ToDestinationConstraint`, `UI/HostKeysDialog.cs`; [SshAgentLib SshPublicKey.cs](https://github.com/dlech/SshAgentLib/blob/master/SshAgentLib/Keys/SshPublicKey.cs).
- 0.11.1 schema: same fields minus `UseDestinationConstraintWhenAdding` and `DestinationConstraints`; same defaults (`AddAtDatabaseOpen = true`, `RemoveAtDatabaseClose = true`, `LifetimeConstraintDuration = 600`). — PLGX 0.11.1 `EntrySettings.cs`.
- GitHub history for `KeeAgent/EntrySettings.cs`: last change 2022-05-26 "Add UI for destination constraints"; before that 2022-05-06 "Drop separate key file options", 2022-02-03, and 2014-11-19 "Add lifetime constraint to password entry settings". — [GitHub commits API](https://api.github.com/repos/dlech/KeeAgent/commits?path=KeeAgent/EntrySettings.cs).
- When the user picks a location in the UI and none is set, `SelectedType` defaults to `Attachment`. — PLGX 0.13.6 `UI/KeyLocationPanel.cs` lines 82–83.
- On save of the entry dialog, KeeAgent validates: attachment type requires a non-empty `AttachmentName` that exists in the entry ("Attachment does not exist"); file type requires an existing file; `SelectedType == null` → "Must select attachment or file". — PLGX 0.13.6 `KeeAgentExt.PwEntryForm_EntrySaving`.

Example (reconstructed from the class definition and .NET `XmlSerializer` conventions — see Inferences for which formatting details are inferred), as a UTF-16LE string:

```xml
<?xml version="1.0" encoding="utf-16"?>
<EntrySettings xmlns:xsd="http://www.w3.org/2001/XMLSchema" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
  <AllowUseOfSshKey>true</AllowUseOfSshKey>
  <AddAtDatabaseOpen>true</AddAtDatabaseOpen>
  <RemoveAtDatabaseClose>true</RemoveAtDatabaseClose>
  <UseConfirmConstraintWhenAdding>false</UseConfirmConstraintWhenAdding>
  <UseLifetimeConstraintWhenAdding>false</UseLifetimeConstraintWhenAdding>
  <LifetimeConstraintDuration>600</LifetimeConstraintDuration>
  <UseDestinationConstraintWhenAdding>true</UseDestinationConstraintWhenAdding>
  <DestinationConstraints>
    <Constraint>
      <ToUser>git</ToUser>
      <ToHost>github.com</ToHost>
      <FromHostKeys />
      <ToHostKeys>
        <KeySpec>
          <HostKey>ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl</HostKey>
          <IsCA>false</IsCA>
        </KeySpec>
      </ToHostKeys>
    </Constraint>
  </DestinationConstraints>
  <Location>
    <SelectedType>attachment</SelectedType>
    <AttachmentName>id_ed25519</AttachmentName>
    <SaveAttachmentToTempFile>false</SaveAttachmentToTempFile>
    <FileName />
  </Location>
</EntrySettings>
```

The minimal XML that KeePassXC ≤ 2.7.x writes (and KeeAgent reads) is the same without the two destination-constraint elements; see section 6 for KeePassXC's exact writer.

### Inferences
- **Element ordering/formatting** in the example: .NET Framework/Mono `XmlSerializer.Serialize(TextWriter)` indents with 2 spaces, writes `xmlns:xsd` before `xmlns:xsi` on .NET Framework (KeePassXC copies that order), writes empty strings as `<FileName />`, omits `null` string properties entirely (so `FromHost`/`ToUser`/`ToHost` may be absent when null), writes a `null` nullable enum as `<SelectedType xsi:nil="true" />`, and writes `bool` as `true`/`false`, `uint` as decimal. In the `<Constraint>` element the property order is declaration order (`FromHost, FromHostKeys, ToUser, ToHost, ToHostKeys`). These are standard XmlSerializer behaviours, not verified by serialising on this machine (nothing was executed). A reader should be order-insensitive and tolerant of `xsi:nil`, missing elements and extra elements.
- **Reader tolerance**: `XmlSerializer` ignores unknown elements (raises `UnknownElement` but does not fail), and members missing from the XML keep the constructor's defaults. So an older KeeAgent reading 0.13 XML drops the destination-constraint data on its next save of that entry, and a newer KeeAgent reading minimal XML gets `AddAtDatabaseOpen = true` / `RemoveAtDatabaseClose = true` if those elements are missing. Element names are case-sensitive.
- **Encoding is the main compatibility hazard**: KeeAgent decodes the attachment as UTF-16LE unconditionally (no BOM sniffing). A UTF-8 attachment (as written by KeePassXC 2.8.0, see section 6) decodes to garbage; `XmlReader`/`CanDeserialize` will then most likely throw an `XmlException` rather than return false, and that exception is not caught in `GetKeeAgentSettings`. In `MainForm_FileOpened` the whole per-database loop is inside one `try { } catch { Debug.Fail }`, so one unreadable entry probably stops auto-loading of all later entries in that database. A compatible writer (Kee Vault) should therefore write UTF-16LE (no BOM, `encoding="utf-16"` declaration), and its reader should detect UTF-16LE vs UTF-8 (BOM, or `<\0` vs `<?` in the first bytes).
- **No explicit version field**: future KeeAgent versions would be expected to keep adding elements; a Kee Vault writer that rewrites the attachment must preserve unknown elements (or avoid rewriting when nothing changed) to avoid dropping data, as older KeeAgent and KeePassXC do.

### Gaps
- I did not decrypt a real KeeAgent-written attachment byte-for-byte (the KeeAgent repo has `KeeAgent/Test.kdbx` but its password was not looked up), so the exact whitespace and namespace order of the example are inferred from .NET behaviour, not observed.
- Whether KeePass's `ProtectedBinaryDictionary` compares attachment names case-insensitively (relevant to `KeeAgent.settings` vs other attachments) was not checked.

---

## 2. Where the private key lives, how the passphrase is obtained, accepted key formats

### Takeaway
The private key is either another **attachment on the same entry** (named by `Location/AttachmentName`) or an **external file path** (`Location/FileName`, with `~/` and `%ENV%` expansion). The passphrase is the **entry's Password field** (KeePass placeholders/references resolved), as UTF-8 bytes. KeeAgent 0.13 (SshAgentLib) accepts OpenSSH `openssh-key-v1`, legacy PEM `BEGIN RSA|DSA|EC PRIVATE KEY` (optionally encrypted), and PuTTY PPK v1/v2/v3 (v3 Argon2id/d/i). It does **not** accept PKCS#8 (`BEGIN PRIVATE KEY` / `BEGIN ENCRYPTED PRIVATE KEY`) or ssh.com private keys. Since 0.13 the public key must be obtainable: sibling attachments/files `<name>.pub` and `<name>-cert.pub` are used and take priority, and for PEM keys (which contain no public key) KeeAgent auto-creates a `<name>.pub` attachment.

### Cited Findings
- Attachment location: `binaries.Get(settings.Location.AttachmentName)` → `SshPrivateKey.Read(new MemoryStream(attachment.ReadData()))`; missing/empty name → `NoAttachmentException` ("No attachment specified in KeePass entry"). File location: `SshPrivateKey.Read(File.OpenRead(settings.Location.FileName.ExpandEnvironmentVariables()))`; `ExpandEnvironmentVariables` maps a leading `~/` to `%HOME%` then calls `Environment.ExpandEnvironmentVariables`. — PLGX 0.13.6 `ExtensionMethods.GetSshPrivateKey`, `ExpandEnvironmentVariables`.
- Public key lookup order (attachment case): `<AttachmentName>-cert.pub` attachment, then `<AttachmentName>.pub` attachment, then the public key embedded in the private key; file case: `<file>-cert.pub`, `<file>.pub`, then embedded. Doc comment: "In order of preference, this will use `<private>-cert.pub`, `<private>.pub`, or the public key included in the private key." `GetSshKey` throws `PublicKeyRequiredException` if none is found ("This key uses a legacy file format and requires a matching `.pub` public key file in the same location as the private key file."). — PLGX 0.13.6 `ExtensionMethods.TryGetSshPublicKey`, `GetSshKey`, `KeeAgentExt.AddEntry`.
- Write side effect at database open: for every entry with `AllowUseOfSshKey`, `entry.TryAddPubFileForLegacyFileFormat()` runs; if no public key can be found and the key is an attachment, it decrypts the private key with the entry password and writes a new attachment `<AttachmentName>.pub` (`entry.Binaries.Set(name, new ProtectedBinary(false, publicKey.ToArray()))`, no `Touch`); for a file it writes `<file>.pub` on disk. — PLGX 0.13.6 `ExtensionMethods.TryAddPubFileForLegacyFileFormat`, `KeeAgentExt.MainForm_FileOpened`. CHANGELOG v0.13.3 (2022-11-06) / GitHub commit 2022-10-16 "Separate public key from private key".
- Comment: "prefer public key comment if there is one, otherwise fall back to private key comment" (CHANGELOG v0.13.4: "Use encrypted private key file comment when possible"). Key source shown in the agent UI: `"{db name}: {group path}/{entry title}"`. — PLGX 0.13.6 `ExtensionMethods.GetSshKey`, `KeeAgentExt.AddEntry`.
- Passphrase: `SprEngine.Compile(entry.Strings.ReadSafe(PwDefs.PasswordField), new SprContext(entry, db, SprCompileFlags.Deref))` → `Encoding.UTF8.GetBytes(passphrase)` (so `{REF:...}` field references resolve). — PLGX 0.13.6 `ExtensionMethods.GetPassphrase`. CHANGELOG v0.13.3: "Fix compatibility with PuTTY private keys with non-ASCII passphrases."
- Format dispatch is by first line: `PuttyPrivateKey.FirstLineMatches` (`PuTTY-User-Key-File-`), `PemPrivateKey.FirstLineMatches` (regex `-----BEGIN (RSA|DSA|EC) PRIVATE KEY-----`), `OpensshPrivateKey.FirstLineMatches` (`-----BEGIN OPENSSH PRIVATE KEY-----`), else `FormatException("unsupported private key format")`. — [SshAgentLib SshPrivateKey.cs](https://github.com/dlech/SshAgentLib/blob/master/SshAgentLib/Keys/SshPrivateKey.cs), [PemPrivateKey.cs](https://github.com/dlech/SshAgentLib/blob/master/SshAgentLib/Keys/PemPrivateKey.cs).
- OpenSSH new format: auth magic `openssh-key-v1\0`; ciphers `none`, `aes256-cbc`, `aes256-ctr` only; KDFs `none`, `bcrypt`; "Only one key allowed." (no `chacha20-poly1305@openssh.com`, no `aes*-gcm`, no aes128/192). — [OpensshPrivateKey.cs](https://github.com/dlech/SshAgentLib/blob/master/SshAgentLib/Keys/OpensshPrivateKey.cs).
- PEM: encrypted if a `DEK-Info` header is present; decrypted with BouncyCastle `OpenSsl.PemReader` + password finder; `new SshPrivateKey(null /* no public key */, isEncrypted, false, decrypt)`. — [PemPrivateKey.cs](https://github.com/dlech/SshAgentLib/blob/master/SshAgentLib/Keys/PemPrivateKey.cs).
- PuTTY: versions `"1"`, `"2"`, `"3"` accepted; encryption `none` or `aes256-cbc`; v3 KDF `Argon2id`/`Argon2d`/`Argon2i` with `Argon2-Memory`, `Argon2-Passes`, `Argon2-Parallelism`, `Argon2-Salt` headers; MAC/hash verified ("corrupt file"). — [PuttyPrivateKey.cs](https://github.com/dlech/SshAgentLib/blob/master/SshAgentLib/Keys/PuttyPrivateKey.cs); CHANGELOG v0.13.1 (2022-07-17) "Add support for PuTTY Private Key (.ppk) v3 file format".
- Key algorithms in the bundled `SshAgentLib.dll` (strings): RSA (SHA-1/SHA-256/SHA-512 signatures), DSA, ECDSA, Ed25519, Ed448, `sk-ecdsa-sha2-nistp256`, `sk-ssh-ed25519` and `-cert-v01` certificate variants, plus SSH1 RSA blobs. — `strings` on `/tmp/claude-1000/keeagent_new/Reference/SshAgentLib.dll`; CHANGELOG v0.13.6 "Fix incomplete implementation of ED448 keys".
- Keys with a KDF (bcrypt/Argon2) are decrypted behind a progress dialog unless the global `DisableKeyDecryptionProgressBar` option is set. — PLGX 0.13.6 `ExtensionMethods.GetSshKey`.
- `SaveAttachmentToTempFile`: on load, writes the attachment to `<temp>/KeeAgent/<AttachmentName>` (dir chmod 700, file chmod 600) and deletes it when the key is removed; path exposed via placeholders `{KEEAGENT:KEYFILEPATH}` and `{KEEAGENT:IDENTFILEOPT}` (`-i "<path>"`). — PLGX 0.13.6 `KeeAgentExt.AddEntry`, `RemoveKey`, `SprEngine_FilterCompile`; [KeeAgent docs tips-and-tricks.rst](https://github.com/dlech/KeeAgent/blob/master/doc/usage/tips-and-tricks.rst).

### Inferences
- For Kee Vault, the realistic interoperable profile is: private key as an attachment in OpenSSH `openssh-key-v1` format (unencrypted or `aes256-ctr` + `bcrypt`, which is the `ssh-keygen` default), passphrase in the Password field, optional `<name>.pub` attachment. That combination is read by KeeAgent, KeePassXC and Strongbox. Keys generated or re-encrypted with `chacha20-poly1305@openssh.com` would fail in KeeAgent.
- A Kee Vault reader should expect, and not delete, KeeAgent-generated `<name>.pub` / `<name>-cert.pub` attachments and should use them for public-key identity (matching keys for removal) before parsing the private key.
- External-file locations (`SelectedType=file`) are machine-specific paths; mobile/web clients cannot use them and should keep them but treat them as unavailable.

### Gaps
- I did not test which PEM `DEK-Info` ciphers BouncyCastle accepts here (typically DES-EDE3-CBC and AES-128/192/256-CBC).

---

## 3. Database-level settings and global plugin options

### Takeaway
KeeAgent has exactly one database-level setting, stored in KDBX **Meta `CustomData` under key `KeeAgent.Settings`** as an XML-serialised `DatabaseSettings` with a single boolean `AllowAutoLoadExpiredEntryKey`. Everything else (agent mode, sockets, confirmation, notifications) is a per-installation global option in the KeePass config file (`KeePass.config.xml` custom config), not in the KDBX.

### Cited Findings
- `GetKeeAgentSettings(PwDatabase)`: `aDatabase.CustomData.Get("KeeAgent.Settings")` → XmlSerializer of `DatabaseSettings`; `SetKeeAgentSettings(PwDatabase, …)` writes `aDatabase.CustomData.Set("KeeAgent.Settings", writer.ToString())` (a string in Meta CustomData, so no UTF-16 byte issue). `class DatabaseSettings { public bool AllowAutoLoadExpiredEntryKey { get; set; } }` (default `false`). — PLGX 0.13.6 `ExtensionMethods.cs`, `DatabaseSettings.cs`; identical in PLGX 0.11.1.
- `AllowAutoLoadExpiredEntryKey` is consulted only at database open: expired entries are skipped unless it is true (`if (entry.Expires && entry.ExpiryTime <= dtNow && !e.Database.GetKeeAgentSettings().AllowAutoLoadExpiredEntryKey) continue;`). The "load all keys in group" command always skips expired entries. — PLGX 0.13.6 `KeeAgentExt.MainForm_FileOpened`, `GroupContextMenuLoadKeysMenuItem_Click`; CHANGELOG v0.13.6 "Fix checking expired entries using incorrect time zone. Fix incorrectly loading expired entries when loading a group."
- KeeAgent docs: "The global options are saved in the KeePass configuration file, so they only affect a single installation. The password entry options are saved in the database file." — [options.rst](https://github.com/dlech/KeeAgent/blob/master/doc/usage/options.rst).
- Global option keys (KeePass `CustomConfig`) and code defaults: `KeeAgent.AlwaysConfirm` (false), `KeeAgent.ShowBalloon` (true), `KeeAgent.LoggingEnabled` (false), `KeeAgent.LogFileName` (default `MyDocuments/KeeAgent.log`), `KeeAgent.AgentMode` (`Auto`, values `Auto|Server|Client` of SshAgentLib `AgentMode`), `KeeAgent.UnlockOnActivity` (false), `KeeAgent.UseCygwinSocket`/`KeeAgent.CygwinSocketPath`, `KeeAgent.UseMsysSocket`/`KeeAgent.MsysSocketPath`, `KeeAgent.UseWslSocket`/`KeeAgent.WslSocketPath`, `KeeAgent.UseWindowsOpenSshPipe` (false), `KeeAgent.UnixSocketPath`, `KeeAgent.UserPicksKeyOnRequestIdentities` (false), `KeeAgent.IgnoreMissingExternalKeyFilesName` (sic, false), `KeeAgent.DisableKeyDecryptionProgressBar` (false); obsolete `KeeAgent.Notification` (`AlwaysAsk|AskOnce|Balloon|Never`) is migrated to AlwaysConfirm/ShowBalloon and cleared. — PLGX 0.13.6 `KeeAgentExt.cs` (constants, `LoadOptions`, `SaveGlobalOptions`), `Options.cs`, `NotificationOptions.cs`.
- Documented meanings: Agent Mode Auto ("If another agent is running, then it starts in Client mode, otherwise it will start in Agent mode"), Agent, Client ("load keys stored in KeePass into Pageant"); "Always require confirmation … overrides the per-entry Use confirm constraint"; notification balloon (Windows only); "Show selection dialog when a client program requests a list of keys" (workaround for servers' ~6-key limit); "Enable agent for Windows OpenSSH"; Cygwin/msysGit/WSL1 socket files (Windows only, Agent mode only), with the warning that Cygwin/MSYS sockets also listen on 127.0.0.1 without authentication. — [options.rst](https://github.com/dlech/KeeAgent/blob/master/doc/usage/options.rst).
- Discrepancy: docs say "Unlock all databases when a client sends a request: (default: enabled)" but code reads `config.GetBool(unlockOnActivityOptionName, false)`. — [options.rst](https://github.com/dlech/KeeAgent/blob/master/doc/usage/options.rst) vs PLGX 0.13.6 `KeeAgentExt.LoadOptions`.

### Inferences
- Kee Vault need only preserve Meta CustomData `KeeAgent.Settings` (and could honour `AllowAutoLoadExpiredEntryKey`). It is a whole-value string, so standard KDBX Meta CustomData merge (per item, KDBX 4.1 has per-item LastModificationTime) applies.

### Gaps
- None material.

---

## 4. KeeAgent runtime behaviour (load/unload, constraints, modes)

### Takeaway
On database open/unlock, KeeAgent adds every non-recycled, non-expired entry with `AllowUseOfSshKey && AddAtDatabaseOpen`, applying the entry's confirm/lifetime/destination constraints (plus the global AlwaysConfirm). On database close (KeePass locking closes the database) it removes keys of entries with `RemoveAtDatabaseClose`, matching by public key blob. In Agent mode KeeAgent is itself the agent (Pageant window, Windows OpenSSH named pipe, Cygwin/MSYS/WSL1 sockets on Windows; a Unix socket on Linux/macOS); in Client mode it pushes keys into an external agent (Pageant or `SSH_AUTH_SOCK`).

### Cited Findings
- Load on open: iterates `RootGroup.GetEntries(true)`, skips Recycle Bin entries, skips expired (unless DB setting), requires `AllowUseOfSshKey`, then `AddAtDatabaseOpen` → `AddEntry`. On error asks "Do you want to attempt to load additional keys?" (unless `IgnoreMissingExternalKeyFiles` and the error is file-not-found). Does nothing if the (agent-mode) agent is locked. — PLGX 0.13.6 `KeeAgentExt.MainForm_FileOpened`.
- Unload: `FileClosingPost` collects keys (via `TryGetSshPublicKey` matched with `matchKey.Matches(k.GetPublicKeyBlob())`) for entries with `AllowUseOfSshKey && RemoveAtDatabaseClose` (not recycled), `FileClosed` removes them. — PLGX 0.13.6 `KeeAgentExt.MainForm_FileClosing`, `MainForm_FileClosed`. Docs: "Remove key from agent when database is closed/locked". — [options.rst](https://github.com/dlech/KeeAgent/blob/master/doc/usage/options.rst).
- Constraints at add: `UseConfirmConstraintWhenAdding` → confirm constraint; `UseLifetimeConstraintWhenAdding` → lifetime `LifetimeConstraintDuration` seconds; `UseDestinationConstraintWhenAdding` → `key.DestinationConstraint = settings.DestinationConstraints.ToDestinationConstraint()`, built as `Constraint(Hop(user=null, FromHost, FromHostKeys), Hop(ToUser, ToHost, ToHostKeys))`; global `AlwaysConfirm` adds confirm if missing. In Client mode with Pageant no constraints are sent ("Pageant does not support constraints") and the key is removed first because "Pageant errors if you try to add a key that is already loaded". — PLGX 0.13.6 `KeeAgentExt.AddEntry`, `ExtensionMethods.ToDestinationConstraint`.
- Destination constraints implement OpenSSH's `restrict-destination-v00@openssh.com` agent extension (CHANGELOG v0.13.1 "Add support for OpenSSH destination constraints"; v0.13.5 "Fix validation of DSA and ECDSA keys in OpenSSH destination constraint extension"); SshAgentLib includes `Extension/DestinationConstraint.cs` and `Extension/SessionBind.cs` (session-bind@openssh.com, which the destination-constraint checks rely on). — `/home/luckyrat/Downloads/keeagent/CHANGELOG.txt`; [SshAgentLib tree](https://github.com/dlech/SshAgentLib/tree/master/SshAgentLib/Extension); [OpenSSH agent restriction](https://www.openssh.com/agent-restrict.html).
- Agent startup: Windows non-Client → `PageantAgent` (throws `PageantRunningException` if Pageant already runs; in Auto mode falls back to client), then optional Cygwin/MSYS/WSL sockets and Windows OpenSSH pipe; Unix non-Client → `UnixAgent` only if mode is Server or `SSH_AUTH_SOCK` is empty, listening on `UnixSocketPath` (warns if unset); otherwise `PageantClient` / `UnixClient`. — PLGX 0.13.6 `KeeAgentExt.Initialize`.
- Other behaviour: `UnlockOnActivity` reopens locked databases when an agent message arrives (with a 1 s main-thread liveness check); `UserPicksKeyOnRequestIdentities` shows a key picker on identity listing; KeyUsed balloon shows requesting process; agent can be locked separately from databases. — PLGX 0.13.6 `KeeAgentExt.PageantAgent_MessageReceived`, `FilterKeyList`, `PageantAgent_KeyUsed`.

### Inferences
- `RemoveAtDatabaseClose` and `AddAtDatabaseOpen` semantics map naturally to Kee Vault's vault lock/unlock. Destination constraints require Kee Vault's agent (or the external agent in client mode) to support the restrict-destination extension and session-bind; OpenSSH's ssh-agent ≥ 8.9 does.

### Gaps
- Confirm-dialog UI details (SshAgentLib `Default.ConfirmCallback`) were not examined.

---

## 5. Release status and maintenance

### Takeaway
Latest KeeAgent release is **v0.13.8 (2024-05-26)**; the local Dec 2023 PLGX is v0.13.6. No storage-format changes since v0.13.1 (2022). The project is effectively dormant: last code commit May 2024, last push July 2024 (dependabot), 75 open issues, not archived.

### Cited Findings
- Releases: v0.13.8 published 2024-05-26 ("Fix plugin breaks dialogs in KeePass when running on Mono."), v0.13.7 2024-05-04 ("Fix focus issues with confirmation dialog"), v0.13.6 2023-12-24, v0.13.5 2023-03-26, v0.13.4 2023-02-04, v0.13.3 2022-11-07. — [GitHub releases API](https://api.github.com/repos/dlech/KeeAgent/releases).
- Repo: `pushed_at` 2024-07-06, `archived: false`, `open_issues_count: 75`; last commits: 2024-06-18 doc dependency bump, 2024-05-26 "v0.13.8". SshAgentLib last push 2024-05-05. — [GitHub repo API](https://api.github.com/repos/dlech/KeeAgent), [SshAgentLib](https://api.github.com/repos/dlech/SshAgentLib).
- v0.13.6 changed the minimum KeePass version to 2.50; v0.13.1 bumped .NET to 4.6.2. — `/home/luckyrat/Downloads/keeagent/CHANGELOG.txt`.

### Inferences
- The format is stable and unlikely to change; KeePassXC is now the de-facto steward of the de-facto format (and has just diverged on encoding, see below).

### Gaps
- I did not review the 75 open KeeAgent issues individually for format-related bugs.

---

## 6. KeePassXC's SSH agent integration and its compatibility with KeeAgent.settings

### Takeaway
KeePassXC is an agent **client** only (adds/removes keys in OpenSSH ssh-agent, Windows OpenSSH agent pipe and/or Pageant). It reads and writes `KeeAgent.settings`, honours only the 0.11-era fields (no destination constraints) and **drops unknown elements when it rewrites**. Its default when an element is missing is `false` for AddAtDatabaseOpen/RemoveAtDatabaseClose (KeeAgent: `true`). Its writer produced UTF-16 for KeeAgent's sake up to 2.7.x, but **KeePassXC 2.8.0 (2026-10-21, Qt 6) writes UTF-8**, which the original KeeAgent cannot read. KeePassXC deletes the attachment when settings return to defaults. It only parses OpenSSH-format and PEM keys (no PPK).

### Cited Findings
- Docs: "SSH Agent integration _does not_ provide an agent itself but works as a client for any agent implementation that is OpenSSH compatible"; Windows supports "_PuTTY Pageant_ and _OpenSSH for Windows 10_"; "KeePassXC only supports keys in the _OpenSSH_ format." — [SSHAgent.adoc (2.8.0)](https://github.com/keepassxreboot/keepassxc/blob/2.8.0/docs/topics/SSHAgent.adoc).
- Socket: `SSH_AUTH_SOCK` (with a user override) on Unix; `\\.\pipe\openssh-ssh-agent` on Windows; Pageant via `FindWindowA("Pageant", "Pageant")`. — [SSHAgent.cpp (2.8.0)](https://github.com/keepassxreboot/keepassxc/blob/2.8.0/src/sshagent/SSHAgent.cpp).
- Reader: requires root `EntrySettings`; recognises `AllowUseOfSshKey`, `AddAtDatabaseOpen`, `RemoveAtDatabaseClose`, `UseConfirmConstraintWhenAdding`, `UseLifetimeConstraintWhenAdding`, `LifetimeConstraintDuration`, and inside `Location`: `SelectedType`, `AttachmentName`, `SaveAttachmentToTempFile`, `FileName`; everything else is "Skipping element" via `skipCurrentElement()`. Booleans are true if the text starts with "t" (case-insensitive); ints via `toInt()`. — [KeeAgentSettings.cpp (develop/2.8.0)](https://github.com/keepassxreboot/keepassxc/blob/develop/src/sshagent/KeeAgentSettings.cpp).
- Defaults (`reset()`): `m_allowUseOfSshKey=false`, `m_addAtDatabaseOpen=false`, `m_removeAtDatabaseClose=false`, confirm/lifetime false, `m_lifetimeConstraintDuration=600`, `m_selectedType="file"`, empty names. — same file.
- Writer (`toXml`): `QXmlStreamWriter`, auto-format indent 2, `writeStartDocument()`, `<EntrySettings xmlns:xsd="http://www.w3.org/2001/XMLSchema" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">`, then the six top-level elements in KeeAgent order, `<Location>` with `SelectedType`, `AttachmentName` (empty element if empty), `SaveAttachmentToTempFile`, `FileName` (empty element if empty). No destination-constraint elements. — same file.
- Encoding history: 2.7.9 `toXml` had `// real KeeAgent can only read UTF-16` and `writer.setCodec(QTextCodec::codecForName("UTF-16"))` ([2.7.9 source](https://github.com/keepassxreboot/keepassxc/blob/2.7.9/src/sshagent/KeeAgentSettings.cpp)); the Qt6 port (commit 7c7ca4575e, 2026-05-04) transcoded to UTF-16 with `QStringEncoder`; commit bbd4423a30 (2026-05-18, "Fix saving SSH Agent settings", fixes #13351 "SSH Agent attachment not saving") removed that and returns UTF-8, with the message: "This unfortunately breaks backwards compatibility with the _original_ KeeAgent plugin for KeePass2. Qt6 refuses to write XML in UTF-16 format, so we have to use UTF-8. This should not be a big deal at all since our SSH agent integration has surpassed the original KeeAgent with features at this point." 2.8.0's `toXml` ends with `return ba;` (UTF-8). — [commit bbd4423a30](https://github.com/keepassxreboot/keepassxc/commit/bbd4423a30da1ab194221fb34f4e16d17c5666c1), [issue #13351](https://github.com/keepassxreboot/keepassxc/issues/13351), [2.8.0 source](https://github.com/keepassxreboot/keepassxc/blob/2.8.0/src/sshagent/KeeAgentSettings.cpp).
- KeePassXC releases: 2.8.0 on 2026-10-21 (beta1 2026-09-23), 2.7.12 on 2026-03-10, 2.7.11 2025-11-23. 2.8.0 notes include "SSH Agent: Add support for generating RSA, ECDSA, and Ed25519 keys [#7215]", "SSH Agent: Prevent recursive updates when changing entry settings and attachments [#13068]", and a Pageant shared-memory naming security fix [#13680]. — [GitHub releases API](https://api.github.com/repos/keepassxreboot/keepassxc/releases), [2.8.0 release](https://github.com/keepassxreboot/keepassxc/releases/tag/2.8.0).
- `toEntry`: if `isDefault()` the `KeeAgent.settings` attachment is removed, otherwise `attachments()->set("KeeAgent.settings", toXml())`. — [KeeAgentSettings.cpp](https://github.com/keepassxreboot/keepassxc/blob/develop/src/sshagent/KeeAgentSettings.cpp); related history: issues [#4594](https://github.com/keepassxreboot/keepassxc/issues/4594) / [#4595](https://github.com/keepassxreboot/keepassxc/issues/4595) "Reset settings when KeeAgent.settings is removed" (2020).
- Key loading: attachment `attachments->value(m_attachmentName)` or file (env-substituted; **relative paths resolved against the database file's directory**; max 1 MiB); `key.parsePKCS1PEM(data)`; decrypt with the entry's `password()`; if the key comment is empty it becomes `"<username>@<fileName>"`. — same file.
- `OpenSSHKey::parsePKCS1PEM` handles `-----BEGIN OPENSSH PRIVATE KEY-----` (`openssh-key-v1`, bcrypt KDF, OpenSSH cipher names; "AES-256/GCM is currently not supported") and traditional PEM with `Proc-Type: 4,ENCRYPTED` / `DEK-Info` (MD5-based KDF). — [OpenSSHKey.cpp (2.8.0)](https://github.com/keepassxreboot/keepassxc/blob/2.8.0/src/sshagent/OpenSSHKey.cpp).
- Agent requests: `SSH_AGENTC_ADD_ID_CONSTRAINED` when lifetime, confirm or `sk-` key; sends `SSH_AGENT_CONSTRAIN_LIFETIME` (uint32 seconds), `SSH_AGENT_CONSTRAIN_CONFIRM`, and for security keys the `sk-provider@openssh.com` extension. On unlock: for every non-recycled entry with `allowUseOfSshKey && addAtDatabaseOpen`, add (decrypting). No expiry check. On lock: remove keys of that database flagged `removeAtDatabaseClose`. — [SSHAgent.cpp (2.8.0)](https://github.com/keepassxreboot/keepassxc/blob/2.8.0/src/sshagent/SSHAgent.cpp).
- Destination constraints: PR [#10252](https://github.com/keepassxreboot/keepassxc/pull/10252) "ssh-agent: Implement destination constraints" (loads them "from KeeAgent.settings into the ssh-agent", "For now there is no UI so configuration must be done in KeePass2/KeeAgent"), opened 2024-02-01, still open/unmerged. Its author notes the OpenSSH spec is "partly misleading" (constraints are enveloped but keyspecs appended; extra reserved string fields; real structure taken from `ssh-add`'s `authfd.c`).

### Inferences
- **Round-trip loss**: any entry edited in KeePassXC (any version) that had KeeAgent destination constraints loses them. Any entry saved by KeePassXC 2.8.0+ gets a UTF-8 `KeeAgent.settings` that the original KeeAgent (UTF-16-only reader) cannot read. Kee Vault should read both encodings and decide which to write; UTF-16LE is the only encoding all three (KeeAgent, KeePassXC ≤2.7 and, by Qt's XML encoding detection, very likely 2.8) can read.
- KeePassXC 2.8.0 reading KeeAgent's UTF-16 attachments: `QXmlStreamReader` detects UTF-16 from the byte pattern / `encoding="utf-16"` declaration, so reading probably still works (the commit only changed the writer). Not tested.
- Missing-element defaults differ (KeePassXC `false` vs KeeAgent `true` for Add/Remove), and KeePassXC's "file" default for `SelectedType` differs from KeeAgent's `null`. A Kee Vault writer should always write every element explicitly.
- KeePassXC resolves relative `FileName` against the database directory, KeeAgent does not (it expands env vars / `~/` only).

### Gaps
- Whether KeePassXC 2.8.0's key generator names the generated attachment in a particular way, or writes a `.pub` attachment, was not checked.
- Whether `Entry::password()` in KeePassXC resolves field references before use as the passphrase was not checked.

---

## 7. Other KDBX clients

### Takeaway
Besides KeeAgent and KeePassXC, only **Strongbox (macOS, Pro)** implements an SSH agent with the KeeAgent format. KeeWeb, KeePassDX, KeePass2Android, MacPass and KeePassium have no SSH-agent support, only open feature requests. Mobile/non-supporting clients matter mainly because they must preserve the attachments unchanged.

### Cited Findings
- Strongbox: "We use the same `KeeAgent.settings` XML configuration file stored as an attachment with the entry"; it aims for compatibility with KeeAgent and KeePassXC; limitations: external files unsupported ("All Keys must be stored within the database"), "Timed constraints are not supported", add/remove constraints unsupported; keys must be RSA or Ed25519 in "standard OpenSSH format" (legacy `BEGIN RSA` keys must be converted with `ssh-keygen`); passphrase-protected imported keys need the password field set; Strongbox is the agent itself (an `IdentityAgent` socket) with per-process approval prompts; "SSH Agent is a Pro feature available for KeePass 2.x databases on macOS only." — [Strongbox KB: Use Strongbox As Your SSH Agent](https://strongbox.reamaze.com/kb/ssh-agent/ssh-agent).
- Strongbox has an open request (2024-03-19) to support OpenSSH destination restrictions; the developer said "it is unlikely we can schedule work on this anytime soon". — [Strongbox #772](https://github.com/strongbox-password-safe/Strongbox/issues/772).
- KeePassium: open feature request "SSH agent" (2025-02-01), still open with 2026 comments asking for it. — [KeePassium #425](https://github.com/keepassium/KeePassium/issues/425).
- KeeWeb: open request "The offer to add integration with ssh-agent as in keepassxc" (2019-03-22). — [KeeWeb #1145](https://github.com/keeweb/keeweb/issues/1145).
- KeePassDX: open request "Unlocking the wallet adds ssh keys in the ssh agent" (2022-01-18); closed report "The app strips the attached SSH keys" (2025-10-02; reporter later found a new test DB worked and the cause was not established). — [KeePassDX #1202](https://github.com/Kunzisoft/KeePassDX/issues/1202), [KeePassDX #2193](https://github.com/Kunzisoft/KeePassDX/issues/2193).
- KeePass2Android: open request "add new feature as ssh-agent" (2017-11-24). — [keepass2android #134](https://github.com/PhilippC/keepass2android/issues/134).
- MacPass: open request "Support for SSH agent" (2015-05-30). — [MacPass #342](https://github.com/MacPass/MacPass/issues/342).

### Inferences
- Kee Vault 2 would be the first cross-platform (including mobile/web storage) client after KeePassXC/Strongbox to handle this format; on mobile/web it can at least display/manage keys and preserve attachments, while acting as an agent only on desktop.

### Gaps
- Strongbox's exact reading/writing of fields and its write encoding (UTF-8 or UTF-16) are not documented and its current source was not inspected.
- No first-party statements found on KeeWeb's maintenance status for this feature beyond the open issue.

---

## 8. Competing formats and pitfalls of the KeeAgent format

### Takeaway
There is no competing per-entry SSH format in the KDBX ecosystem: KeePassXC and Strongbox both use `KeeAgent.settings`. The pitfalls are: XML-in-attachment with a fixed UTF-16LE encoding (now broken by KeePassXC 2.8), field-loss on rewrite by clients that know fewer fields, defaults that differ between implementations, KeeAgent's silent write side effects (`.pub` attachments, legacy migration), attachment-name coupling, and entry-level (not attachment-level) merge.

### Cited Findings
- Format divergences listed in sections 1 and 6: UTF-16 vs UTF-8 ([commit bbd4423a30](https://github.com/keepassxreboot/keepassxc/commit/bbd4423a30da1ab194221fb34f4e16d17c5666c1)), dropped `DestinationConstraints` ([KeeAgentSettings.cpp](https://github.com/keepassxreboot/keepassxc/blob/develop/src/sshagent/KeeAgentSettings.cpp)), default differences (same), attachment deleted at defaults by KeePassXC vs kept by KeeAgent (PLGX 0.13.6 `ExtensionMethods.SetKeeAgentSettings`).
- KeeAgent writes into the database at open time (`<AttachmentName>.pub` creation for keys without an embedded public key, and migration of the legacy `KeeAgent.Settings` string field with `Touch(true)`). — PLGX 0.13.6 `ExtensionMethods.TryAddPubFileForLegacyFileFormat`, `GetKeeAgentSettings`.
- Settings binaries and generated `.pub` binaries are created with `new ProtectedBinary(false, …)` (unprotected). — PLGX 0.13.6 `ExtensionMethods.cs`.
- `Location/AttachmentName` refers to another attachment by name, and `.pub`/`-cert.pub` are found by name convention, so renaming the key attachment in a client that does not update `KeeAgent.settings` breaks the link ("Attachment does not exist"). — PLGX 0.13.6 `KeeAgentExt.PwEntryForm_EntrySaving`, `ExtensionMethods.TryGetSshPublicKey`.

### Inferences
- **KDBX4 binary pool**: attachments are stored once in the inner header and referenced by index from entries and history; identical `KeeAgent.settings` bytes or keys across entries/history are deduplicated by writers that pool by content (KeePass does). Because the attachment bytes depend on encoding and whitespace, a client that rewrites settings with different formatting creates new pool items and history churn even when values are unchanged; write only on a real change.
- **Protection flag**: KeeAgent marks its binaries unprotected; preserve each binary's existing protection flag on round-trip. The private key attachment's protection depends on how the user attached it.
- **Merge**: KeePass-style synchronisation merges entries as a whole (newest `LastModificationTime` wins, the other goes to history), so the settings attachment and the key attachment always travel together. KeeAgent's `.pub` auto-creation does not `Touch` the entry, so it can be lost on merge if the other side's copy is newer (it is regenerated at next open). Kee Vault's merge (kdbx.dart) should keep the entry-level semantics.
- **Security**: the private key sits as an ordinary attachment, and its passphrase is the entry password, so anyone with the unlocked vault has both; `SaveAttachmentToTempFile` writes plaintext key material to disk; these properties are inherent to the format.
- **Recommended Kee Vault profile**: read `KeeAgent.settings` in UTF-16LE (with or without BOM) or UTF-8; tolerate missing/extra elements and `xsi:nil`; write UTF-16LE no-BOM with the .NET-style declaration and every element explicitly present, including `UseDestinationConstraintWhenAdding` and `DestinationConstraints`; preserve unknown elements; never delete the attachment just because values are default (KeeAgent behaviour); honour Recycle Bin and expiry (plus Meta CustomData `KeeAgent.Settings`/`AllowAutoLoadExpiredEntryKey`); keep `.pub`/`-cert.pub` sibling attachments.

### Gaps
- KDBX-level custom-data alternatives (e.g. entry CustomData keys for SSH) were searched for but no client using one was found; KeePassXC 2.8.0 still uses only the attachment.
- 1Password/Bitwarden SSH key item types exist outside the KDBX ecosystem and were out of scope.
