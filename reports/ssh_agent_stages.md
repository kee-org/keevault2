# SSH agent: implementation stages

This breaks `reports/Kee Vault SSH agent plan.md` (called "the plan" below) into stages that one implementation agent can
finish and that can be verified on their own. Each stage names the plan sections it implements, the files it owns, what
it depends on, and how it is checked. The stages run in the order of the table at the end, some in parallel.

Scope of this run (decided by the project owner):

- All Dart code and everything Linux is implemented and verified on this Linux machine.
- macOS and Windows native code (Swift, C++) is **written but cannot be built or run here**. It is marked
  `// UNVERIFIED: written on Linux, not yet built on <OS>` at the top of each such file, and listed in the manual
  checklist (stage 3C).
- The native Rust signer is attempted for Linux x64 (stages 0B and 4D). Other targets are written, not built.
- New dependencies already approved: `cryptography` (pure-Dart Ed25519), `tray_manager`, `local_notifier` (later removed: it forced libnotify on Linux builds). Moving
  `xml` from `dev_dependencies` to `dependencies` is also approved. Ask before adding anything else.
- P6 (optional reach) is out of scope.

## Rules for every stage

1. Read `CLAUDE.md`, the plan sections your stage names, this file's "Shared layout" section, and the code of the
   stages you depend on before writing anything. Copy the patterns of `lib/kprpc/` where the plan says so.
2. **Flutter and Dart commands must run outside the Bash sandbox** (`dangerouslyDisableSandbox: true`), because the FVM
   wrapper writes to the SDK cache. Use `fvm flutter ...` and `fvm dart ...`. Examples:
   `fvm flutter test test/ssh_agent/protocol/`, `fvm flutter analyze`, `fvm dart format -l 120 lib/ssh_agent test/ssh_agent`.
3. Style: page width 120 (`fvm dart format -l 120`), single quotes, every fire-and-forget future wrapped in
   `unawaited(...)`, no `discarded_futures`. Material widgets come from `package:material_ui/material_ui.dart`, never
   `package:flutter/material.dart`, and never `.adaptive` constructors. Logging only through `l` from
   `lib/logging/logger.dart`.
4. **Web safety**: no file under `lib/ssh_agent/` may import `dart:io`, `dart:isolate` or `dart:ffi` unless its name ends
   in `_io.dart` or `_ffi.dart` and it is reached only through a conditional import
   (`import 'x_stub.dart' if (dart.library.io) 'x_io.dart'`). Files under `lib/ssh_agent/{protocol,keys,keeagent,crypto,policy,agent}/`
   must not import Flutter or `material_ui` either. `test/ssh_agent/web_safety_test.dart` (stage 1A) enforces this.
5. **Never log, print or put in an exception message**: private-key bytes, passphrases, decrypted data, signature
   payloads, signatures, session ids, socket payloads. Log only key types, counts, fingerprints, message type numbers and
   error codes.
6. Bytes are `Uint8List`. Comparisons of secret-derived bytes (MACs, check ints) use a constant-time compare (see
   `lib/kprpc/session/constant_time.dart`).
7. Tests go in `test/ssh_agent/<layer>/` mirroring `lib/ssh_agent/<layer>/`. Fixtures go in `test/ssh_agent/fixtures/`
   and `test/ssh_agent/vectors/`.
8. Only edit the files your stage owns, plus small additive changes to shared files that the stage names. If you find you
   must change anything else (an earlier stage's code, `pubspec.yaml`, CI), make the smallest change and **list it in your
   report**. Do not refactor unrelated code.
9. **Do not commit, push, or create branches.** The coordinator verifies and commits each stage.
10. Done means: the stage's tests pass, `fvm flutter analyze` is clean for the whole project, the changed files are
    formatted, and nothing in the stage's "Must" list is skipped. If something cannot be done, say exactly what and why
    rather than stubbing it silently. A `// TODO` is only acceptable when the brief allows it.
11. Your final message is your report: files created and changed, the commands you ran and their results (pass/fail
    counts), any deviation from the brief, anything left undone, and questions.

Tools on this machine: `ssh-keygen`, `ssh-agent`, `ssh-add`, `ssh` (OpenSSH 9.6), `openssl` 3.0, `python3`, `clang`,
`cmake`. Extracted from Ubuntu packages (no root needed to run them):
`/tmp/claude-1000/s/764926581711/scratchpad/sshtools/{puttygen,plink,sshd}` (PuTTY 0.81, OpenSSH 9.6 `sshd`). Scripts in
`tool/` must find them through environment variables (`PUTTYGEN`, `PLINK`, `SSHD`), defaulting to the `PATH`, and must
not hard-code the scratch path. Temporary files go under `$TMPDIR`.

## Shared layout

All new Dart code lives under `lib/ssh_agent/` (agent core) and `lib/widgets/ssh_agent/` (UI). The names below are the
contract between stages; a stage may add members but should not rename these.

```
lib/ssh_agent/
  protocol/ssh_wire.dart          SshReader / SshWriter (byte, bool, uint32, uint64, string, mpint, name-list), SshWireException
  protocol/framing.dart           sshAgentMaxFrameBytes = 256 * 1024; SshAgentFrameDecoder (stream of bytes -> frames); encodeSshAgentFrame
  protocol/messages.dart          message numbers (RFC 9987), sealed SshAgentRequest (RequestIdentities, SignRequest, Extension, Unsupported),
                                  SshAgentResponse encoders (failure, success, identitiesAnswer, signResponse, extensionResponse)
  protocol/extensions.dart        query and session-bind@openssh.com payload parsing (SessionBindMessage)
  keys/key_type.dart              SshKeyType (wire names, supported or recognised-but-unsupported: DSA, sk-*, mldsa)
  keys/public_key.dart            SshPublicKey (type, blob, comment, fingerprintSha256(), authorizedKeysLine()), SshCertificate
  keys/private_key.dart           sealed SshPrivateKey: SshEd25519PrivateKey, SshEcdsaPrivateKey, SshRsaPrivateKey; .publicKey; comment
  keys/key_file.dart              parseSshKeyFile(bytes, {passphrase}) -> SshKeyParseResult (parsed | needsPassphrase | wrongPassphrase
                                  | unsupportedType | invalid), format detection
  keys/bcrypt_pbkdf.dart, keys/openssh_key.dart, keys/pem_key.dart, keys/pkcs8_key.dart, keys/ppk_key.dart
  keys/kdf_limits.dart            maximum bcrypt rounds (1 << 20), Argon2 memory/passes caps
  keeagent/keeagent_settings.dart KeeAgentSettings model + codec (read UTF-16LE/UTF-8, write UTF-16LE no BOM, keep unknown elements)
  keeagent/keeagent_database_settings.dart   Meta CustomData `KeeAgent.Settings` (AllowAutoLoadExpiredEntryKey)
  keeagent/keevault_ssh_policy.dart          entry custom data `KeeVault.SshAgent` (versioned JSON)
  keeagent/ssh_key_entry.dart     reads one KdbxEntry into SshKeyEntryInfo (settings, key attachment, .pub/-cert.pub siblings, eligibility)
  crypto/ssh_signer.dart          SshSigner interface + SshKeyHandle
  crypto/dart_ssh_signer.dart     DartSshSigner (blinded RSA, RFC 6979 ECDSA, Ed25519 via package:cryptography)
  crypto/ssh_signature.dart       signature blob encode/decode and verifySshSignature (used by session-bind and tests)
  crypto/native_ssh_signer*.dart  stage 4D
  policy/request_classifier.dart  SshSignPayload: UserAuthPayload | SshSigPayload | OtherPayload
  policy/session_bind.dart        SessionBinding, ConnectionBindings (limits, fail-closed), verification
  policy/destination_constraints.dart
  policy/approval.dart            approval modes, ApprovalScope, ApprovalCache, SshApprovalPolicy
  agent/agent_session.dart        one connection: frames in -> SshAgentRequestHandler -> frames out
  agent/connection_context.dart   SshAgentConnectionContext (peer, transport, bindings)
  app/ssh_agent_settings.dart     device settings keys + SshAgentSettingsSource
  app/ssh_agent_signal_tracker.dart
  app/key_registry.dart           SshKeyRegistry: scan on open, rescan on save, wipe on close
  app/vault_port_adapter.dart
  service/vault_port.dart         SshAgentVaultPort
  transport/agent_listener.dart (+ _stub, _io), transport/peer_info*.dart, transport/socket_paths.dart,
  transport/windows_channel.dart (stage 3A)
  ssh_agent_controller.dart, ssh_agent_ui_delegate.dart
lib/widgets/ssh_agent/            settings group, approval dialog, unlock banner, entry section, key management
test/ssh_agent/...                mirrors lib/ssh_agent
tool/ssh_agent_vectors/run.sh     fixture and vector generator (stage 1B)
```

## Findings carried forward from finished stages

- 0A: OpenSSH 9.6 sends `session-bind@openssh.com` first, then REQUEST_IDENTITIES, then SIGN_REQUEST, all on one
  connection, so host-aware listing is possible. `ssh` treats a FAILURE reply to session-bind as harmless. `plink`
  sends no session-bind and lists on one connection but signs on another, so approval state must not be tied to one
  connection. `ssh`, `ssh-add` and `plink` wait forever for a silent agent: Kee Vault must always reply (FAILURE on
  timeout). A newly bound socket is 0775 under the umask until chmod: the 0700 directory is the guard. Binding over a
  live socket throws a "shared flag" SocketException, not a conflict: check by connecting first.
- 0B: native signer is a GO on Linux with `ssh-key` 0.7.0 + `rsa` 0.10.0 (RUSTSEC-2023-0071 patched in >= 0.10.0).
  `ssh-key` 0.6.x has an RSA keypair bug; do not downgrade. The spike refuses RSA with flags 0; 4D must support SHA-1
  `ssh-rsa` for flags 0 as RFC 9987 requires.
- 1G: the passphrase is the raw Password field; KeeAgent expands placeholders (SprEngine) first. 2A should resolve
  placeholders with the existing resolver (`lib/kprpc/placeholders/`) if it can be used without UI. A policy with
  `v` > 1 is read as defaults and must only be overwritten on an explicit user change.

---

## P0 Spikes (Linux-reachable parts)

The plan's P0 (macOS, Windows MSIX, KeePassXC/Strongbox interop, tray on all desktops) mostly needs other machines; those
items go to the manual checklist (3C). The tray spike is folded into 2F and the RSA benchmark into 1F.

### 0A Unix socket, peer credentials and OpenSSH behaviour spike

Plan: D7, "Linux and macOS: a dart:io Unix socket", prototype questions 1, 4, 5.
Owns: `tool/ssh_agent_spikes/` (throwaway Dart scripts and a shell driver), `reports/ssh_agent_spikes.md` (create; later
stages append their own sections).

Must:
- A Dart VM script that binds `ServerSocket` on a Unix socket inside a fresh directory under `$TMPDIR`, sets the directory
  to 0700 and the socket to 0600 through libc `chmod` over `dart:ffi`, and reads `SO_PEERCRED` (level 1, option 17) with
  `Socket.getRawOption(RawSocketOption(1, 17, Uint8List(12)))` for a client connection, decoding pid, uid, gid. Compare
  the uid with `getuid()` from libc. Report whether it works.
- Stale-socket handling: show that `bind` throws on an existing path, that connecting to a stale socket gives "connection
  refused", and whether `ServerSocket.close()` unlinks the file.
- From the peer pid, read `/proc/<pid>/exe`, `/proc/<pid>/stat` field 22 (start time) and the `PPid` chain.
- Run the extracted `sshd` as this user on a high localhost port (its own host key, `UsePAM no`, `StrictModes no`,
  `AuthorizedKeysFile` pointing at a temp file, `PidFile` in `$TMPDIR`). Write a minimal Dart agent that logs (to
  stdout, types and lengths only) every message it receives, serve one Ed25519 key, and point `ssh -o IdentityAgent=...`
  at it. Answer: in what order does `ssh` send REQUEST_IDENTITIES, `session-bind@openssh.com` and SIGN_REQUEST; does
  it treat a FAILURE reply to `query` as harmless; does `ssh-add -l` send any extension. Measure how long `ssh` and
  `ssh-add -l` wait on an agent that never replies (stop at 120 s) (question 5).
- Do the same with `plink -agent` (Unix PuTTY reads `SSH_AUTH_SOCK`) and note whether it sends session-bind.
- Write the findings, with the exact commands, into `reports/ssh_agent_spikes.md` under "0A". Give a go/no-go for D7.
Verify: the coordinator reruns the scripts.

### 0B Rust signer spike (Linux x64)

Plan: D6, prototype question 6. Runs after the coordinator has installed `rustup` (stable toolchain) in the user's home.
Owns: `native/kv_ssh_crypto/` (Cargo crate), `tool/ssh_agent_spikes/ffi_sign.dart`, section "0B" of
`reports/ssh_agent_spikes.md`.

Must:
- A `cdylib` crate using `ssh-key` (with `ed25519`, `ecdsa`, `p256`, `p384`, `p521`, `rsa` features as needed) and
  `zeroize`, exposing a C ABI: load an OpenSSH private key (unencrypted bytes) into an opaque handle, sign data with
  flags (0, 2 = rsa-sha2-256, 4 = rsa-sha2-512) returning an SSH signature blob, free a handle, wipe all handles. Errors
  are integer codes. No panics across the FFI boundary (`catch_unwind`).
- Find and record the `rsa` crate version that would be used and whether RUSTSEC-2023-0071 (Marvin) is fixed in it
  (check the RustSec advisory database and the crate's changelog). If it is not fixed, record that RSA must stay on the
  Dart signer.
- Build release for `x86_64-unknown-linux-gnu`; record the .so size and build time. A Dart FFI script that loads it,
  signs with an Ed25519 and an RSA key from `ssh-keygen`, and checks the result with `ssh-keygen -Y check-novalidate` or
  by comparing with the agent signature.
- Record what building for Windows (MSVC), macOS universal (lipo of two targets) and Flatpak (rust SDK extension) would
  need, without attempting it. Give a go/no-go for D6.

---

## P1 Core library (pure Dart, web-safe, no UI)

### 1A Wire codec, framing, messages, web-safety test

Plan: "The core copies the KeePassRPC controller" (Protocol row), the message table, RFC 9987.
Owns: `lib/ssh_agent/protocol/*`, `test/ssh_agent/protocol/*`, `test/ssh_agent/web_safety_test.dart`.

Must:
- `SshReader` over a `Uint8List` with bounds checks that throw `SshWireException` (never `RangeError`); `readString`
  returns a view or copy (document which); `readMpint` rejects non-minimal encodings and negative values where the
  caller asks for unsigned; `expectEnd()`. `SshWriter` builder.
- Framing: 4-byte big-endian length then body; a decoder that accepts arbitrary chunking, rejects length 0 and length
  over `sshAgentMaxFrameBytes` (256 KiB) by throwing a typed error before buffering the body.
- Message numbers: 5 FAILURE, 6 SUCCESS, 11 REQUEST_IDENTITIES, 12 IDENTITIES_ANSWER, 13 SIGN_REQUEST, 14 SIGN_RESPONSE,
  17/18/19/25 add/remove, 20/21/26 smartcard, 22/23 lock/unlock, 27 EXTENSION, 28 EXTENSION_FAILURE. Parse requests into
  a sealed type (`SshAgentSignRequest` has keyBlob, data, flags); anything else is `SshAgentUnsupportedRequest(type)`.
  Note: the RFC's reply to an unknown extension is `SSH_AGENT_FAILURE` (5) with an empty body; check RFC 9987 for when
  `SSH_AGENT_EXTENSION_FAILURE` (28) is used and follow it, documenting the choice.
- `extensions.dart`: parse the `query` extension and `session-bind@openssh.com` (string hostkey, string session id,
  string signature, bool is_forwarding) into `SessionBindMessage`. No verification here (1H does that).
- Web-safety test modelled on `test/import/web_safety_test.dart`, applied to `lib/ssh_agent` with the rules in rule 4.
- Tests: round trips, every bound, truncated input at every offset, a deterministic fuzz test (seeded `Random`, 10k
  random frames and mutations) that asserts only `SshWireException`/frame errors are thrown.

### 1B Cross-implementation vectors

Plan: Testing layer 2. Owns: `tool/ssh_agent_vectors/` (run.sh plus small helpers, README.md), `test/ssh_agent/vectors/`
(generated files, committed).

Must:
- `run.sh` regenerates everything into `test/ssh_agent/vectors/` from scratch, deterministically named, with a
  `manifest.json` listing each file: format, key type, bits/curve, cipher, kdf, passphrase (test passphrases only,
  e.g. `correct horse`), and the expected SHA-256 fingerprint (from `ssh-keygen -lf`).
- Key types: ed25519; ecdsa 256/384/521; rsa 2048, 3072, 4096 (one of each is enough per format).
- OpenSSH format: unencrypted; bcrypt with `aes256-ctr` (default), `aes256-cbc`, `aes256-gcm@openssh.com`,
  `chacha20-poly1305@openssh.com` (`ssh-keygen -Z`); a key with a low and one with a high `-a` round count; plus a
  `.pub` for every key. One OpenSSH certificate per key type (`ssh-keygen -s ca -I id -n user`) with its `-cert.pub`.
- PEM: `ssh-keygen -m PEM` for RSA and ECDSA, unencrypted and encrypted (records the DEK-Info cipher).
- PKCS#8: unencrypted and PBES2 (`openssl pkcs8 -topk8 -v2 aes-256-cbc`, and `-v2prf hmacWithSHA256`) for RSA, ECDSA
  and Ed25519.
- PPK: `puttygen` v3 (Argon2id default and `--ppk-param kdf=argon2i`) and v2 (`--ppk-param version=2`), unencrypted and
  encrypted, RSA, ECDSA, Ed25519.
- Unsupported samples: a DSA key if this `ssh-keygen` still makes one (else skip and say so), an `sk-ssh-ed25519` public
  key line (hand-written from PROTOCOL.u2f is fine), to test graceful rejection.
- Signatures recorded from the real `ssh-agent`: start a private `ssh-agent`, add the unencrypted keys, and with a small
  `python3` agent client (`agent_sign.py`, standard library only) send SIGN_REQUEST for fixed data with flags 0, 2 and
  4 (RSA) and 0 (others). Store `signatures.json`: key file, data (hex), flags, signature blob (hex). Ed25519 and RSA
  must later match byte for byte; ECDSA is checked by verification.
- SSHSIG: `ssh-keygen -Y sign -n git` and `-n file` for each type (from the key file), stored with the message.
- Do not commit any key the user owns; all keys are generated here.

### 1C Key types, public keys, private-key models, fingerprints

Plan: D4 "Signing types", "Excluded types". Owns: `lib/ssh_agent/keys/{key_type,public_key,private_key}.dart`, tests.
Depends on 1A (and 1B for fixtures).

Must:
- `SshKeyType` with wire names for `ssh-ed25519`, `ecdsa-sha2-nistp256/384/521`, `ssh-rsa` and each
  `*-cert-v01@openssh.com` form; recognised-unsupported `ssh-dss`, `sk-ssh-ed25519@openssh.com`,
  `sk-ecdsa-sha2-nistp256@openssh.com`, `ssh-mldsa44-ed25519` (and their cert forms) so parsers can say "unsupported
  type X" instead of "invalid".
- `SshPublicKey.parseBlob` validates structure (Ed25519 32 bytes; ECDSA curve name matches type and point is on the
  curve and uncompressed; RSA e odd and > 1, n at least 1024 bits, reject < 2048 for signing later with a separate
  flag), `fingerprintSha256()` as `SHA256:<base64 no padding>`, `authorizedKeysLine()`, `parseAuthorizedKeysLine()`.
- `SshCertificate`: parse a `-cert-v01` blob enough to get the nonce, the embedded public key (the key that signs), key
  id, principals, validity and the signature key; keep the original blob for IDENTITIES_ANSWER.
- `SshPrivateKey` sealed models holding the private values (`BigInt`/bytes) with `publicKey`, `comment`, and a
  `wipe()` that zeroes byte arrays it owns (document that `BigInt` cannot be wiped).
- Check every `.pub` and `-cert.pub` in `test/ssh_agent/vectors/` parses and gives the manifest's fingerprint.

### 1D OpenSSH private keys, bcrypt_pbkdf, ciphers

Plan: D4 Parsing 1, KDF bounds, Writing. Owns: `lib/ssh_agent/keys/{openssh_key,bcrypt_pbkdf,kdf_limits,key_file}.dart`,
tests. Depends on 1A, 1B, 1C.

Must:
- `bcrypt_pbkdf` as in OpenBSD (the "expensive Blowfish" with the `OxychromaticBlowfishSwatDynamite` magic). Writing a
  port is fine; if you base it on dartssh2's `bcrypt.dart` keep its MIT notice in the file. Test it against the vectors
  by decrypting every encrypted OpenSSH fixture.
- Parse `openssh-key-v1`: magic, cipher, kdf, kdf options, one key only (reject others), public key, private section
  with matching check ints (constant-time), keys, comment, padding 1,2,3... checked. Ciphers: `none`, `aes256-ctr`,
  `aes256-cbc`, `aes256-gcm@openssh.com` and `chacha20-poly1305@openssh.com`. **For the two AEAD ciphers the 16-byte
  tag follows the length-prefixed encrypted string** (see the plan and OpenSSH `sshkey.c` `sshkey_parse_private2`);
  verify the tag before using any decrypted byte. Use PointyCastle for AES (CTR, CBC, GCM), ChaCha20 and Poly1305; work
  out the OpenSSH chacha20-poly1305 construction (64-byte key, sequence number 0) from OpenSSH's `cipher-chachapoly.c`.
- Enforce `kdf_limits.dart`: rounds above `1 << 20` are refused without running bcrypt.
- Write `openssh-key-v1`: unencrypted, and bcrypt (16 rounds by default, random 16-byte salt) + `aes256-ctr`. Round-trip
  test: write, then `ssh-keygen -y -f` (and `-P` passphrase) reads it and prints the same public key; run that through
  `Process` in a test tagged `@TestOn('vm')` that skips if `ssh-keygen` is missing.
- `key_file.dart`: `detectSshKeyFormat(bytes)` and `parseSshKeyFile(bytes, {String? passphrase})` returning the result
  type from the shared layout. In this stage it handles OpenSSH; 1E adds the others. Wrong passphrase must be reported as
  such (bad check ints or tag), not as "invalid".
- Every OpenSSH fixture in the manifest parses with the right fingerprint; truncation and mutation fuzz tests throw only
  typed errors.

### 1E PEM, PKCS#8 and PPK

Plan: D4 Parsing 2–4. Owns: `lib/ssh_agent/keys/{pem_key,pkcs8_key,ppk_key}.dart`, additions to `key_file.dart`,
tests. Depends on 1D.

Must:
- PEM PKCS#1 RSA and SEC1 EC, unencrypted and with `Proc-Type: 4,ENCRYPTED` / `DEK-Info` (AES-128/192/256-CBC and
  DES-EDE3-CBC; key from OpenSSL `EVP_BytesToKey` with MD5, salt = first 8 bytes of the IV). Minimal ASN.1 DER reader
  of your own (no new dependency), strict lengths.
- PKCS#8 `PRIVATE KEY` (RSA, EC with named-curve OIDs P-256/384/521, Ed25519 OID 1.3.101.112) and
  `ENCRYPTED PRIVATE KEY` with PBES2 + PBKDF2 (HMAC-SHA1 and SHA-256) + AES-CBC. Cap PBKDF2 iterations (document the cap
  in `kdf_limits.dart`).
- PuTTY PPK v2 (SHA-1 based key derivation, AES-256-CBC, HMAC-SHA-1 MAC) and v3 (Argon2d/i/id via `createArgon2()`
  from `lib/kdf/argon2_factory.dart`, 80 bytes: 32 key, 16 IV, 32 MAC key; HMAC-SHA-256 MAC), per PuTTY's appendix C.
  Verify the MAC (constant time) before trusting anything; a MAC failure with a passphrase is "wrong passphrase". Cap
  Argon2 memory and passes in `kdf_limits.dart` (for example 1 GiB and 64) and refuse above them before running Argon2.
- Every PEM, PKCS#8 and PPK fixture parses with the manifest's fingerprint; fuzz tests as in 1D.

### 1F Signer and signature verification

Plan: D6, prototype question 7. Owns: `lib/ssh_agent/crypto/{ssh_signer,dart_ssh_signer,ssh_signature}.dart`, tests,
a benchmark under `tool/ssh_agent_spikes/`, section "1F" in `reports/ssh_agent_spikes.md`. Adds `cryptography` to
`pubspec.yaml` `dependencies`. Depends on 1C (and 1B vectors).

Must:
- `SshSigner`: `Future<SshKeyHandle> load(SshPrivateKey key)`, `Future<Uint8List> sign(SshKeyHandle h, Uint8List data,
  {int flags = 0})` returning the SSH signature blob (`string algorithm, string signature`), `void release(h)`,
  `void releaseAll()`. Unknown flag bits throw a typed error (the session turns it into FAILURE).
- RSA: PKCS#1 v1.5 with SHA-1 (`ssh-rsa`, flags 0), SHA-256 (`rsa-sha2-256`, flag 2), SHA-512 (`rsa-sha2-512`, flag 4)
  using CRT **with blinding** (random r coprime to n: m' = m·r^e mod n, s' = m'^d (CRT), s = s'·r^-1 mod n) and a
  final check that s^e mod n equals m (fault-attack guard). Signature padded to the modulus length.
- ECDSA: RFC 6979 deterministic k (PointyCastle `ECDSASigner` with `HMac(SHA-x)`), hash by curve (256: SHA-256,
  384: SHA-384, 521: SHA-512), low-level signature encoded as `mpint r, mpint s`.
- Ed25519 through `package:cryptography`'s pure-Dart `DartEd25519` from the 32-byte seed.
- Certificates sign with the underlying key; the algorithm name in the blob is the plain key algorithm (check what
  OpenSSH's agent does for `rsa-sha2-256-cert-v01@openssh.com` and document it).
- `verifySshSignature(publicKeyBlob, data, signatureBlob)` for Ed25519, ECDSA and RSA (SHA-1/256/512), used by 1H.
- Tests: Ed25519 and RSA signatures equal `signatures.json` byte for byte for every flag; ECDSA verifies with our
  verifier and with the recorded ones; SSHSIG fixtures verify; blinding gives the same output as unblinded.
- Benchmark RSA-2048/4096, ECDSA P-256/521 and Ed25519 sign time on the Dart VM (JIT and AOT `dart compile exe`);
  record the median in the spikes report (question 7).

### 1G KeeAgent settings, Kee Vault policy and entry reading

Plan: "Store keys the KeeAgent way" whole section, D2, D3. Owns: `lib/ssh_agent/keeagent/*`,
`test/ssh_agent/keeagent/*`, `test/ssh_agent/fixtures/keeagent/*`. Moves `xml` to `dependencies` in `pubspec.yaml`.
Depends on 1C (and uses `parseSshKeyFile` from 1D only through an injected function, so it can run in parallel with 1D).

Must:
- Fetch KeeAgent's `EntrySettings.cs`, `ExtensionMethods.cs` (dlech/KeeAgent master) and KeePassXC 2.8.0
  `KeeAgentSettings.cpp` to get the exact element names, nesting, namespaces, `xsi:nil` usage and defaults. Record the
  URLs you used in a comment at the top of `keeagent_settings.dart`.
- `KeeAgentSettings` model with every field and KeeAgent's defaults (the plan lists them), including the
  `DestinationConstraints` array (each constraint: from user/host/host keys, to user/host/host keys, with each host key
  and its CA flag as KeeAgent models it) and `Location`.
- Decode: sniff UTF-16LE BOM, UTF-8 BOM, `<\0` (UTF-16LE no BOM), `<?`/`<` (UTF-8). Element-order independent; missing
  elements take KeeAgent's defaults; `xsi:nil` tolerated; unknown elements kept (as XML) and re-emitted on write in
  their original position relative to known ones as far as practical. Remember the source encoding.
- Encode: UTF-16LE with no BOM, KeeAgent's .NET declaration (`<?xml version="1.0" encoding="utf-16"?>`) and namespaces,
  every element written explicitly. `encodeIfChanged(previousBytes)` returns null when the semantic content is equal,
  so callers never churn the binary pool.
- Fixtures (hand-made, documented in a README in the fixtures folder): KeeAgent-style UTF-16LE with destination
  constraints; KeePassXC 2.7-style UTF-16; KeePassXC 2.8-style UTF-8 (only 0.11-era fields); minimal (only
  `AllowUseOfSshKey`), with `xsi:nil`, with unknown elements; malformed. Round-trip tests that constraints and unknown
  elements survive.
- `KeeAgentDatabaseSettings` for Meta CustomData `KeeAgent.Settings` (`AllowAutoLoadExpiredEntryKey`), read only.
- `KeeVaultSshPolicy` JSON in entry custom data `KeeVault.SshAgent`: `{"v":1, "approval":"inherit|ask|remember",
  "use":"auth|sign|both", "allowForwarded":bool, "allowOther":bool, "order":int, "hosts":[...]}` with defaults
  (inherit, both, false, false, 0, []); tolerant read (unknown keys kept, bad JSON gives defaults and a flag), write
  only when changed.
- `ssh_key_entry.dart`: `SshKeyEntryInfo.read(KdbxEntry, {recycleBin, dbSettings, now})` returning: eligible or why
  not (no settings, not allowed, in recycle bin, expired and expired not allowed, key attachment missing, location is a
  file (not supported: report it)); the key attachment bytes; the `.pub` / `-cert.pub` sibling bytes in KeeAgent's
  lookup order (`-cert.pub`, `.pub`, embedded); the passphrase from the Password field (as `ProtectedValue`, read only
  when needed). Plus `SshKeyEntryWriter` helpers that set the settings binary, the key binary (protected, keeping an
  existing binary's protection flag), the policy custom data, and touch the entry's modification time only when
  something changed. Test with an in-memory `KdbxFile` (see how `test/kprpc` builds one).
- Never write the attachment or custom data as a side effect of reading.

### 1H Request policy: classifier, session-bind, destination constraints, approvals

Plan: "Approvals" section (all of it), D10. Owns: `lib/ssh_agent/policy/*`, `test/ssh_agent/policy/*`. Depends on 1A,
1C, 1F, 1G.

Must:
- `classifySignPayload(data)`: userauth exactly as OpenSSH `parse_userauth_request` in `ssh-agent.c` (string session_id,
  byte 50, string user, string "ssh-connection", string "publickey" or "publickey-hostbound-v00@openssh.com", bool TRUE,
  string algorithm, string key blob, and for hostbound string server host key, then end of data); SSHSIG (raw 6-byte
  magic `SSHSIG`, string namespace, string reserved, string hash algorithm, string hash); else other. The key blob in a
  userauth payload must equal the key being asked to sign, else classify as other.
- `ConnectionBindings`: add a verified `SessionBindMessage` (verify the server signature over the session id with
  `verifySshSignature`; host certificates or unsupported host key types fail); limits: at most 16 bindings, session id
  at most 128 bytes, no duplicate session id, no bind after the connection has signed a userauth request; once
  `is_forwarding` is seen it stays true. Every failure returns "close connection". State: unbound (unknown), local,
  forwarded; the destination host key is the last binding's.
- A hostbound userauth's server host key and session id must match the last binding when one exists.
- `destination_constraints.dart`: decide if a key with KeeAgent constraints may sign for this connection and payload,
  following OpenSSH's `identity_permitted` / `permitted_by_dest_constraints` logic (read it in `ssh-agent.c`) simplified
  to: unbound connections are refused for constrained keys; each hop must be permitted by some constraint (from host
  key of hop n-1 or local for the first hop, to host key of hop n), and the final user must match `ToUser` when set.
  Non-userauth payloads with constrained keys are refused (OpenSSH does the same).
- `approval.dart`: modes `askEveryTime`, `rememberUntilLock` (default), `neverAsk`; effective mode from vault-wide
  synced default, the "always confirm" vault setting and the entry policy; `ApprovalScope` = `local`,
  `local:<hostfp>`, `forwarded:<hostfp>`, `unknown`; `ApprovalCacheKey` = (entry uuid, key fingerprint, peer identity
  string, scope). `SshApprovalPolicy.decide(...)` returns allow / ask(reasons) / deny(reason). Rules: forwarded and
  unknown-type ("other") requests are never auto-approved; "other" is denied unless the entry allows it; `use: auth`
  denies SSHSIG and `use: sign` denies userauth; forwarded denied unless `allowForwarded`; neverAsk still asks for
  forwarded. `ApprovalCache.clear()` on lock.
- Tests: a matrix of payload kind × binding state × mode × cache state, including "remembering a local git push never
  approves a forwarded request", fail-closed binding cases, and malformed payloads.

### 1I Agent session (protocol handler)

Plan: message table. Owns: `lib/ssh_agent/agent/*`, `test/ssh_agent/agent/*`. Depends on 1A, 1H.

Must:
- `SshAgentConnectionContext` (peer info: nullable pid, uid, exe path, start time, `verified` flag; transport name;
  `ConnectionBindings`).
- `SshAgentRequestHandler` interface: `Future<List<SshPublicKeyWithComment>> identities(ctx)` and
  `Future<Uint8List?> sign(ctx, SshAgentSignRequest req, SshSignPayload payload)` (null means FAILURE).
- `SshAgentSession`: given an incoming byte stream and a sink, decodes frames, processes requests strictly one at a time
  in order, replies: identities; sign (classify first; unknown flag bits → FAILURE); `session-bind@openssh.com` handled
  here (SUCCESS, or close the connection on failure); `query` answers with the supported extension names; add/remove/
  smartcard/lock/unlock → FAILURE; unknown → FAILURE; a frame error closes the connection. Handler exceptions give
  FAILURE and are logged without payloads. A session can be closed from outside (lock) which ends pending requests with
  FAILURE.
- Tests with a fake handler and in-memory streams, including a seeded fuzz of whole sessions.

---

## P2 Linux + macOS agent (milestone M1)

### 2A Capability, settings, vault port, signal tracker, key registry

Plan: "The vault's lock state is the agent's lock state", D9, the Capability / Vault boundary / Lock tracking rows.
Owns: `supportsSshAgent` in `lib/config/platform_capabilities.dart` (true on desktop) and its tests;
`lib/ssh_agent/{service/vault_port.dart, app/ssh_agent_settings.dart, app/ssh_agent_signal_tracker.dart,
app/key_registry.dart, app/vault_port_adapter.dart}`; tests under `test/ssh_agent/app/`. Depends on all of P1.

Must:
- Device settings (`flutter_settings_screens` keys like `kprpc_settings.dart`): `sshAgentEnabled` (default false),
  `sshAgentListWhileLocked` (`empty` default | `promptUnlock`), `sshAgentSocketPath` override (empty = default),
  `sshAgentCloseHides` (default true when the agent is enabled; stage 2F uses it), `sshAgentApprovalMode` device
  default. A `SshAgentSettingsSource` interface plus Flutter implementation.
- Vault-wide synced settings (plan D3): "require confirmation for every key" and default approval mode as
  `SyncedSetting`s (read `lib/vault_settings/synced_setting.dart` and copy how an existing synced setting is declared).
  Read/apply functions only; the UI row is 2D.
- `SshAgentVaultPort`: `KdbxFile? get openFile`, `Stream<VaultState>` or a narrower state stream,
  `void requestUnlock()`, `void focusApp()`, `void openEntry(String uuid)`, `Future<T> applyChange<T>(...)` (copy
  KprpcVaultPort's write path and `KprpcWriteQueue`). Adapter over `VaultCubit` modelled on
  `lib/kprpc/app/vault_port_adapter.dart`.
- `SshAgentSignalTracker`: open, closed and saved edges, copying `KprpcSignalTracker`.
- `SshKeyRegistry`: on open, scan all entries with `SshKeyEntryInfo.read`, skip recycle bin and ineligible entries,
  build the offered list (entries with `AddAtDatabaseOpen`, sorted by policy `order` then title then uuid), public keys
  from `-cert.pub`/`.pub`/derived (parse the private key **only** if no public key is available and the key is
  unencrypted; otherwise derive lazily at first sign); start `LifetimeConstraintDuration` timers when
  `UseLifetimeConstraintWhenAdding` (withdraw the key that many seconds after unlock). On saved: rescan incrementally by
  entry uuid and public-key blob, dropping decrypted keys whose entry changed. On closed: release every signer handle,
  wipe decrypted keys, cancel timers, clear the approval cache, but **keep the public-key list in memory** (marked
  locked) for listing while locked. `decryptForSigning(entryUuid)` parses the key file with the Password field
  passphrase (off the UI isolate is not required; note the cost for slow KDFs), loads it into the `SshSigner`, caches the
  handle until lock.
- Tests with a fake port and an in-memory vault: open, edit on "another device" then save edge, lock wipes, lifetime
  timer withdraws (fake_async), expired entries, recycle bin, entries with only `.pub`.

### 2B Unix socket listener and peer info

Plan: D7, the Linux/macOS socket table, "Discovery". Owns: `lib/ssh_agent/transport/{agent_listener.dart,
agent_listener_stub.dart, agent_listener_io.dart, peer_info.dart, peer_info_stub.dart, peer_info_io.dart,
socket_paths.dart}`, `test/ssh_agent/transport/*`. Depends on 1I, 0A findings.

Must:
- `SshAgentListener` interface (start → started | conflict | pathTooLong | unsupported | failed, stop, path,
  connections stream of (byte stream, sink, peer)). The stub is used on the web and on Windows (3A gives Windows its own).
- `_io`: the stale-socket procedure from the plan (stat; not a socket → refuse; connect: refused → unlink and bind;
  success → conflict); directory created 0700 and socket 0600 via libc FFI (`chmod`, `getuid`), sun_path length check
  (108 Linux, 104 macOS) before binding; peer uid checked on every accept (reject and close if different or unknown);
  unlink on stop; at most 32 concurrent connections.
- `socket_paths.dart`: default path per build: Linux `~/.keevault<suffix>/agent.sock` (suffix from
  `EnvironmentConfig`/`KEEVAULT_ID_SUFFIX`, check how `tool/build_desktop.sh` sets it), Flatpak (detect with
  `FLATPAK_ID` env / `/.flatpak-info`) `~/.var/app/<app id>/data/ssh-agent.sock`, macOS sandbox container path plus the
  **real** home path for display (`getpwuid` via FFI, not `HOME`). A display path with `~` for `ssh_config`.
- Peer info: Linux `SO_PEERCRED`, then `/proc/<pid>/exe`, start time (stat field 22) and parent chain (up to 4); macOS
  `LOCAL_PEERPID` (level `SOL_LOCAL` = 0, option 2) and `proc_pidpath` via FFI — written, mark the macOS branch
  UNVERIFIED. Everything may be missing (Flatpak pid 0): fields are nullable.
- VM-only loopback test (like `test/kprpc/.../kprpc_loopback_e2e_test.dart`): start the listener on a temp path with a
  fake handler serving one Ed25519 key, run `ssh-add -l` with `SSH_AUTH_SOCK` set, expect the fingerprint; run
  `ssh-keygen -Y sign -n file -U -f <pub>` and check the signature with `ssh-keygen -Y check-novalidate`. Skip when the
  tools are missing.

### 2C Controller, UI delegate, approval flow and app wiring

Plan: the Controller and Wiring rows, "While locked", D9, D10. Owns: `lib/ssh_agent/ssh_agent_controller.dart`,
`lib/ssh_agent/ssh_agent_ui_delegate.dart`, changes to `lib/widgets/kee_vault_app.dart` (additive: init, scope,
dispose, `_beforeExit`), `lib/widgets/ssh_agent/ssh_agent_scope.dart`, tests under `test/ssh_agent/app/`. Depends on 2A,
2B.

Must:
- `SshAgentUiDelegate`: `requestUnlock()`, `Future<SshApprovalDecision> requestApproval(SshApprovalRequest)` (deny /
  allow once / allow and remember; the request carries entry title, group path, fingerprint, payload kind, user,
  SSHSIG namespace, host fingerprint and forwarded flag, peer exe/pid/verified), `reportConflict(path)`,
  `reportFailure()`, `notifyUse(...)` (4C fills it), plus a no-op implementation.
- `SshAgentController` implements `SshAgentRequestHandler`: start/stop/restart per settings and capability, status
  `ValueNotifier` (off, running(path), conflict, failed, unsupported), subscribes to `VaultCubit.stream` through the
  tracker; identities: offered keys if unlocked; while locked, the cached list or empty per setting (prompt-unlock mode
  calls `requestUnlock` and waits); sign: refuse unknown keys at once, check destination constraints and the approval
  policy, if locked call `requestUnlock()` and wait up to 60 s for `VaultLoaded` then continue, ask the delegate when
  needed, remember per scope, decrypt and sign through the registry. A lock while a request is pending fails it. Only
  one approval dialog at a time (queue others).
- Wiring copies `_scheduleKprpcInit` / `_initKprpc` / `KeeControllerScope`: `_scheduleSshAgentInit()`,
  `ValueNotifier<SshAgentController?>`, `SshAgentScope`, dispose, and `_beforeExit` stops listeners and unlinks the
  socket. Gate on `PlatformCapabilities.current.supportsSshAgent`.
- Tests with fake port, fake delegate and a fake listener: locked sign waits then succeeds after unlock, times out
  after 60 s (fake_async), lock during approval fails the request, remembered approvals scoped correctly, unknown key
  refused without a prompt.

### 2D Agent settings group, approval dialog, unlock banner, strings

Plan: UI and Strings rows, "Discovery", approval prompt content. Owns: `lib/widgets/ssh_agent/{ssh_agent_settings.dart,
approval_dialog.dart, ssh_agent_ui_delegate_impl.dart, snippets.dart}`, `sshAgent*` keys in `lib/l10n/intl_en.arb` and
regenerated `lib/generated/`, a row in the Settings screen next to the Kee group and rows in `VaultSettingsForm`
(`lib/widgets/vault_settings.dart`), widget tests under `test/ssh_agent/ui/`. Depends on 2C.

Must:
- Settings group modelled on `lib/widgets/kee/kee_settings.dart`: enable switch, status line, socket path with copy
  button, three copyable snippets (`Host *` + `IdentityAgent "<path>"`; per-host block; shell `export
  SSH_AUTH_SOCK=...`), list-while-locked choice, approval mode choice (with clear "Never ask" warning), close-hides
  switch (2F reads it). Shown only when `supportsSshAgent`.
- Approval dialog with the plan's prompt content (title, group path, fingerprint, program path/pid or "unknown program"
  / "unverified", "forwarded via <host fp>", user, SSHSIG namespace); buttons Deny, Allow once, Allow (remember until
  lock); Deny is the default and Escape denies; closes when the request is abandoned. Unlock banner modelled on the Kee
  one (`kee_ui_delegate.dart`).
- `VaultSettingsForm` rows for the two synced settings, following how its existing rows edit the draft.
- All user-visible strings in ARB (multi-placeholder messages need `@key` entries); regenerate with
  `fvm flutter gen-l10n` (unsandboxed).
- Widget tests: dialog buttons map to decisions, Escape denies, abandonment closes it, settings show the path and copy
  snippets.

### 2E Entry editor SSH section and protected attachments

Plan: UI row ("entry section beside IntegrationSettingsWidget"), D2 writing rules, the protected-attachment fix (P5 item
moved here because attaching keys needs it). Owns: `lib/widgets/ssh_agent/entry_ssh_section.dart`, the insertion in
`lib/widgets/entry.dart`, the fix in `lib/model/entry.dart` (around lines 510–520: keep each attachment's protection
flag on commit), strings, tests. Depends on 1G, 2D.

Must:
- In the entry editor, an "SSH key" section (shown on every platform; the agent-only switches shown only when
  `supportsSshAgent`): use this key with the agent (`AllowUseOfSshKey`), offered automatically (`AddAtDatabaseOpen`),
  choose which attachment is the key (dropdown of attachments) or attach a key file, show type, fingerprint and comment
  (or "needs passphrase: uses this entry's password" / "wrong passphrase"), Kee Vault policy (use auth/sign/both, allow
  forwarded). Edits go through the entry's existing edit/commit model so they save with the entry and bump its
  modification time; KeeAgent settings written with `SshKeyEntryWriter` only when changed.
- Fix `lib/model/entry.dart` so committing keeps every attachment's `isProtected` flag; add a regression test.
- Widget/model tests: enabling a key writes UTF-16LE settings; editing an unrelated field does not rewrite the settings
  binary; a KeePassXC UTF-8 settings attachment is not rewritten unless a value changes.

### 2F Tray and hide-on-close

Plan: D11, "Staying alive is the real prerequisite". Owns: `lib/desktop/tray_controller.dart` (+ stub/native split like
`window_platform*.dart`), changes to `lib/desktop/window_controller.dart` and its tests, `pubspec.yaml` (`tray_manager`),
Linux build notes (CI workflow apt packages, Flatpak manifest generator if it lists build deps), tray icon assets,
strings. Depends on 2C (for "agent enabled").

Must:
- When the agent is enabled and `sshAgentCloseHides` is on, the close button saves, locks, clears the clipboard
  (exactly the `lockAndSave` + `discardSecrets` path) and **hides** the window instead of quitting; if no tray is
  available it minimises instead. Quit moves to the tray menu ("Open Kee Vault", "Lock", "Quit") and keeps today's
  `_prepareToQuit` path (save, lock, `beforeExit`). When the agent is off, behaviour is exactly as today.
- macOS: the OS quit request (`onQuitRequested`) still quits. Document how the Dock icon behaves.
- Linux build: `tray_manager` needs `ayatana-appindicator3-0.1` headers. They are not installed system-wide here; to
  build locally extract `/tmp/claude-1000/s/764926581711/scratchpad/sshtools/libayatana-appindicator3-dev_*.deb` into
  `$TMPDIR` and set `PKG_CONFIG_PATH`/`CPATH` for the build only. Add the dev package to the CI workflow's Linux apt
  install list and to the Flatpak manifest/README where build deps are listed.
- First-run explanation (a one-time dialog or banner when the window first hides).
- Tests for `DesktopWindowController` with the fake window: close hides when enabled, close quits when disabled, tray
  Quit runs the quit path, a failed save still asks "Quit anyway?" only on quit (on hide it keeps the window open and
  says why).
- `fvm flutter build linux --debug` succeeds with the extracted headers.

### 2G M1 end-to-end on Linux

Plan: P2 exit criteria, Testing layer 4. Owns: `tool/e2e_ssh_agent/` (run.sh driving a real build or a VM test), any
VM-only tests under `test/ssh_agent/e2e/`. Depends on all of P2.

Must:
- A VM test that uses the real controller with an in-memory unlocked vault (fake UI delegate auto-approving) and the
  real Unix listener: `ssh-add -l` lists the vault keys; `ssh-keygen -Y sign -U` signs; a real `ssh` login to a
  throwaway `sshd` (from `$SSHD`) on localhost succeeds with an Ed25519, an ECDSA and an RSA key (one at a time, with
  `IdentitiesOnly`); `plink` (from `$PLINK`) logs in too; `git commit -S` with `gpg.format=ssh` in a temp repo signs and
  `git verify-commit` passes; locking the vault makes `ssh-add -l` show no keys (or the cached list per setting) and a
  sign fail; a forwarded session (`ssh -A` through the throwaway sshd to itself) prompts and is denied when the fake
  delegate denies.
- Document what still needs a human on a real desktop (tray, dialog, Flatpak, macOS) in the 3C checklist.

---

## P3 Windows agent (written, unverified here)

### 3A Windows pipes: private pipe and the OpenSSH pipe

Plan: D8, "Windows needs four transports", rules for the pipes, MSIX. Owns: `windows/runner/ssh_agent_pipes.{cpp,h}`,
registration in `windows/runner/flutter_window.cpp` and `CMakeLists.txt`, `lib/ssh_agent/transport/windows_channel.dart`
(+ how `agent_listener.dart` picks it on Windows). Depends on 1I, 2C.

Must:
- Channel `com.keevault.keevault/ssh_agent`: MethodChannel for start/stop (which pipes, names), EventChannel or reverse
  MethodChannel for `(connectionId, frameBytes, peerPid, peerExe, peerStartTime)`, and a method for the reply; the
  native side does only framing (4-byte length, 256 KiB cap) and never interprets payloads.
- Private pipe `\\.\pipe\keevault.<user>.ssh-agent<suffix>`, then `\\.\pipe\openssh-ssh-agent` when free; each created
  with a protected DACL granting only the user's SID, `FILE_FLAG_FIRST_PIPE_INSTANCE`, `PIPE_REJECT_REMOTE_CLIENTS`; a
  pending instance always ready; on connect `GetNamedPipeClientProcessId` and open the process handle at once
  (`QueryFullProcessImageNameW`, `GetProcessTimes`); verify the client process's user SID; I/O threads block on events
  with a 60 s timeout and reply FAILURE on expiry; never block the platform thread. Detect the Windows `ssh-agent`
  service (pipe exists / `OpenService` state) and report it so the settings show how to disable it.
- Follow the existing runner channel style (`os_lock.cpp`, `secure_clipboard.cpp`). Mark files UNVERIFIED.

### 3B Pageant pipe and WM_COPYDATA window

Plan: "Pageant pipe name", "Pageant window". Owns: `windows/runner/pageant_window.{cpp,h}`, Pageant parts of
`ssh_agent_pipes.cpp`, settings toggles (off by default) and strings. Depends on 3A.

Must:
- Pipe name computed exactly as PuTTY (`GetUserNameExA` UPN truncated at `@`, fallback `GetUserName`; SHA-256 over
  `uint32_be(16) || CryptProtectMemory(CRYPTPROTECTMEMORY_CROSS_PROCESS, "Pageant\0" padded to 16)`), lowercase hex.
- Hidden window class and title `Pageant` on its own thread and message loop, `WM_COPYDATA` with `dwData ==
  0x804e50ba`, open the named file mapping, check its owner SID is the user's, bound the reply by
  `VirtualQuery().RegionSize`, wait for Dart with timeout. Hold `Local\pageant-mutex.<user>` while registering; stay
  off both endpoints if `FindWindow("Pageant","Pageant")` or the pipe exists. Prompts show the program as unverified.

### 3C Manual checklists, CI and docs

Owns: `reports/ssh_agent_manual_checks.md`, `.github/workflows/flutter_build_platforms.yml` additions (Linux apt
packages, a Windows step that runs the agent tests that can run, `ssh-add.exe` against the private pipe if a test vault
can be unlocked headlessly, otherwise documented as manual), `CLAUDE.md` architecture paragraph for `lib/ssh_agent/`.

Must:
- Checklist covering every UNVERIFIED file and every P0 item not done here: Windows pipes and Pageant with `ssh.exe`,
  VS Code Remote-SSH, Git with System32 ssh, PuTTY/plink new and legacy, WinSCP; MSIX install and fixed pipe names;
  macOS sandboxed socket, real home path display, path length; Flatpak socket path and PID; tray on GNOME, KDE, macOS
  and Windows; KeeAgent 0.13.8, KeePassXC 2.7.x and 2.8.0, Strongbox reading Kee Vault's UTF-16LE settings and keeping
  `KeeVault.SshAgent` custom data; Kee Vault 1 keeping both. Each item with steps and the expected result.

---

## P4 Hardening (milestone M3)

### 4A Policy integration and forwarded/constraint handling end to end

Plan: P4 scope. Owns: changes to the controller/registry/dialog to surface everything 1H decides; tests. Depends on P2.

Must: session-bind fail-closed closes the socket connection; forwarded requests always prompt (even in neverAsk) and
are denied unless the key allows forwarding; destination constraints enforced (and shown in the entry section,
read-only, with a note that KeePassXC drops them on edit); SSHSIG namespace shown; auth-only/sign-only enforced; "other"
payloads denied unless opted in, with an advanced per-key switch. An e2e test (extending 2G) with `ssh -A` and a
destination-constrained key: allowed to the right host key, refused to another.

### 4B Peer identity: pid plus start time

Owns: peer identity in transports and the approval cache key. Must: identity string = exe path + pid + start time on
Linux (`/proc/<pid>/stat`), audit token on macOS (Swift, UNVERIFIED), process handle at connect on Windows (3A); identity
re-checked on each request (a connection whose peer identity changes is closed); prompts read sensibly with no program
name. Tests for pid reuse (same pid, different start time → different identity → not remembered).

### 4C Notifications

Owns: `lib/ssh_agent/app/ssh_agent_notifier.dart` (+ native split), `pubspec.yaml` (`local_notifier`), strings. Must:
every signature produces a notification (title, key, program, host) even when approved silently, rate-limited per
(key, program) to one per 10 s; when the window cannot take focus, an approval request also raises a notification with
Approve/Deny actions if the platform supports actions, else a notification that brings the window forward. Linux
verified here (D-Bus notifications); others UNVERIFIED.

### 4D Native signer (if 0B is a go)

Plan: D6. Owns: `native/kv_ssh_crypto/` (production version), `lib/ssh_agent/crypto/native_ssh_signer*.dart`
(`_ffi`/stub split), a startup known-answer self-test like `lib/kdf/argon2_self_test.dart`, Linux CMake integration to
build and bundle the .so (and written, UNVERIFIED, integration for Windows and macOS), CI steps. Must: keys loaded
through FFI live only in Rust memory (zeroized on release and on lock); `NativeSshSigner` is the default when it loads
and passes the self-test, else `DartSshSigner` with a log line; RSA goes through Rust only if 0B found RUSTSEC-2023-0071
fixed; tests run every vector through both signers and compare.

### 4E Security review (coordinator)

The coordinator reviews `lib/ssh_agent/` against the plan's threat model and this checklist: socket and pipe access,
peer checks, framing limits, KDF limits, no secret logging, wipe on lock, approval scoping, session-bind fail-closed,
constraint enforcement, no key material on disk except in the vault, no side-effect writes.

---

## P5 Key management (milestone M4)

### 5A Generate keys and create key entries

Owns: `lib/ssh_agent/keys/key_generator.dart`, `lib/widgets/ssh_agent/generate_key_dialog.dart`, strings, tests. Must:
generate Ed25519 (default), RSA 3072/4096, ECDSA P-256 with a secure random source; write OpenSSH format with the
entry's password as passphrase (bcrypt + aes256-ctr) or unencrypted if the user chooses; create the attachments
(`id_<type>` protected, `id_<type>.pub`), `KeeAgent.settings` (UTF-16LE, all elements) and the policy, on a new or
existing entry. Tests: generated keys parse with `ssh-keygen -y`.

### 5B Import with conversion, export

Owns: `lib/widgets/ssh_agent/import_key.dart`, `export_key.dart`, conversion helpers. Must: import any supported file
(asks for its passphrase), offer to convert PPK, PKCS#8, PEM and AEAD-encrypted keys to OpenSSH bcrypt + aes256-ctr
with the entry password, keeping the original attachment unless the user removes it; export the public key (copy and
save), the private key wrapped with a passphrase, and plaintext only after an explicit confirmation. Uses the existing
file pick/save helpers (`lib/files/`), so it works on web too.

### 5C SSH config and Git signing helpers

Owns: `lib/widgets/ssh_agent/helpers.dart`, `lib/ssh_agent/app/config_snippets.dart`, `_io` helpers. Must: generate a
per-key `~/.ssh/config` block (`Host`, `IdentityFile <exported .pub>`, `IdentitiesOnly yes`, `IdentityAgent`) from the
policy's host list; "Configure Git signing" prints (and on request runs, showing the commands) `git config --global
gpg.format ssh`, `user.signingkey`, `gpg.ssh.allowedSignersFile` (Windows: point `core.sshCommand` and
`gpg.ssh.program` at System32 OpenSSH); `SSH_AUTH_SOCK` helpers: systemd `environment.d` file on Linux, `launchctl
setenv` / LaunchAgent on macOS, each reversible with an "undo" and never editing dotfiles silently.

### 5D Bitwarden and 1Password SSH keys to KeeAgent form at import

Plan: "Bitwarden and 1Password imports already produce a protected Private key field". Owns: the `sshKey` branch in
`lib/import/kdbx_builder.dart` and its tests. Must: when an imported item is an SSH key, add the key as a protected
attachment (`id_<type>` from the parsed key type, converted to OpenSSH if it is not), a `.pub`, and `KeeAgent.settings`
with `AllowUseOfSshKey` false (the user opts in); keep the existing string fields. Respect the import layer rules in
`CLAUDE.md` (no `dart:io`, never log values).

### 5E Key management on web and mobile

Owns: capability gating so the entry section, generate, import and export work on web, Android and iOS with no agent
switches or settings; a note in the web settings that the agent needs the desktop app. Tests with
`PlatformCapabilities.current` swapped for web and Android.

---

## Order and parallelism

| Wave | Stages (parallel within a wave) | Notes |
|---|---|---|
| 1 | 0A, 1A, 1B | disjoint files |
| 2 | 1C, 0B | 0B after rustup is installed |
| 3 | 1D, 1F, 1G | 1F owns the pubspec change for `cryptography`, 1G for `xml`; the coordinator applies both up front |
| 4 | 1E, 1H | |
| 5 | 1I | |
| 6 | 2A, 2B | |
| 7 | 2C | |
| 8 | 2D, 2F | 2F touches `pubspec.yaml` and `window_controller.dart` only |
| 9 | 2E | |
| 10 | 2G | M1 |
| 11 | 3A, 4B, 4C | |
| 12 | 3B, 4A, 4D | |
| 13 | 5A, 5D | |
| 14 | 5B, 5C, 5E | |
| 15 | 3C, 4E | docs, CI, review |

---

## Status

A stage is **done** when its commit exists. The last column says how far it is checked on Linux:

- **verified on Linux**: its tests (and the end-to-end group where it has one) pass on this machine.
- **written-unverified**: the Dart side is tested on Linux, but the platform code (Windows, macOS, or an on-screen check)
  has not been built or run. Each item is in `reports/ssh_agent_manual_checks.md`.
- **open**: not committed yet.

Where one commit covers two stages, both rows show it. Hashes are from `git log --oneline`.

| Stage | Commit | Done | Linux status | Notes |
|---|---|---|---|---|
| 0A Unix socket and OpenSSH spike | fdbcc05 | yes | verified on Linux | go for D7 (`reports/ssh_agent_spikes.md`) |
| 0B Rust signer spike | d6c45aa | yes | verified on Linux | go for D6, Linux x64 only |
| 1A Wire codec, framing, messages | 3044c3a | yes | verified on Linux | web-safety test added here |
| 1B Cross-implementation vectors | f395698 | yes | verified on Linux | `tool/ssh_agent_vectors/` |
| 1C Key types and public keys | 4144e8f | yes | verified on Linux | |
| 1D OpenSSH private keys, bcrypt_pbkdf | 562f32d | yes | verified on Linux | |
| 1E PEM, PKCS#8, PPK | f22c212 | yes | verified on Linux | |
| 1F Dart signer and verification | 3a8afba | yes | verified on Linux | |
| 1G KeeAgent settings and policy | 15dd847 | yes | verified on Linux | |
| 1H Request policy | b4a71c6 | yes | verified on Linux | |
| 1I Agent session | 2d2c727 | yes | verified on Linux | |
| 2A Capability, settings, registry | c35b456 | yes | verified on Linux | |
| 2B Unix socket listener and peer info | 04d316d | yes | verified on Linux | macOS peer code written-unverified (`manual checks`, macOS section) |
| 2C Controller and UI delegate | ff9f400 | yes | verified on Linux | |
| 2D Settings group, approval dialog, banner | 2b0d86a | yes | written-unverified | tests pass; on-screen checks in manual 2D and 2E |
| 2E Entry editor SSH section | d561352 | yes | written-unverified | on-screen and mobile/web checks in manual 2D and 2E |
| 2F Tray and hide-on-close | 156bf71 | yes | written-unverified | Linux build and tests pass; tray on real desktops in manual 2F |
| 2G M1 end-to-end on Linux | b0caac9 | yes | verified on Linux | `tool/e2e_ssh_agent/run.sh`; CI step added in 3C (not yet run on CI) |
| 3A Windows pipes | 2825715 | yes | written-unverified | runner never compiled; Dart side tested with a fake channel |
| 3B Pageant pipe and window | 2832b4f | yes | written-unverified | same commit as 4B |
| 3C Manual checklists, CI, docs | fdd85a2 | yes | done | manual checks, CI steps (not yet run on CI), CLAUDE.md |
| 4A Policy integration, forwarded and constraints | d557c8e | yes | verified on Linux | same commit as 4C; entry editor on screen in manual 4A and 4C |
| 4B Peer identity | 2832b4f | yes | verified on Linux | Linux pid and start time; macOS and Windows in manual 4B; macOS uses no audit token (see manual macOS section) |
| 4C Notifications | d557c8e | yes | verified on Linux | D-Bus; macOS and Windows have none yet |
| 4D Native signer | b578da5 | yes | verified on Linux | Linux x64; Windows and macOS written-unverified |
| 4E Security review | a52212e | yes | done | `reports/ssh_agent_security_review.md` |
| 5A Key generation and entry builder (core) | 7b2a446 | yes | verified on Linux | core only |
| 5A Key management UI | 411833a | yes | verified on Linux (widget tests; Linux and web builds) | generate dialog |
| 5B Import with conversion, export | 411833a | yes | verified on Linux (widget tests) | PPK, PKCS#8, PEM and AEAD keys converted to OpenSSH |
| 5C SSH config and Git signing helpers | 82f2002 | yes | verified on Linux (unit, widget and temp-HOME tests); macOS and Windows helpers written-unverified | real `git config --global` not run |
| 5D Bitwarden and 1Password keys at import | 80c9179 | yes | verified on Linux | `test/import/kdbx_builder_test.dart` |
| 5E Key management on web and mobile | 411833a | yes | verified (capability-swapped widget tests; web build) | not run on a device |
