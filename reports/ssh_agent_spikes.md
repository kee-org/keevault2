# SSH agent spikes

Results of the P0 spikes in `reports/ssh_agent_stages.md`. Each stage appends its own section. Throwaway code lives in
`tool/ssh_agent_spikes/`.

## 0A Unix socket, peer credentials and OpenSSH behaviour

Plan: D7 ("Linux and macOS: a dart:io Unix socket in a private directory"), prototype questions 1, 4 and 5.
Files: `tool/ssh_agent_spikes/unix_socket_spike.dart` (probe and logging agent), `tool/ssh_agent_spikes/run_0a.sh`
(driver). Run on Linux x64, Dart from `.fvmrc` (FVM), OpenSSH 9.6p1, PuTTY 0.81.

### Commands

Run from the repository root. Both need the unsandboxed shell (FVM SDK cache, and the driver starts local servers).

```
fvm dart run tool/ssh_agent_spikes/unix_socket_spike.dart probe "$TMPDIR"

SSHD=/tmp/claude-1000/s/764926581711/scratchpad/sshtools/sshd \
PLINK=/tmp/claude-1000/s/764926581711/scratchpad/sshtools/plink \
bash tool/ssh_agent_spikes/run_0a.sh
```

`run_0a.sh` takes about 2 minutes (phase C waits 120 s). `SKIP_WAIT=1` skips phase C. `SSHD` and `PLINK` default to
the `PATH`. `DART` defaults to `fvm dart`. The driver writes all logs to a `kvspike0a.*` directory under `$TMPDIR`.
Both `fvm dart analyze tool/ssh_agent_spikes/` and `dart format --set-exit-if-changed` pass.

### Results: socket, peer credentials, stale sockets (question 1, D7 steps 1 to 4)

| Check | Result |
|---|---|
| Directory created, then `chmod` 0700 through libc FFI | Works, mode 700 |
| `ServerSocket.bind(InternetAddress(path, type: unix), 0)` | Works. The socket is created with the umask (775). `chmod` 0600 through FFI then gives mode 600 |
| `Socket.getRawOption(RawSocketOption(1, 17, 12 bytes))` on an accepted connection | Returns `SO_PEERCRED`: pid, uid, gid. Matched a python3 child pid and our uid (1000). Also matched the in-process Dart client's pid |
| Peer `/proc/<pid>/exe` | Readable (`/usr/bin/python3.12`) |
| Peer start time from `/proc/<pid>/stat` field 22 | Readable (clock ticks) |
| `PPid` chain | Readable: child to Dart probe to shell to the launching tools |
| `bind` on a path that already has a live socket | Throws `SocketException` (Dart reports errno -1 with the message "shared flag ... needs to be `true`"). The file is left alone |
| `connect` to a stale socket (no listener) | `SocketException` errno 111, "Connection refused". This is the stale test in D7 step 2 |
| `bind` over a stale socket without unlinking | Throws, "File exists with given unix domain address" |
| `File(path).deleteSync()` on a stale socket | Works (removes the socket file) |
| `bind` after unlinking | Works |
| Regular file at the socket path | `FileStat.type` is `file`, so the listener must refuse it (D7 step 1). Not unlinked by the probe |
| `ServerSocket.close()` | **Removes the socket file** (`exists=false` after `close()`). The plan allowed for this not being guaranteed, so the agent should still delete the file explicitly on quit (and after a crash, through the stale check) |
| Path length | A 107-byte path binds. A 108-byte path throws "The length of path exceeds the limit". So check `utf8.encode(path).length <= 107` before binding |

The uid check (D7 "reject any peer whose uid differs from our own") works from the same `SO_PEERCRED` value. It was not
tested with a client of another uid (that needs a second account), so it is verified only on the matching-uid path.

### Results: OpenSSH and PuTTY behaviour (question 4)

Message order from the logging agent, one line per message, types and lengths only (from `run_0a.sh`, phase A):

- `ssh` (OpenSSH 9.6, default key exchange): on the first connection, **`session-bind@openssh.com` (EXTENSION 27, len
  240) comes first**, then `REQUEST_IDENTITIES` (11) on the same connection, then `SIGN_REQUEST` (13) on that connection.
  The ssh debug log reads "get_agent_identities: bound agent to hostkey", and the signature uses
  `publickey-hostbound-v00@openssh.com`. So the host key is known to the agent before the identity list is requested,
  which means host-scoped key ordering is possible (question 4 answered: "before").
- `ssh` treats a `FAILURE` reply to `session-bind@openssh.com` as harmless. In phase B the agent answered every EXTENSION
  with FAILURE (`--fail-extensions`). `ssh` then sent `REQUEST_IDENTITIES` and `SIGN_REQUEST` as normal, and login
  succeeded (`rc=0`).
- `ssh-add -l` sends **only** `REQUEST_IDENTITIES`. It sends no extension.
- `plink -agent` (PuTTY 0.81) sends **no** `session-bind`. It opens one connection for `REQUEST_IDENTITIES` and a second
  connection for `SIGN_REQUEST`. It never sends an extension, so the agent does not have to answer one for PuTTY.
  Login succeeded in phases A and B.

So the agent must reply to `session-bind` (SUCCESS) for ssh to get host-bound signatures. The alternative (FAILURE) also
works for login, but then the host-scoped ordering and host-bound signing are lost.

Phase A sshd login with `ssh -o IdentityAgent=<Dart socket>` and `plink -agent` both returned `kv-ok` (rc 0). The key
was served by the Dart agent from the `.pub` file, and the signature came from the upstream OpenSSH agent (see
deviations).

### Results: wait times with an agent that never replies (question 5)

Phase C: silent agent (reads, logs, never replies). `ssh-add -l`, `ssh` and `plink -agent` run in parallel, each under
`timeout 120`:

| Client | Waited at | rc |
|---|---|---|
| `ssh-add -l` | `REQUEST_IDENTITIES` (no reply) | 124 (killed at 120 s) |
| `ssh` | `session-bind` (no reply, never reached identities) | 124 (killed at 120 s) |
| `plink -agent` | `REQUEST_IDENTITIES` (no reply) | 124 (killed at 120 s) |

None of the three gave up on its own within 120 s. The only timeout is the one in the driver. So the client side has no
deadline the agent can rely on, and Kee Vault must send its own reply (including FAILURE) within the time it has
decided on. The plan's 60 s unlock-then-approve wait is inside that range, but the client will not give up if Kee Vault
never answers. Not tested: whether `ssh` gives up if the agent closes the connection without replying. That would be
the next thing to check before stage 2B.

### Deviations from the brief

- **The served key is not signed in Dart.** The brief asks the Dart agent to serve one Ed25519 key. The spike answers
  `REQUEST_IDENTITIES` from the `.pub` file in Dart, but forwards `SIGN_REQUEST` (and the other extensions) to a real
  OpenSSH `ssh-agent` (`--upstream`) that holds the same key. This keeps signatures real and avoids adding `cryptography`
  to a throwaway spike. Pure-Dart Ed25519 belongs to stage 1F.
- The agent was built with `dart compile exe` so the driver kills the agent process itself. The probe runs with
  `fvm dart run`.
- `chmod` of the socket runs after `bind`, so for a short time the socket has the umask mode inside the 0700 directory.
  The directory mode is the real guard (as D7 says). Stage 2B can also `chmod` the directory and check the socket mode.
- sshd (OpenSSH 9.6) runs as a non-root user with `UsePAM no`, `StrictModes no` and `-f` config. It did not need
  `/run/sshd` or any other option. A key in an `AuthorizedKeysFile` in `$TMPDIR` worked.

### Go / no-go for D7

**GO** for `dart:io` Unix sockets in a 0700 directory on Linux, with the peer check through `getRawOption` (`SO_PEERCRED`).
Peer pid, uid and gid are available on Linux x64. Stale-socket handling and the 107-byte limit work as the plan
describes. `close()` removes the socket file here, but the agent should still delete it explicitly on quit.

Open for later stages: (a) the client wait behaviour when the agent drops the connection (not tested); (b) macOS
`LOCAL_PEERPID` / `LOCAL_PEERTOKEN` and the Flatpak PID check (not testable on this machine); (c) pure-Dart Ed25519
signing (stage 1F).

### Logs

The driver's logs are in the `kvspike0a.*` directory under `$TMPDIR` of the last run (`phase-A-agent.log`,
`phase-A-ssh-verbose.log`, `phase-B-agent.log`, `phase-C-agent.log`, `C-*.out`, `C-*.rc`). They are not in the repository.

## 0B Rust signer (Linux x64): ssh-key, RSA advisory, C ABI

Plan: D6, prototype question 6. Files: `native/kv_ssh_crypto/` (crate, `src/lib.rs`, `tests/abi.rs`, `Cargo.lock`),
`tool/ssh_agent_spikes/ffi_sign.dart`. Host: Linux x64, rustc/cargo 1.100.1 (stable), Dart from `.fvmrc`, OpenSSH 9.6p1.

### Versions

| Crate | Version | Pulled by |
|---|---|---|
| `ssh-key` | 0.7.0 (features `ed25519 ecdsa p256 p384 p521 rsa getrandom std alloc`) | direct |
| `rsa` | **0.10.0** | direct (`rsa = "0.10"`) and `ssh-key` 0.7.0 |
| `getrandom` | 0.4.3 (`sys_rng`) | direct, for the blinding RNG |
| `zeroize` | 1.x | direct (wipes the encoded signature blob) |

The first attempt used `ssh-key` 0.6.7, which pulls `rsa` 0.9.10. It was dropped for two reasons, both measured:

- **ssh-key 0.6.7 cannot sign RSA at all.** Its `TryFrom<&RsaKeypair> for rsa::RsaPrivateKey` passes `p` twice
  (`vec![p, p]`, `src/private/rsa.rs`), so `from_components` validation fails for every key. Every RSA sign returned
  `Crypto`. ssh-key 0.7.0 passes `p` and `q`.
- **ssh-key's own RSA `Signer` always uses SHA-512 and calls `sign(None, ...)` with no RNG**, so it is unblinded
  (`src/signature.rs`, and `rsa` `pkcs1v15::SigningKey::try_sign`). The crate therefore calls `rsa` directly:
  `pkcs1v15::SigningKey::<Sha256|Sha512>::try_from(&RsaKeypair)` then `try_sign_with_rng(&mut SysRng, data)`.

### RUSTSEC-2023-0071 (Marvin)

- Source: https://rustsec.org/advisories/RUSTSEC-2023-0071.html. Issued 2023-11-28, CVE-2023-49092, crate `rsa`,
  **patched in `>=0.10.0`**.
- rsa 0.9.10 (the last 0.9 release, 2026-01-06 changelog covers only a prime-1 panic fix) still says in its README that
  it "is vulnerable to the Marvin Attack". rsa 0.10.0 (2026-11-08) says "previously vulnerable" and lists the
  constant-time work (crypto-bigint modexp, `draft-irtf-cfrg-rsa-guidance` hardening, ~11 PRs) in its changelog.
  Sources: https://github.com/RustCrypto/RSA (`README.md`, `CHANGELOG.md`).
- **Result: fixed in the version we use (rsa 0.10.0), so RSA can go through Rust.** Not verified by measuring timing.
  Stage 4D still needs to confirm this before RSA is routed natively.

### C ABI (`native/kv_ssh_crypto/src/lib.rs`)

```c
// status codes (int32): 0 OK, 1 NULL_ARG, 2 PARSE, 3 ENCRYPTED, 4 UNSUPPORTED_KEY_TYPE, 5 UNSUPPORTED_FLAGS,
//                       6 INVALID_HANDLE, 7 BUFFER_TOO_SMALL (out_len = needed), 8 SIGN_FAILED, 9 ENCODE, 10 PANIC
const char* kv_ssh_version(void);                       // static, NUL-terminated
int32_t kv_ssh_load_openssh(const uint8_t* key, size_t key_len, uint64_t* out_handle);
int32_t kv_ssh_public_blob(uint64_t handle, uint8_t* out, size_t out_cap, size_t* out_len);
int32_t kv_ssh_sign(uint64_t handle, const uint8_t* data, size_t data_len, uint32_t flags,
                    uint8_t* out, size_t out_cap, size_t* out_len);   // out = SSH signature blob
int32_t kv_ssh_free(uint64_t handle);
int32_t kv_ssh_free_all(void);                          // for lock
uint64_t kv_ssh_key_count(void);                        // diagnostics
```

- Flags: 0 (ignored for Ed25519 and ECDSA), `2` = rsa-sha2-256, `4` = rsa-sha2-512. For RSA, exactly one of 2/4 is
  required. **Flags 0 (ssh-rsa SHA-1) is refused with UNSUPPORTED_FLAGS on purpose.** Stage 4D must match this in Dart.
- Keys: only unencrypted OpenSSH input. Encrypted keys return ENCRYPTED. PEM/PKCS#8/PPK are not accepted here.
- Every export runs inside `catch_unwind`. The release profile keeps `panic = "unwind"` so the guard works.
- Handles are `u64` from a process-global `Mutex<HashMap<u64, Arc<PrivateKey>>>`. Signing clones the `Arc` and releases
  the lock first. `free_all` clears the map; `ssh-key` zeroizes the key material on drop.
- The output buffer is caller-provided. On BUFFER_TOO_SMALL the needed size is written to `out_len`, and the Dart side
  retries once.
- Not verified: whether `ssh-key`'s OpenSSH parser leaves copies of the input in memory. Dart wipes its own copies.

### Build

```
cd native/kv_ssh_crypto && cargo build --release       # clean build: 12.7 s wall on this 24-core machine
cargo test --release                                    # 8 integration tests in tests/abi.rs, all pass (~15 s)
```

`target/release/libkv_ssh_crypto.so`: **1,095,224 bytes** (1.04 MiB), stripped, `lto = true`, `codegen-units = 1`.
Exported symbols checked with `nm -D`: `kv_ssh_free`, `kv_ssh_free_all`, `kv_ssh_key_count`, `kv_ssh_load_openssh`,
`kv_ssh_public_blob`, `kv_ssh_sign`, `kv_ssh_version`. `Cargo.lock` is committed with the crate, and `native/kv_ssh_crypto/target/`
is in `.gitignore`. `cargo fmt` and `cargo clippy` are **not installed** in this toolchain, so neither was run.

Rust tests (`tests/abi.rs`, serialised because the key store is global): Ed25519, ECDSA P-256/384/521 and RSA
(SHA-256 and SHA-512) round trips, each verified with `ssh-key`'s own `Verifier` and rejected over a changed message;
RSA flags 0 and both-flags refused; garbage input; unknown handle; BUFFER_TOO_SMALL reports the size; `free_all`.

### Dart verification (`fvm dart run tool/ssh_agent_spikes/ffi_sign.dart`)

Generates throwaway keys with `ssh-keygen` (Ed25519, RSA 3072, ECDSA 256/384/521, passphrase-protected Ed25519) in a
`kv_ssh_0b_*` directory under `$TMPDIR`, starts `ssh-agent -D`, loads keys with `ssh-add`, and runs 52 checks. **All pass**:

1. Load, and the public blob equals the `.pub` file, for all five unencrypted keys.
2. **Byte-identical to the real ssh-agent**: Ed25519 (flags 0), RSA (flags 2 and 4). PKCS#1 v1.5 and Ed25519 are
   deterministic, so the blinded RSA output matches OpenSSH's. The agent is spoken to directly from Dart over the Unix
   socket (SIGN_REQUEST, type 13). ECDSA is randomised and is not compared byte-for-byte.
3. **OpenSSH accepts the signature**: each signature is wrapped in an SSHSIG envelope (namespace `kv-spike-0b`, SHA-512),
   `ssh-keygen -Y check-novalidate` returns 0, and the same envelope over a changed message returns non-zero. This is
   done for every key type and flag, including ECDSA P-256/384/521.
4. Error codes: passphrase key gives 3, garbage gives 2, RSA flags 0 and both-flags give 5, a second free gives 6,
   signing with a freed handle gives 6, and every handle is gone after `free_all` (6).

Timing (release `.so`, FFI copies included, this machine): **Ed25519 sign about 70 to 80 µs/op; RSA-3072 SHA-256 sign
about 5.3 ms/op** (200 ops). RSA-4096 was not measured.

### Go / no-go for D6

**GO** for the native signer on Linux x64. The Rust route gives verified RSA (after moving to rsa 0.10), Ed25519 and
ECDSA, output that matches OpenSSH, and the error and lifecycle behaviour the plan needs. Two findings change the plan:
the ssh-key 0.6 RSA bug (the 0.7 release is required), and the ssh-key RSA signer is unblinded and SHA-512 only, so
stage 4D must call `rsa` directly with `try_sign_with_rng`.

### What the other targets need (not attempted)

- **Windows (MSVC)**: `rustup target add x86_64-pc-windows-msvc`, build on Windows with the MSVC build tools. There are no
  C dependencies, so no OpenSSL. `getrandom` uses `BCryptGenRandom`. The output is `kv_ssh_crypto.dll`, copied next to
  the runner exe by CMake, and the MSIX/zip payloads must include it. Needs a Windows CI job.
- **macOS universal**: `rustup target add aarch64-apple-darwin x86_64-apple-darwin`, build each with
  `MACOSX_DEPLOYMENT_TARGET` set, then `lipo -create -output libkv_ssh_crypto.dylib` for both. Set the install name
  (`install_name_tool -id @rpath/...`), embed it in the app's Frameworks, and codesign it with the app. Needs a macOS
  runner and the Xcode project wiring.
- **Flatpak**: the manifest needs the `org.freedesktop.Sdk.Extension.rust-stable` SDK extension. flatpak-builder runs
  without network, so the crates must be vendored (`cargo vendor` or `flatpak-cargo-generator` sources in the manifest).
  The `Cargo.lock` in this crate is what makes that reproducible.
- **CI**: the root `pubspec.yaml` stays as it is. Any CI step needs rustup, and the cache must cover `target/`.

### Not done

- rsa 0.10 timing was not compared with the blinded Dart signer (stage 4D).
- RSA-4096 timing, and a self-test in Dart (stage 4D's known-answer check).
- `zeroize` is a direct dependency. It wipes the encoded signature blob after it is copied out. Key material is wiped by `ssh-key`.

## 1F Signer and signature verification (question 7)

### Commands

```bash
fvm dart run tool/ssh_agent_spikes/sign_benchmark.dart 20
fvm dart compile exe tool/ssh_agent_spikes/sign_benchmark.dart -o $TMPDIR/sign_bench_aot/sign_benchmark
$TMPDIR/sign_bench_aot/sign_benchmark 20
```

Run from the repository root on Linux x64. Each case loads an unencrypted test key once, does two warm-up signs, then
times 20 signs of a 64-byte message. RSA uses `rsa-sha2-256` (flag 2), which includes the blinding and the final
`s^e == m` self-check. The numbers are medians, with min and max for scale.

### Results

| Key | JIT median (`dart run`) | AOT median (`dart compile exe`) | AOT min to max |
| --- | --- | --- | --- |
| Ed25519 | 3.02 ms | 2.01 ms | 1.99 to 2.45 ms |
| ECDSA P-256 (RFC 6979) | 4.62 ms | 3.92 ms | 3.90 to 4.27 ms |
| ECDSA P-521 (RFC 6979) | 21.70 ms | 20.56 ms | 20.32 to 22.49 ms |
| RSA-2048 (`rsa-sha2-256`, blinded CRT) | 4.52 ms | 4.22 ms | 4.15 to 4.42 ms |
| RSA-4096 (`rsa-sha2-256`, blinded CRT) | 26.44 ms | 27.08 ms | 26.71 to 28.01 ms |

Answer to question 7: an RSA-4096 signature takes about 27 ms in Dart on this Linux x64 machine. AOT does not beat JIT
for RSA because the time is spent in `BigInt` arithmetic, which the VM implements natively in both modes. This machine
is not the slowest supported desktop, so the figure is a lower bound for the cost of one signature, not a guarantee.
At one signature per connection it is well inside what `ssh` waits for.

### Vectors

- 26 recorded agent signatures (`signatures.json`): Ed25519 and RSA are byte-equal to ssh-agent (20 entries, all flags
  and certificate entries). ECDSA (6 entries) is random-k in OpenSSH, so the recorded signatures and our fresh ones are
  both verified.
- 14 SSHSIG signatures (`manifest.json`): all verify. The 8 Ed25519 and RSA ones are re-signed by the Dart signer and
  are byte-equal to the `.sig` blob.

### Decisions backed by the OpenSSH source

The source is OpenSSH 9.6p1 (`ssh-agent.c`, `ssh-rsa.c`, `ssh-ecdsa.c`, `ssh-ed25519.c`, `sshkey.c`).

- **Combined RSA flags (2 and 4).** `agent_decode_alg` tests `SSH_AGENT_RSA_SHA2_256` first, so `rsa-sha2-256` wins
  when both bits are set (`ssh-agent.c` 660 to 673). The certificate branch tests SHA-256 first as well.
- **Certificates.** For `rsa-sha2-256-cert-v01@openssh.com` the agent passes a cert-suffixed name to `sshkey_sign`
  (`ssh-agent.c` 667 to 671). `rsa_hash_id_from_keyname` maps it to SHA-256 (`ssh-rsa.c` 311 to 315). The blob is then
  written with `rsa_hash_alg_ident(hash_alg)` (`ssh-rsa.c` 452), which is the plain name. ECDSA writes
  `sshkey_ssh_name_plain(key)` (`ssh-ecdsa.c` 268), and Ed25519 writes the literal `ssh-ed25519` (`ssh-ed25519.c` 181).
  So the blob never contains `-cert-v01`. The verifier accepts a certificate blob and checks the plain key it certifies.
- **Flags on non-RSA keys.** `agent_decode_alg` returns NULL for them (`ssh-agent.c` 673), so the flags are ignored.
- **Unknown flags.** OpenSSH does not reject unknown bits (`process_sign_request2`, `ssh-agent.c` 833 to 938). This
  signer throws `SshSignFlagsException`, as the brief requires. That is stricter than OpenSSH, deliberately.
- **ECDSA s value.** OpenSSH calls `ECDSA_do_sign` and writes `mpint r, mpint s` without normalising s
  (`ssh-ecdsa.c` 255 to 266). The Dart signer does not normalise either.
- **ECDSA hash.** 256, 384 and 521 use SHA-256, SHA-384 and SHA-512, as `sshkey_ec_nid_to_hash_alg` does.

### Deviations from the brief

- `verifySshSignature` returns `Future<bool>`, not `bool`. The only Ed25519 verifier in `package:cryptography` (2.9.0,
  already in `pubspec.yaml`) is asynchronous. Stage 1H must `await` it.
- `ssh_signature.dart` also holds the SSHSIG parser (`parseSshSig`, `verifySshSig`, `sshSigSignedData`) and the flag
  helpers (`sshRsaHashForFlags`, `signatureAlgorithmFor`). The SSHSIG parser is needed by the plan's session-bind
  logic, so it lives in the library rather than in the tests.
- Two small helpers were added to the folder: `crypto/rsa_pkcs1_v15.dart` (EMSA encoding, I2OSP/OS2IP, the hash enum)
  and `crypto/bytes.dart` (a byte compare). `rsaPrivateOperation` and `RsaCrtKey` are public top-level so the blinding
  test can call them with a fixed blinding factor.
- Key residue: the Ed25519 seed copy is zeroed on release. The RSA and ECDSA BigInts cannot be zeroed in Dart, so
  release drops them. This is the residual already recorded in the plan (D6).
- The benchmark imports the test-only key loader (`test/ssh_agent/crypto/test_key_loader.dart`) instead of copying it.

### Tests

`fvm flutter test test/ssh_agent/crypto/`: 75 passed, 0 failed. This covers the 26 agent vectors, the SSHSIG vectors,
negative and malformed input, blinding, the CRT self-check, flag handling and handle lifecycle.
`fvm flutter analyze lib/ssh_agent test/ssh_agent`: no issues.

### Not done

- Stage 1D is not used. Keys come from the test loader, which handles only unencrypted `openssh-key-v1` files.

## 4D Native signer: productionised crate, factory, timings

Plan: D6. Files: `native/kv_ssh_crypto/` (`src/lib.rs`, `tests/abi.rs`, `Cargo.toml`, `Cargo.lock`),
`lib/ssh_agent/crypto/native_ssh_signer*.dart`, `lib/ssh_agent/crypto/ssh_signer_factory.dart`,
`lib/ssh_agent/crypto/ssh_signer_self_test.dart`, `tool/ssh_agent_spikes/native_selftest.dart`,
`tool/ssh_agent_spikes/sign_benchmark.dart` (now times both signers). Host: Linux x64, cargo 1.100.1, Dart 3.14.0 (FVM
3.50.0), 24 cores.

### Changes from the 0B spike

- **Flags 0 are SHA-1 `ssh-rsa`** (RFC 9987 requires it). The spike refused them. Verified byte-equal to ssh-agent's
  recorded signatures (`openssh/rsa-*_plain.pub`, flags 0).
- **Both hash bits (2 and 4) select rsa-sha2-256**, as OpenSSH's agent does. The spike refused them.
- **Unknown flag bits (anything but 2 and 4) are refused for every key type**, not just RSA. The check runs before the
  handle lookup, as in the Dart signer.
- ECDSA nonces are RFC 6979. Two runs of the same input give the same bytes, and the output for P-256, P-384 and P-521
  is **byte-equal to DartSshSigner** (both sides use RFC 6979), not only verifiable.
- `rsa` 0.10.0 (Marvin fixed), `ssh-key` 0.7.0, plus `sha1` 0.11.0 (the same line rsa 0.10 uses) for the SHA-1 path.
- Every export runs through `catch_unwind`, including `kv_ssh_key_count` (the release profile keeps `panic = "unwind"`).
- The release profile is unchanged: lto, codegen-units 1, strip, opt-level 3.

### Rust tests

`cargo test --release` in `native/kv_ssh_crypto`: **12 passed, 0 failed** (`tests/abi.rs`). Covers Ed25519, ECDSA
P-256/384/521 and RSA round trips (flags 0, 2 and 4) with signature checks by ssh-key (ECDSA, Ed25519, rsa-sha2) and by
the `rsa` crate (ssh-rsa: ssh-key refuses to verify SHA-1 on purpose), refused unknown bits for all key types, both-bit
selection, RFC 6979 determinism, the handle lifecycle, `free_all`, the key count, BUFFER_TOO_SMALL, garbage input,
encrypted-input refusal and the version string.

### Dart checks

| Check | Result |
| --- | --- |
| `fvm flutter test test/ssh_agent/crypto/` | 115 passed, 0 failed, 0 skipped (library present) |
| same with `KV_SSH_CRYPTO_LIB` set to a missing file | 2 passed, 38 skipped (reason printed), 0 failed |
| `native_ssh_signer_test.dart` alone, library present | 40 passed: 26 vectors through both signers, then lifecycle, unknown flags, binding, self-test |
| `fvm dart run tool/ssh_agent_spikes/native_selftest.dart` on the built `.so` | PASS (self-test about 170 to 190 ms) |
| same on the debug bundle `build/linux/x64/debug/bundle/lib/libkv_ssh_crypto.so` | PASS |
| `tool/ssh_agent_spikes/ffi_sign.dart` (0B, updated checks) | ALL CHECKS PASSED (flags 0 signs ssh-rsa, both bits sign rsa-sha2-256, flag 8 refused) |
| `test/ssh_agent/web_safety_test.dart` | passed |
| `fvm flutter analyze` (whole project) | no issues |

### Timings (JIT, `fvm dart run tool/ssh_agent_spikes/sign_benchmark.dart 20`)

Medians of 20 signs of a 64-byte message, after two warm-up signs. Times are per signature and include the FFI copies
for the native column.

| Case | DartSshSigner | NativeSshSigner | Native min to max |
| --- | --- | --- | --- |
| Ed25519 | 2.90 ms | 0.07 ms | 0.07 to 0.25 ms |
| ECDSA P-256 | 4.30 ms | 0.47 ms | 0.47 to 0.57 ms |
| ECDSA P-521 | 20.75 ms | 1.11 ms | 1.10 to 1.32 ms |
| RSA-2048 (rsa-sha2-256) | 4.42 ms | 2.17 ms | 2.15 to 2.48 ms |
| RSA-4096 (rsa-sha2-256) | 25.30 ms | 10.79 ms | 10.58 to 11.02 ms |
| RSA-4096 (ssh-rsa, SHA-1) | 25.36 ms | 10.83 ms | 10.60 to 11.29 ms |

The native RSA-4096 figure is not comparable with the 0B spike's RSA-3072 figure (5.3 ms): the key size differs. The
Dart figure matches the 1F benchmark (26 to 27 ms). AOT timings were not taken in this stage.

### Build

- Clean release build of the crate: about 13 s wall (0B measured 12.7 s). Incremental `cargo build --release` with no
  changes: under 1 s.
- `libkv_ssh_crypto.so`: **1,104,704 bytes** stripped (0B: 1,095,224). Exports: `kv_ssh_version`,
  `kv_ssh_load_openssh`, `kv_ssh_public_blob`, `kv_ssh_sign`, `kv_ssh_free`, `kv_ssh_free_all`, `kv_ssh_key_count`.
  Dependencies: libc, libgcc_s.
- `fvm flutter build linux --debug` (with `~/.cargo/bin` on PATH): succeeded and installed
  `bundle/lib/libkv_ssh_crypto.so`.
- The CMake fallback was checked with a harness that copies the Linux block: with no cargo it warns and sets
  `KV_SSH_CRYPTO_BUILT` to FALSE; with `HOME` pointing at the rustup install it finds `~/.cargo/bin/cargo`.

### Deviations and notes

- `tool/ssh_agent_spikes/sign_benchmark.dart` gained the native column, so the 1F numbers are reproduced alongside it.
- The factory's `createSshSigner` takes an optional `libraryPath` (for tests). The environment variable
  `KV_SSH_CRYPTO_LIB` is honoured only when that argument is absent. The test for the missing-library fallback uses the
  argument, not the environment variable, because a Dart test cannot set the environment; the environment path was
  checked with `native_selftest.dart` instead.
- The self-test keys are generated test data (unencrypted, no passphrase). They contain the text
  `-----BEGIN OPENSSH PRIVATE KEY-----`, which secret scanners may flag. They are in
  `lib/ssh_agent/crypto/ssh_signer_self_test.dart` with a comment that says so.

### Not done

- Windows and macOS builds (UNVERIFIED, see `reports/ssh_agent_manual_checks.md`, 4D).
- Flatpak build.
- AOT benchmark for the native column.
- The coordinator's wiring in `lib/widgets/kee_vault_app.dart` (not edited, as instructed).
