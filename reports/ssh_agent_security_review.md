# SSH agent: security review (stage 4E)

Reviewed against the threat model in `reports/Kee Vault SSH agent plan.md` ("Approvals") and the checklist in
`reports/ssh_agent_stages.md` (4E), on the code as committed up to `fdd85a2`. "Verified" means checked by reading the code
and by a test that runs on Linux; "written" means the code exists but has not run on its platform yet (see
`reports/ssh_agent_manual_checks.md`).

## Checklist

| # | Control | Status | Evidence |
|---|---|---|---|
| 1 | Endpoint access: socket directory 0700 (refused if a symlink or owned by another uid), socket 0600, stale-socket handling that never removes a non-socket | Verified (Linux) | `transport/agent_listener_io.dart`; `test/ssh_agent/transport/agent_listener_test.dart` |
| 2 | Peer check: uid from `SO_PEERCRED` must equal ours, before any session exists | Verified (Linux); written (macOS) | `_onAccept` in `agent_listener_io.dart` |
| 3 | Windows pipes: protected DACL for the user SID only, `FILE_FLAG_FIRST_PIPE_INSTANCE`, `PIPE_REJECT_REMOTE_CLIENTS`, client SID compared with ours, process handle opened at connect, the pipe name never left unclaimed (replacement created before a failed instance is closed) | Written | `windows/runner/ssh_agent_pipes.cpp` |
| 4 | Pageant window: mapping owner must be the user SID (or the default owner SID, as PuTTY), reply bounded by `VirtualQuery` region size, requests shown as from an unverified program | Written | `windows/runner/pageant_window.cpp` |
| 5 | Framing: 256 KiB cap checked on the length prefix before the body is allocated; a broken frame closes the connection | Verified | `protocol/framing.dart`, fuzz tests |
| 6 | Parsers: every read bounds-checked, typed errors only, strict DER, minimal mpints; MACs, check ints and AEAD tags compared in constant time before decrypted bytes are used | Verified | `protocol/ssh_wire.dart`, `keys/*`, fuzz tests over every fixture |
| 7 | KDF limits before work: bcrypt rounds ≤ 2^20, Argon2 memory ≤ 1 GiB, passes ≤ 32, parallelism ≤ 16, PBKDF2 ≤ 1,000,000 | Verified | `keys/kdf_limits.dart` and the parser tests |
| 8 | Message subset: add/remove, smartcard (PKCS#11), lock/unlock and unknown messages get FAILURE | Verified | `agent/agent_session.dart` tests |
| 9 | Unknown keys are refused at once: no prompt, no unlock | Verified | controller tests |
| 10 | Classification before prompting: userauth parsed as OpenSSH does and must name the key being signed; SSHSIG namespace shown; anything else denied unless the entry opts in, and then always asked | Verified | `policy/request_classifier.dart`, `policy/approval.dart` |
| 11 | Session-bind: signature verified, at most 16 bindings, session id ≤ 128 bytes, no duplicates, no bind after a userauth signature, forwarding sticky, failure closes the connection; a hostbound userauth must match the last binding | Verified, including real `ssh` (e2e 3, 7) | `policy/session_bind.dart`, `test/ssh_agent/e2e/` |
| 12 | Forwarded requests: denied unless the entry allows forwarding, then always asked, never remembered, even with "never ask" | Verified (e2e 7a–7c) | `policy/approval.dart` |
| 13 | Destination constraints (KeeAgent): enforced per hop, refused on unbound connections and for non-userauth payloads | Verified (e2e 8) | `policy/destination_constraints.dart` |
| 14 | Approval scope: per entry, key fingerprint, payload kind (SSHSIG per namespace), program (exe + parent chain) and scope; unidentifiable peers never remembered; cache cleared on every lock | Verified | `policy/approval.dart`, `app/key_registry.dart` |
| 15 | Peer identity re-checked before every request (pid, start time, exe), closing the connection when it changes | Verified (Linux); written (macOS); Windows holds the process handle instead | `transport/peer_info*.dart` |
| 16 | Lock: private keys only while `VaultLoaded`; every handle released, approvals and timers cleared on the closed edge; a decryption still running when the vault locks is discarded; pending requests fail | Verified (unit and e2e 6) | `app/key_registry.dart`, controller |
| 17 | Every request is answered (60 s unlock and approval timeouts, FAILURE on lock or stop), because clients wait forever | Verified (e2e 6, controller tests) | `ssh_agent_controller.dart` |
| 18 | No key material on disk outside the vault; no writes as a side effect of reading or saving; attachments keep their protection flag; private key attachments created protected | Verified | `keeagent/ssh_key_entry.dart`, `lib/model/entry.dart` tests |
| 19 | No secrets in logs: log lines carry counts, fixed reasons, errno codes, message types and the peer-verified flag only | Verified by review (grep of every log call in `lib/ssh_agent`) | — |
| 20 | Signing: RSA blinded with a final s^e check (Dart); RFC 6979 ECDSA; native signer (Rust `rsa` 0.10, RUSTSEC-2023-0071 fixed) is the default when it loads and passes a known-answer self-test, keys held in zeroizing memory, library buffers zeroed on free | Verified (Linux) | `crypto/*`, `native/kv_ssh_crypto` |
| 21 | Approval dialog defaults to Deny (focus, Escape, back, barrier not dismissible); closes as Deny when the request is abandoned | Verified | `lib/widgets/ssh_agent/approval_dialog.dart` tests |

## Residual risks (accepted or open)

1. **Same-user processes.** The uid / SID check is the security boundary; a program running as the user can use any
   remembered approval for a program it can launch (for example `/usr/bin/ssh` from the same parent chain). This matches
   1Password and Bitwarden. "Ask every time" per key or vault-wide removes it.
2. **Dart memory.** With the Dart signer, `BigInt` private values and the resolved passphrase string cannot be zeroed; they
   are dropped on lock. The native signer removes this for signing, but parsing and the conversion to OpenSSH text still
   pass through Dart memory once per unlock.
3. **Listing while locked.** After the first unlock, the public-key list stays in memory and is listed while locked
   (as Bitwarden does). It reveals which keys the vault holds to any same-user process. Nothing is stored on disk.
4. **Notifications.** Use and approval notifications include the entry title and program name, which a lock screen may
   show (manual check 4C). They can be turned off.
5. **macOS peer identity** uses `LOCAL_PEERPID` and `proc_pidinfo`, not the audit token (`LOCAL_PEERTOKEN`) the plan
   prefers; pid reuse between accept and the per-request check is still detected by the start time. Open: switch to the
   audit token through the Swift runner when the macOS build is verified.
6. **Flatpak** may expose no peer pid; such peers are always asked and never remembered.
7. **Windows and macOS code is unverified.** Items 3, 4 and the macOS parts of 2 and 15 must pass the manual checks
   before release; until then the Windows transports should stay behind their settings (the Pageant ones are off by
   default).
8. **Hostile key files** inside the user's own vault can make a decryption slow up to the KDF caps (bcrypt 2^20 rounds is
   hours in Dart); decryption is lazy and per key, so it delays only that key's signatures.

## Findings fixed during the review

- Approval cache keyed per process (pid + start time) made "remember until lock" useless for command-line tools; now keyed
  per program, with the process re-checked per request (commit `2832b4f`).
- Approvals did not distinguish a login from an SSHSIG signature, or one SSHSIG namespace from another (`b4a71c6`).
- Windows pipe name could be left unclaimed between a failed instance and its replacement (`2825715`, `2832b4f`).
- The Windows FFI buffers depended on a C runtime lookup; the native library now provides its own zeroing allocator (`b578da5`).
- A listener that threw while starting left the status at "off" with nothing shown (`b0caac9`).
