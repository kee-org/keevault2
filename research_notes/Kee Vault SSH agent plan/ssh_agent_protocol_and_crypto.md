# SSH agent protocol, key formats, signature algorithms and Dart crypto for a Kee Vault 2 SSH agent

Research date: 2026-12-04. Sources were fetched in this session unless marked "(not re-fetched)" or "(from memory)". Where a fact comes only from source code I downloaded (OpenSSH, dartssh2, PointyCastle), the code file is cited. Transport details (Unix sockets, named pipes, launchd) are covered more fully in `macos_linux_transports.md`; this file only touches them where they affect protocol compatibility.

## 1. The agent protocol: standard status, messages, framing, and what a vault-backed agent should support

### Takeaway
The agent protocol is now a published IETF standard: **RFC 9987, "Secure Shell (SSH) Agent Protocol" (D. Miller, Proposed Standard, May 2026)**, formerly draft-ietf-sshm-ssh-agent (last revision -16). It is a simple length-prefixed request/response protocol. A vault-backed agent needs only REQUEST_IDENTITIES, SIGN_REQUEST (with the RSA SHA-2 flags), the `query` extension and `session-bind@openssh.com`. Everything else (ADD/REMOVE identities, smartcard, LOCK/UNLOCK) can be refused with SSH_AGENT_FAILURE, or given vault-specific meaning.

### Cited Findings

**Status**
- RFC 9987, *Secure Shell (SSH) Agent Protocol*, author D. Miller (OpenSSH), published May 2026 as a Proposed Standard (IETF stream, sshm WG). The last draft was draft-ietf-sshm-ssh-agent-16. Datatracker was last updated 2026-05-28. Responsible AD: Deb Cooley. — [Datatracker](https://datatracker.ietf.org/doc/draft-ietf-sshm-ssh-agent/); [RFC 9987](https://www.rfc-editor.org/rfc/rfc9987.html)

**Framing**
- Every message is `uint32 length`, `byte type`, `byte[length-1] contents`. The data types (string, mpint, uint32, bool) are the RFC 4251 types. — [RFC 9987 §5](https://www.rfc-editor.org/rfc/rfc9987.html)
- The RFC gives no maximum message size. — [RFC 9987](https://www.rfc-editor.org/rfc/rfc9987.html)
- OpenSSH's ssh-agent drops the connection if the declared length exceeds `AGENT_MAX_LEN` (256*1024 bytes). — [ssh-agent.c](https://github.com/openssh/openssh-portable/blob/master/ssh-agent.c)

**Message numbers (client to agent)**
- REQUEST_IDENTITIES 11, SIGN_REQUEST 13, ADD_IDENTITY 17, REMOVE_IDENTITY 18, REMOVE_ALL_IDENTITIES 19, ADD_SMARTCARD_KEY 20, REMOVE_SMARTCARD_KEY 21, LOCK 22, UNLOCK 23, ADD_ID_CONSTRAINED 25, ADD_SMARTCARD_KEY_CONSTRAINED 26, EXTENSION 27. — [Datatracker / RFC 9987](https://datatracker.ietf.org/doc/draft-ietf-sshm-ssh-agent/)

**Message numbers (agent replies)**
- FAILURE 5, SUCCESS 6, IDENTITIES_ANSWER 12, SIGN_RESPONSE 14, EXTENSION_FAILURE 28, EXTENSION_RESPONSE 29. — [Datatracker / RFC 9987](https://datatracker.ietf.org/doc/draft-ietf-sshm-ssh-agent/)

**Reserved numbers**
- 1-4, 7-10, 15-16 and 24 are reserved for legacy SSH-1 agents and must not be reused. 0 is reserved. 240-255 are for private use. — [Datatracker / RFC 9987](https://datatracker.ietf.org/doc/draft-ietf-sshm-ssh-agent/)

**REQUEST_IDENTITIES**
- Request: byte 11. Reply: byte 12, `uint32 nkeys`, then for each key `string key blob` and `string comment` (UTF-8). — [RFC 9987 §5.5](https://www.rfc-editor.org/rfc/rfc9987.html)

**SIGN_REQUEST**
- Request: byte 13, `string key blob`, `string data`, `uint32 flags`. Success reply: byte 14, `string signature`. — [RFC 9987 §5.6](https://www.rfc-editor.org/rfc/rfc9987.html)
- The agent returns SSH_AGENT_FAILURE if the flags are unsupported, the key is absent, or the user refuses confirmation. — [RFC 9987 §5.6](https://www.rfc-editor.org/rfc/rfc9987.html)
- Flags: `SSH_AGENT_RSA_SHA2_256 = 0x02` and `SSH_AGENT_RSA_SHA2_512 = 0x04`. Both apply only to `ssh-rsa` keys. `0x01` is reserved for historical implementations. — [RFC 9987](https://www.rfc-editor.org/rfc/rfc9987.html)

**ADD_IDENTITY key encodings**
- Each request is `byte type`, `string key type`, the key data, `string comment`, and for the constrained variant, constraints. — [RFC 9987 §5.2](https://www.rfc-editor.org/rfc/rfc9987.html)
- `ssh-rsa`: `mpint n, e, d, iqmp, p, q`. — [RFC 9987 §5.2.4](https://www.rfc-editor.org/rfc/rfc9987.html)
- `ecdsa-sha2-*`: `string curve name, string Q, mpint d`. — [RFC 9987 §5.2.2](https://www.rfc-editor.org/rfc/rfc9987.html)
- `ssh-ed25519` / `ssh-ed448`: `string ENC(A), string k||ENC(A)`. — [RFC 9987 §5.2.3](https://www.rfc-editor.org/rfc/rfc9987.html)
- `ssh-dss`: `p, q, g, y, x`. — [RFC 9987 §5.2.1](https://www.rfc-editor.org/rfc/rfc9987.html)
- The RFC does not define certificate or FIDO key encodings (see section 3). — [RFC 9987](https://www.rfc-editor.org/rfc/rfc9987.html)

**Constraints**
- Lifetime (1), Confirm (2), Extension (255). An agent that does not recognise a constraint must stop parsing and return SSH_AGENT_FAILURE. — [Datatracker / RFC 9987](https://datatracker.ietf.org/doc/draft-ietf-sshm-ssh-agent/)

**LOCK / UNLOCK**
- LOCK: byte 22, `string passphrase`. It fails if the agent is already locked.
- UNLOCK: byte 23, `string passphrase`. It succeeds only if the agent is locked and the passphrase matches.
- "When locked, an agent MUST suspend processing of sensitive operations." Agents SHOULD counter brute-force attempts.
- — [RFC 9987 §5.7, §10](https://www.rfc-editor.org/rfc/rfc9987.html)
- OpenSSH behaviour while locked:
  - REQUEST_IDENTITIES gets an empty list.
  - Extensions still go to `process_extension`, where `session-bind@openssh.com` is handled first so it works while locked.
  - Every other request, including sign requests, fails.
  - — [ssh-agent.c](https://github.com/openssh/openssh-portable/blob/master/ssh-agent.c)

**Extensions**
- Request: byte 27, `string extension type`, then type-specific contents.
- An unsupported type gets an empty SSH_AGENT_FAILURE. Success is SSH_AGENT_SUCCESS or EXTENSION_RESPONSE (29). A supported extension that fails SHOULD return EXTENSION_FAILURE (28).
- Vendor names must carry a domain suffix (`@example.com`).
- — [RFC 9987 §5.8](https://www.rfc-editor.org/rfc/rfc9987.html)
- `query` extension: request is byte 27, `string "query"`. Reply is byte 29, `string "query"`, `string[] supported extension types`. — [RFC 9987 §5.8.1](https://www.rfc-editor.org/rfc/rfc9987.html)

**IANA and forwarding names**
- IANA registries were created for extension request names (initial entry "query"), constraint extension names (empty), and channel/request names `agent-forward`, `agent-req` and `agent-connect`. — [Datatracker](https://datatracker.ietf.org/doc/draft-ietf-sshm-ssh-agent/)
- The pre-standard names `auth-agent-req@openssh.com` / `auth-agent@openssh.com` remain in use. The standard names should be used only when the peer advertises them. — [Datatracker](https://datatracker.ietf.org/doc/draft-ietf-sshm-ssh-agent/)
- Clients should prefer ADD_IDENTITY over ADD_ID_CONSTRAINED when there are no constraints. — [Datatracker](https://datatracker.ietf.org/doc/draft-ietf-sshm-ssh-agent/)
- Designated experts are asked to keep new numeric codepoints to a minimum and to steer requesters towards named extensions. — [Datatracker](https://datatracker.ietf.org/doc/draft-ietf-sshm-ssh-agent/)

**Implementation support**
- OpenSSH 10.3 (2026-04-02):
  - prefers the IANA codepoints for agent forwarding when the server advertises them;
  - implements `query` in ssh-agent, with `ssh-add -Q` to list agent extensions;
  - makes extension failures return SSH_AGENT_EXTENSION_FAILURE.
  - — [OpenSSH release notes](https://www.openssh.org/releasenotes.html)
- OpenSSH 10.4 (2026-07-06) fixed the reply to `query`. — [OpenSSH release notes](https://www.openssh.org/releasenotes.html)
- OpenSSH's `query` reply lists `session-bind@openssh.com`. — [ssh-agent.c](https://github.com/openssh/openssh-portable/blob/master/ssh-agent.c)

**Prior art**
- Bitwarden's desktop SSH agent implements "only a subset of this protocol, specifically the sign and list operations". It separates a native agent (socket/pipe and sign requests) from a key store (the keys of the active, unlocked account). — [Bitwarden contributing docs, via search snippet](https://contributing.bitwarden.com/architecture/deep-dives/ssh/agent). The page itself returned 404 when fetched directly, so this rests on the search snippet.

**Client transports that matter for compatibility (summary only)**
- Windows OpenSSH (the Windows component) uses the named pipe `\\.\pipe\openssh-ssh-agent`. — [asyncssh agent_win32.py](https://sources.debian.org/src/python-asyncssh/2.21.0-1/asyncssh/agent_win32.py); [PuTTY wishlist](https://putty.cs.utah.edu/wishlist/win-pageant-openssh-interop.html)
- Pageant (PuTTY, WinSCP, many older Windows tools):
  - Legacy WM_COPYDATA protocol: clients call `FindWindow("Pageant","Pageant")`, write the request into a file mapping named `PageantRequest%08x` (thread id), then send WM_COPYDATA with `dwData = AGENT_COPYDATA_ID = 0x804e50ba`. — [PuTTY agent-client.c](https://sources.debian.org/src/putty/0.83-3/windows/agent-client.c); [asyncssh agent_win32.py](https://sources.debian.org/src/python-asyncssh/2.21.0-1/asyncssh/agent_win32.py)
  - Named pipe since PuTTY 0.75. The pipe name includes a cryptographic obfuscation so other users cannot squat on it. — [PuTTY wishlist: pageant-named-pipe](https://putty.cs.utah.edu/wishlist/pageant-named-pipe.html)
  - `pageant --openssh-config` writes an OpenSSH `IdentityAgent` directive so Windows OpenSSH can use Pageant's pipe. — [PuTTY 0.85 manual ch. 9](https://the.earth.li/~sgtatham/putty/latest/htmldoc/Chapter9.html)
- Git for Windows' bundled OpenSSH does not use Windows named pipes. — [PuTTY wishlist](https://putty.cs.utah.edu/wishlist/win-pageant-openssh-interop.html); [PuTTY manual ch. 9](https://the.earth.li/~sgtatham/putty/latest/htmldoc/Chapter9.html)

### Inferences

**Recommended message handling for a vault-backed agent**

| Message | Recommendation |
|---|---|
| REQUEST_IDENTITIES (11) | Support. List only keys the user marked for agent use. While the vault is locked, either return an empty list (as OpenSSH does when locked) or keep a cached public-key list and prompt to unlock on SIGN. |
| SIGN_REQUEST (13) | Support, including flags 0x02/0x04 for RSA. Return FAILURE for unknown flag bits. |
| ADD_IDENTITY (17) / ADD_ID_CONSTRAINED (25) | Refuse in v1 (FAILURE). Optional later: hold the key in memory only, as ssh-agent does, or offer "import into vault". If accepted, the agent must honour Lifetime/Confirm and fail on any unknown constraint. Accepting means `ssh-add` works against it, and OpenSSH 10.1+ `ssh-add` adds certificate expiry lifetimes automatically. |
| REMOVE_IDENTITY (18) / REMOVE_ALL (19) | FAILURE, or SUCCESS only for in-memory added keys. Never delete vault entries. |
| ADD/REMOVE_SMARTCARD_KEY (20, 21, 26) | Always refuse. Loading PKCS#11 providers was the root of CVE-2023-38408. |
| LOCK (22) / UNLOCK (23) | Either refuse, or map LOCK to "lock vault agent". If implemented, it must keep handling `session-bind` while locked (see the OpenSSH 10.5 fix in section 2). |
| EXTENSION (27) | Support `query` and `session-bind@openssh.com`. Return empty FAILURE for unknown types. |

**Other inferences**
- Unknown message types should get FAILURE rather than a dropped connection.
- Cap message length at 256 KiB, as OpenSSH does. SSHSIG and userauth payloads are small.
- dartssh2's `SSHKeyPairAgent` (section 5) already parses REQUEST_IDENTITIES and SIGN_REQUEST. It is a useful reference, but it falls back to SHA-1 `ssh-rsa` when no flags are set, which matches the protocol default.

### Gaps
- I did not fetch the RFC 9987 sections on agent forwarding channel messages in detail. They are not needed by a local-only agent.
- No authoritative statement on the maximum WM_COPYDATA Pageant message size. 8192 bytes is commonly cited in PuTTY source (from memory, not verified this session).

## 2. OpenSSH extensions (session-bind, restrict-destination, query), forwarding detection, learning the destination host, and 2022-2026 OpenSSH changes

### Takeaway
After key exchange, OpenSSH's `ssh` sends `session-bind@openssh.com` to the agent. It carries the server host key, the session identifier and the server's signature over that identifier, plus an `is_forwarding` flag. An agent can verify this and learn which host (by host key) a sign request is for, and whether the request arrived through a forwarded agent. That is exactly what per-host approval prompts and "deny forwarded use" policies need.

The hostname itself is not sent, only the host key. Mapping a key to a name would need `known_hosts` lookup or user labelling.

### Cited Findings

**session-bind@openssh.com**
- Wire format: `byte 27; string "session-bind@openssh.com"; string hostkey; string session identifier; string signature; bool is_forwarding`. — [PROTOCOL.agent](https://github.com/openssh/openssh-portable/blob/master/PROTOCOL.agent)
- The fields:
  - `session identifier` is the exchange hash H from the initial key exchange (RFC 4253 §7.2).
  - `signature` is the server's signature over it from the final KEX reply.
  - The agent verifies the signature, rejects a duplicate session identifier, rejects rebinding a connection already bound for authentication, and records the binding for the life of the connection.
  - — [PROTOCOL.agent](https://github.com/openssh/openssh-portable/blob/master/PROTOCOL.agent)
- OpenSSH limits: at most 16 bindings per connection (`AGENT_MAX_SESSION_IDS`), session id at most 128 bytes (`AGENT_MAX_SID_LEN`), user names in sign requests at most 256 bytes. — [ssh-agent.c](https://github.com/openssh/openssh-portable/blob/master/ssh-agent.c)
- In ssh-agent.c, forwarding is tracked per binding with a `forwarded` flag on each `hostkey_sid` entry. — [ssh-agent.c](https://github.com/openssh/openssh-portable/blob/master/ssh-agent.c)

**How ssh-agent checks a signature request against the bindings**
- For a key with destination constraints, `parse_userauth_request()` must succeed. It requires:
  - a non-empty session id;
  - message type `SSH2_MSG_USERAUTH_REQUEST` (50);
  - service `"ssh-connection"` and `sig_follows = 1`;
  - the embedded key equal to the signing key, with an algorithm matching its type;
  - method `"publickey"` or `"publickey-hostbound-v00@openssh.com"`, and only the latter carries a host key;
  - no trailing bytes.
  - — [ssh-agent.c](https://github.com/openssh/openssh-portable/blob/master/ssh-agent.c)
- With no session binding on the connection, a request for a constrained key is refused.
- The session id in the signed data must equal the most recent binding.
- If more than one hop is bound, the host key in the signed data must equal the most recent bound host key.
- At the final hop, a binding marked forwarded is refused ("tried to sign on forwarding hop").
- — [ssh-agent.c](https://github.com/openssh/openssh-portable/blob/master/ssh-agent.c)
- When listing identities, a key bound only for forwarding is shown only if its constraints allow a further destination. — [ssh-agent.c](https://github.com/openssh/openssh-portable/blob/master/ssh-agent.c)
- ssh-agent's confirmation prompt is `"Allow use of key %s?\nKey fingerprint %s.%s%s"`. For constrained keys it appends `public key authentication request for user "%s" to listed host`. An `XXX` comment notes that forwarding and destination host names are not yet shown in the askpass UI. — [ssh-agent.c](https://github.com/openssh/openssh-portable/blob/master/ssh-agent.c)

**restrict-destination-v00@openssh.com**
- A key constraint: `byte 0xff; string "restrict-destination-v00@openssh.com"; constraint[]`.
- Each constraint holds `from_username` (must be empty), `from_hostname`, reserved, `keyspec[] from_hostkeys`, `to_username`, `to_hostname`, reserved, `keyspec[] to_hostkeys`, reserved. A keyspec is `string keyblob; bool is_ca`.
- An empty `from_*` means the first hop from the agent's own host.
- — [PROTOCOL.agent](https://github.com/openssh/openssh-portable/blob/master/PROTOCOL.agent)
- `associated-certs-v00@openssh.com` attaches certificates to keys loaded from PKCS#11. It is valid only with ADD_SMARTCARD_KEY_CONSTRAINED and was added in OpenSSH 9.6. — [PROTOCOL.agent](https://github.com/openssh/openssh-portable/blob/master/PROTOCOL.agent); [release notes](https://www.openssh.org/releasenotes.html)

**Recent OpenSSH releases relevant to agents** (all from the [OpenSSH release notes](https://www.openssh.org/releasenotes.html))
- **9.0 (2022-04-08)**: `sntrup761x25519-sha512@openssh.com` hybrid PQ KEX becomes the default.
- **9.1 (2022-10-04)**: `ssh-keygen -Y sign -U` signs with a key held in an agent.
- **9.3p2 (2023-07-19)**: CVE-2023-38408. A forwarded agent could be abused for remote code execution through PKCS#11 module loading. ssh-agent now refuses remote requests to load PKCS#11 modules unless `-Oallow-remote-pkcs11` is given.
- **9.4 (2023-08-10)**: the bcrypt KDF work factor for new key files rises by 50%. PKCS#11 modules must be given by full path.
- **9.5 (2023-10-04)**: `ssh-keygen` generates Ed25519 keys by default.
- **9.6 (2023-12-18)**: fixes where destination constraints applied only to the first key returned by a PKCS#11 token. ssh-agent refuses signing with destination-constrained keys if a previous session-bind failed. Ed25519 PEM PKCS#8 keys can be read.
- **9.7 (2024-03-11)**: DSA becomes compile-time optional.
- **9.8 (2024-07-01)**: DSA is disabled at compile time.
- **9.9 (2024-09-19)**: DSA disabled by default. `mlkem768x25519-sha256` KEX added. ssh-agent keeps private keys out of core dumps for most of their lifetime.
- **10.0 (2025-04-09)**: **DSA support removed**. `mlkem768x25519-sha256` is the default KEX. ssh-agent deletes all keys on SIGUSR1. Portable builds support systemd socket activation. For `ssh-keygen -Y` with RSA, the signature algorithm is chosen from the requested hash.
- **10.1 (2025-10-06)**:
  - **agent listener sockets move from /tmp to under `~/.ssh/agent`**; new `-U`/`-u`/`-uu`/`-T` flags (`-T` restores /tmp);
  - `ssh-add` removes certificates shortly after expiry (5 minute grace; `-N` disables this);
  - XMSS removed;
  - ed25519 keys on PKCS#11 tokens supported;
  - ssh warns about non-PQ key agreement (WarnWeakCrypto).
- **10.2 (2025-10-10)**: fixes CA signing when the CA key is held in ssh-agent.
- **10.3 (2026-04-02)**:
  - IANA agent-forwarding codepoints;
  - `query` extension and `ssh-add -Q`;
  - SSH_AGENT_EXTENSION_FAILURE replies;
  - **ssh no longer tries to match certificates held in an agent to private keys**;
  - SSH_AUTH_SOCK paths are escaped in setenv output;
  - webauthn signature fixes;
  - ssh-keygen can write Ed25519 keys as PKCS#8.
- **10.4 (2026-07-06)**: experimental composite ML-DSA-44 + Ed25519 signatures (`ssh-keygen -t mldsa44-ed25519`, off by default). `query` reply fixed. Ed25519 verification adds malleability and public key validity checks.
- **10.5 (2026-08-11)**: **security fix: "an interaction between agent locking and the session-bind@openssh.com extension"**. A locked agent refused session-bind, so operations meant to be local-only (adding PKCS#11 tokens, using destination-restricted keys) could be performed remotely. Portable builds now require libcrypto ECC including NIST P-521.
- **10.6 (2026-10-06)**:
  - ssh-agent `-A` for socket directories (`user:` and `shared:` styles); sshd `AgentSocketPath`, defaulting to `user:.ssh/agent`;
  - **`ssh-mldsa44-ed25519` is enabled as a hybrid signature algorithm with no `@openssh.com` suffix**; keys from the experimental 10.4 support must be regenerated;
  - default bcrypt KDF rounds for new private keys go from 24 to 32, with a maximum of 1M rounds when reading or writing;
  - the no-libcrypto Ed25519 fallback moves from SUPERCOP to libsodium.
- **10.6p2 (2026-11-05)**: `ssh-mldsa44-ed25519` allowed as a CA signature algorithm. Agent socket creation fixed on platforms without openat(2).

### Inferences
- **Learning the destination for a prompt.** When a session-bind is present, the agent can show the server host key fingerprint, and the user name from the userauth request (`string user` in the signed data). It can also look up hostnames by matching the host key against the user's `~/.ssh/known_hosts`.
  - Hashed known_hosts entries (HashKnownHosts) can only be matched by testing candidate names, not reversed.
  - Without a session-bind (older clients, PuTTY, Go/Rust clients), the agent sees only the signed data. That includes the session id and user name, but no verifiable host.
- **Forwarding detection.** `is_forwarding = true` on a binding means the connection came through a forwarded agent channel opened by an OpenSSH client. A vault agent can refuse or require explicit approval for those. The binding chain also shows the hop path.
  - A connection with no bindings may be local, from a non-OpenSSH client, or from a forwarded agent whose intermediate `ssh` is old. "No binding" should therefore be treated as "unknown", not "local".
- **Which client sends session-bind.** I believe OpenSSH `ssh` (8.9+) sends session-bind to every agent it uses for authentication and ignores a FAILURE reply (from memory; not verified this session). Implementing session-bind is therefore optional for compatibility, but it is the only standard way to learn the host.
- **PQ KEX.** Hybrid PQ KEX (sntrup761, ML-KEM) does not change the agent protocol. It changes only the session id length (the exchange hash: 32 bytes for SHA-256 KEX, 64 for SHA-512). Accept session ids up to 128 bytes, as OpenSSH does.
- **Verifying the session-bind signature.** The agent must be able to *verify* host key signature types. That includes `ssh-ed25519`, `ecdsa-sha2-*`, `rsa-sha2-256/512`, and from 10.6, possibly `ssh-mldsa44-ed25519` host keys if a server uses them. If the agent cannot verify a host key type, it should treat the binding as unverified rather than failing the connection.
- **Lessons from the OpenSSH 10.5 fix.** If the agent implements LOCK, it must still accept session-bind while locked. Otherwise a later sign on that connection looks unbound or local.
- **Socket location.** The `~/.ssh/agent` move (10.1) and the `-A` styles (10.6) concern where *OpenSSH's* agent listens. A third-party agent is found through `SSH_AUTH_SOCK` or `IdentityAgent`, so this mainly affects documentation: users must point `IdentityAgent` at Kee Vault's socket.

### Gaps
- The 8.9 release notes (when session-bind, restrict-destination and `publickey-hostbound-v00@openssh.com` were introduced, February 2022 from memory) were truncated in my fetch, so the exact version and date are not verified here.
- Whether `ssh` treats a FAILURE reply to session-bind as harmless for unconstrained keys was not verified from sshconnect2.c.
- No source found on whether PuTTY or other non-OpenSSH clients (Go `x/crypto/ssh/agent`, russh, dartssh2) send session-bind.

## 3. Key and signature types to support

### Takeaway
Support `ssh-ed25519`, `ecdsa-sha2-nistp256/384/521` and RSA (`ssh-rsa` keys signing as `rsa-sha2-256` or `rsa-sha2-512` when flagged, SHA-1 `ssh-rsa` only when no flag is set), plus their `-cert-v01@openssh.com` certificate forms. That covers practically every client.

- **DSA is dead.** OpenSSH removed it in 10.0 (April 2025).
- **FIDO `sk-*` keys cannot be signed in software.** The private key lives in the authenticator. The file holds only a key handle, so the agent would have to drive a FIDO token through libfido2, as OpenSSH does via a helper.
- **PQ.** `ssh-mldsa44-ed25519` (composite ML-DSA-44 + Ed25519) landed in OpenSSH 10.4 (experimental) and was enabled by default-name in 10.6. It is optional and very new.

### Cited Findings

**RSA**
- `SSH_AGENT_RSA_SHA2_256/512` apply only to `ssh-rsa` keys. — [RFC 9987](https://www.rfc-editor.org/rfc/rfc9987.html)
- SSHSIG forbids SHA-1 `ssh-rsa` signatures and requires `rsa-sha2-256` or `rsa-sha2-512`. — [PROTOCOL.sshsig](https://github.com/openssh/openssh-portable/blob/master/PROTOCOL.sshsig)
- OpenSSH's key implementations still include `rsa`, `rsa-cert`, `rsa-sha2-256(-cert)` and `rsa-sha2-512(-cert)`. — [sshkey.c](https://github.com/openssh/openssh-portable/blob/master/sshkey.c)
- `ssh-keygen` documents rsa-sha2-512 as the default RSA signature scheme (9.9). RequiredRSASize was added in 9.1. — [release notes](https://www.openssh.org/releasenotes.html)

**Key types OpenSSH implements**
- OpenSSH's `keyimpls` table lists: ed25519(-cert), ed25519-sk(-cert), mldsa44-ed25519(-cert) under `USE_MLDSA`, ecdsa-nistp256/384/521(-cert), ecdsa-sk(-cert), ecdsa-sk-webauthn(-cert), and rsa variants. **No DSA or XMSS.** — [sshkey.c](https://github.com/openssh/openssh-portable/blob/master/sshkey.c)

**DSA**
- DSA was removed in OpenSSH 10.0 (2025-04-09), after being disabled at compile time in 9.8/9.9. — [release notes](https://www.openssh.org/releasenotes.html)

**Ed448**
- PuTTY supports Ed448 and lists it in Pageant's key types. — [PuTTY ppk appendix](https://the.earth.li/~sgtatham/putty/0.83/htmldoc/AppendixC.html); [PuTTY ch. 9](https://the.earth.li/~sgtatham/putty/latest/htmldoc/Chapter9.html)
- OpenSSH's keyimpls table has no ed448. — [sshkey.c](https://github.com/openssh/openssh-portable/blob/master/sshkey.c)

**Certificates in the agent**
- In OpenSSH's private serialization (used for both ADD_IDENTITY and the key file), a certificate key is written as `string "<type>-cert-v01@openssh.com"`, `string certificate blob`, then the type's private fields. — [sshkey.c](https://github.com/openssh/openssh-portable/blob/master/sshkey.c)
- RSA writes `n, e` only when not a certificate, then always `d, iqmp, p, q`. — [ssh-rsa.c](https://github.com/openssh/openssh-portable/blob/master/ssh-rsa.c)
- ECDSA writes the public part only when not a certificate, then `mpint priv`. — [ssh-ecdsa.c](https://github.com/openssh/openssh-portable/blob/master/ssh-ecdsa.c)
- Ed25519 writes `string pk (32)`, `string sk (64)` in both cases. — [ssh-ed25519.c](https://github.com/openssh/openssh-portable/blob/master/ssh-ed25519.c)
- On deserialization, the embedded certificate's key must match the private body. — [sshkey.c](https://github.com/openssh/openssh-portable/blob/master/sshkey.c)
- OpenSSH 10.3: "don't try to match certificates held in an agent to private keys". The client no longer pairs an agent-held certificate with an on-disk private key, so the agent must hold both the certificate and its private key. — [release notes](https://www.openssh.org/releasenotes.html)
- OpenSSH 10.1: `ssh-add` removes certificates shortly after expiry. — [release notes](https://www.openssh.org/releasenotes.html)

**FIDO / security-key types**
- Private key fields:
  - `sk-ecdsa-sha2-nistp256@openssh.com`: curve, Q, application, then flags, key handle, reserved.
  - `sk-ssh-ed25519@openssh.com`: public key, application, flags, key handle, reserved.
  - The hardware derives the real private key from the key handle and a per-device secret, so the handle must be supplied to the device for every signature.
  - — [PROTOCOL.u2f](https://github.com/openssh/openssh-portable/blob/master/PROTOCOL.u2f)
- Signing: the authenticator signs `SHA256(application) || flags || counter || extensions || SHA256(message)`. The SSH signature appends flags and counter. — [PROTOCOL.u2f](https://github.com/openssh/openssh-portable/blob/master/PROTOCOL.u2f)
- OpenSSH's agent signs sk keys through a middleware library run in a separate helper process. Keys are added with ADD_ID_CONSTRAINED and an `sk-provider@openssh.com` constraint naming the middleware path. — [PROTOCOL.u2f](https://github.com/openssh/openssh-portable/blob/master/PROTOCOL.u2f)
- Serialization of the private fields is `cstring application`, `u8 flags`, `string key handle`, `string reserved`. — [sshkey.c](https://github.com/openssh/openssh-portable/blob/master/sshkey.c); [ssh-ed25519-sk.c](https://github.com/openssh/openssh-portable/blob/master/ssh-ed25519-sk.c)
- `webauthn-sk-ecdsa-sha2-nistp256@openssh.com` is a signature variant that adds origin, clientData and extensions. — [PROTOCOL.u2f](https://github.com/openssh/openssh-portable/blob/master/PROTOCOL.u2f)
- ssh-agent requires unconstrained FIDO keys whose application does not start with `ssh:` to sign only userauth or SSHSIG data ("web-origin key attempting to sign non-SSH message"). — [ssh-agent.c](https://github.com/openssh/openssh-portable/blob/master/ssh-agent.c)
- The Rust `ssh-key` crate supports sk keys for decode, encode, certificates and verification only, not signing. — [docs.rs ssh-key](https://docs.rs/crate/ssh-key/latest)

**Post-quantum**
- `ssh-mldsa-eddsa.c` (OpenBSD rev 1.7, 2026/10/01, Damien Miller) implements `ssh-mldsa44-ed25519` per **draft-miller-sshm-mldsa44-ed25519-composite-sigs-00**, using the draft-ietf-lamps-pq-composite-sigs-18 construction:
  - prefix `"CompositeAlgorithmSignatures2025"`, label `"COMPSIG-MLDSA44-Ed25519-SHA512"`;
  - compiled only `#ifdef USE_MLDSA`;
  - private key serialized as `string pk`, `string sk` with fixed sizes.
  - — [ssh-mldsa-eddsa.c](https://github.com/openssh/openssh-portable/blob/master/ssh-mldsa-eddsa.c)
- The repository also contains `libcrux-mlkem-mldsa.c`. — [openssh-portable tree](https://github.com/openssh/openssh-portable)
- History: experimental in 10.4 (2026-07-06), renamed without `@openssh.com` and enabled in 10.6 (2026-10-06), allowed as a CA algorithm in 10.6p2. — [release notes](https://www.openssh.org/releasenotes.html)

### Inferences

**Signature encodings the agent must produce** (from RFCs, not re-fetched this session)
- Ed25519 (RFC 8709): `string "ssh-ed25519"`, `string sig(64)`. Pure Ed25519 over the raw `data`.
- ECDSA (RFC 5656): `string "ecdsa-sha2-nistpXXX"`, `string (mpint r || mpint s)`. Hash by curve: SHA-256 for P-256, SHA-384 for P-384, SHA-512 for P-521. dartssh2's code uses exactly this curve-to-hash mapping.
- RSA (RFC 8332 / 4253): `string "rsa-sha2-512" | "rsa-sha2-256" | "ssh-rsa"`, `string s`. RSASSA-PKCS1-v1_5 with the matching hash, and s left-padded to the modulus length.
- For a `*-cert-v01` key, the signature algorithm name is the plain one (e.g. `rsa-sha2-512`, `ssh-ed25519`). The flags still select the RSA hash.

**What to do with other key types**
- **`sk-*` keys stored in the vault** are only a key handle and public data. A software agent can list them, but signing requires talking CTAP2 to the user's authenticator (libfido2 or OS WebAuthn APIs) and touching the token. That makes it effectively a separate hardware-key feature.
  - Recommendation: store them as attachments for `ssh-add` use. Optionally list them, but return FAILURE on SIGN, or simply do not offer them.
  - Passing through to a hardware key is technically possible (OpenSSH's ssh-agent does it through `ssh-sk-helper`/middleware), but needs libfido2 FFI on every desktop OS and PIN/touch UI. It is out of scope for v1.
- **`ssh-dss`**: parse for import diagnostics if desired, but do not sign. Current OpenSSH clients cannot use DSA at all.
- **`ssh-mldsa44-ed25519`**: no Dart ML-DSA implementation was found. Support would need FFI (libcrux, liboqs, or OpenSSL 3.5+ which has ML-DSA; the OpenSSL fact is from memory). It is low priority given it is weeks old and opt-in, but the private-key parser should recognise and skip the type gracefully.
- **Ed448**: rare. It is PuTTY-only and OpenSSH does not support it. Optional.

### Gaps
- I did not verify which RSA hash `ssh` requests by default when the server advertises `server-sig-algs`. It is expected to be rsa-sha2-512 first (from memory).
- The exact byte sizes for ML-DSA-44+Ed25519 public, secret and signature (`MLDSA44_ED25519_*_SZ`) were not extracted.

## 4. Private key file formats to parse

### Takeaway
The priority order:
1. **OpenSSH `openssh-key-v1`**, which `ssh-keygen` has written by default since OpenSSH 7.8 (from memory). It is unencrypted or bcrypt_pbkdf + aes256-ctr. Also handle the AEAD ciphers `aes256-gcm@openssh.com` and `chacha20-poly1305@openssh.com`, whose tag sits *after* the encrypted string.
2. **PuTTY PPK v3** (Argon2) and **PPK v2** (SHA-1 derived key, HMAC-SHA-1).
3. **PEM PKCS#1 RSA, SEC1 EC and PKCS#8**, including legacy OpenSSL `DEK-Info` encryption and encrypted PKCS#8 (PBES2).

The ssh.com/SECSH format (`---- BEGIN SSH2 ENCRYPTED PRIVATE KEY ----`) is rare and can be deferred.

### Cited Findings

**openssh-key-v1**
- Layout:
  1. `"openssh-key-v1\0"`
  2. `string ciphername`, `string kdfname`, `string kdfoptions`
  3. `uint32 N`, then N `string` public keys
  4. `string encrypted section`
- After decryption the section holds `uint32 checkint`, `uint32 checkint` (equal if the passphrase is right), then for each key the private key in agent encoding plus `string comment`, then padding bytes 1,2,3,... to the cipher block size.
- Unencrypted keys use cipher and KDF `none` with empty KDF options. For `bcrypt`, kdfoptions is `string salt, uint32 rounds`.
- — [PROTOCOL.key](https://github.com/openssh/openssh-portable/blob/master/PROTOCOL.key)
- Cipher and KDF details (sshkey.c):
  - `DEFAULT_CIPHERNAME = "aes256-ctr"`, `DEFAULT_ROUNDS = 32` (was 24 before 10.6), `MAX_KDF_ROUNDS = 1<<20` (larger is rejected as invalid format), 16-byte salt.
  - `bcrypt_pbkdf(passphrase, salt, rounds)` outputs `keylen + ivlen` bytes: the first keylen are the key, the rest the IV.
  - For AEAD ciphers the **authentication tag (`authlen` bytes) is appended after the length-prefixed encrypted string**, outside it. A MAC failure is reported as a wrong passphrase.
  - — [sshkey.c](https://github.com/openssh/openssh-portable/blob/master/sshkey.c); [release notes 10.6](https://www.openssh.org/releasenotes.html)
- The Rust `ssh-key` crate (0.6.7) supports only bcrypt-pbkdf + aes256-ctr for encrypted OpenSSH keys. — [docs.rs ssh-key](https://docs.rs/crate/ssh-key/latest)

**PEM / PKCS#8 changes in OpenSSH**
- OpenSSH reads Ed25519 PEM PKCS#8 since 9.6. `ssh-keygen` can write Ed25519 PKCS#8 since 10.3. — [release notes](https://www.openssh.org/releasenotes.html)
- 10.4 fixed a NULL dereference for PEM-format private keys with no adjacent `.pub`. — [release notes](https://www.openssh.org/releasenotes.html)

**PuTTY PPK v3** (current; v2 was used by PuTTY 0.52 to 0.74 inclusive) — [PuTTY manual appendix C](https://the.earth.li/~sgtatham/putty/0.83/htmldoc/AppendixC.html)
- Header lines, in order:
  - `PuTTY-User-Key-File-3: <alg>`
  - `Encryption: aes256-cbc|none`
  - `Comment:`
  - `Public-Lines: n` and the base64 public blob
  - if encrypted: `Key-Derivation: Argon2d|Argon2i|Argon2id`, `Argon2-Memory` (KiB), `Argon2-Passes`, `Argon2-Parallelism`, `Argon2-Salt` (hex)
  - `Private-Lines: n` and the base64 private blob
  - `Private-MAC: <64 hex>`
- Argon2 takes the passphrase with an empty secret and empty associated data, and outputs 80 bytes: AES-256 key (32), CBC IV (16), HMAC key (32).
- The MAC is HMAC-SHA-256 over the SSH strings `alg`, `encryption`, `comment`, `public blob` and `private plaintext including padding`.
- Random padding brings the private blob to a multiple of 16. For `none`, the keys are zero-length and the MAC is still computed.

**PPK v2 differences** — [PuTTY manual appendix C](https://the.earth.li/~sgtatham/putty/0.83/htmldoc/AppendixC.html)
- The key is the first 32 bytes of `SHA1(uint32 0 || pass) || SHA1(uint32 1 || pass)`.
- The IV is all zeroes.
- The MAC key is `SHA1("putty-private-key-file-mac-key" || pass)` and the MAC is HMAC-SHA-1 (40 hex digits).

**PPK private blobs** (the public blob supplies the public values) — [PuTTY manual appendix C](https://the.earth.li/~sgtatham/putty/0.83/htmldoc/AppendixC.html)
- RSA: `mpint d, p, q, iqmp`
- DSA: `mpint x`
- ECDSA: `mpint` private exponent
- Ed25519/Ed448: `mpint` private exponent (an mpint, unlike OpenSSH's 64-byte string)

**dartssh2's existing parsers**
- It has parsers for OpenSSH keys, PKCS#1 RSA, SEC1 EC and PEM `DEK-Info` legacy encryption (`lib/src/key_pair/openssh_key_pair.dart`, `pkcs1_rsa_key_pair.dart`, `sec1_ec_key_pair.dart`, `pem_dek_info.dart`). — [dartssh2 repo](https://github.com/vicajilau/dartssh2)
- Its cipher table includes aes128/192/256-ctr and -cbc, aes128/256-gcm@openssh.com and chacha20-poly1305@openssh.com. — [ssh_cipher_type.dart](https://github.com/vicajilau/dartssh2/blob/main/lib/src/algorithm/ssh_cipher_type.dart)
- The pub.dev page lists OpenSSH RSA/ECDSA/Ed25519 decode and decrypt, PEM RSA decode, decrypt and encode, and encrypted output written with bcrypt_pbkdf. — [pub.dev dartssh2](https://pub.dev/packages/dartssh2)

### Inferences
- **dartssh2 and AEAD keys.** dartssh2's `OpenSSHKeyPairs.decode` reads the encrypted section with `readString()` and never reads the trailing `authlen` tag. `_decryptPrivateKeyBlob` calls `processAll(blob)` without a tag. So **AEAD-encrypted (`aes256-gcm`, `chacha20-poly1305`) OpenSSH key files are probably not decrypted correctly or not authenticated** by dartssh2. This is from code reading, not testing. It also has no PPK, PKCS#8 or SECSH support.
- **Which formats are common in practice.**
  - Most current keys are openssh-key-v1 Ed25519 or RSA with aes256-ctr, because that is ssh-keygen's default.
  - PPK v2/v3 is common among Windows/PuTTY/WinSCP users.
  - PEM PKCS#1 RSA (`BEGIN RSA PRIVATE KEY`) still appears for old keys and keys exported by cloud consoles (e.g. AWS EC2 key pairs, from memory).
  - PKCS#8 (`BEGIN PRIVATE KEY` / `BEGIN ENCRYPTED PRIVATE KEY`) appears from OpenSSL-based tools.
  - AEAD-encrypted OpenSSH keys need `ssh-keygen -Z` and are uncommon.
- **What to store in the vault.** Keep the original file bytes as an attachment, so it is portable to KeePassXC/KeeAgent users. Decode a parsed, decrypted representation only in memory when unlocked. The prior-art research file covers KeeAgent and KeePassXC conventions.
- **PPK v3 and Argon2 type support.** PPK v3 can name Argon2d, Argon2i or Argon2id; PuTTY's default is Argon2id (from memory). Kee Vault's existing native Argon2 FFI self-tests only type 0 (d) and type 2 (id) (`lib/kdf/argon2_self_test.dart`). Argon2i (type 1) should work if the underlying reference library is used, but it is untested in this codebase.
- **Hardening.** Bound PPK Argon2 memory and passes, and OpenSSH bcrypt rounds (1M max like OpenSSH), to avoid hostile files causing denial of service.
- **Ed25519 secret encoding.** For OpenSSH Ed25519 the 64-byte `sk` is seed(32)||pk(32). Signing libraries usually want the 32-byte seed. Check that the trailing 32 bytes equal the public key.

### Gaps
- I did not fetch documentation of the ssh.com/SECSH private key format, or evidence of how common it is today (believed rare; from memory).
- The exact PuTTY version introducing PPK v3 is not stated on the page. It is presumably 0.75, given v2 ran to 0.74, but that is inferred.
- Encrypted PKCS#8 (PBES2 / scrypt) support in Dart libraries was not checked. PointyCastle has PBKDF2 and AES-CBC primitives (from memory), but no ready PKCS#8 decrypter was confirmed.

## 5. Dart, FFI and Rust libraries: maturity, constant-time behaviour, performance

### Takeaway
There is **no Dart SSH agent server package on pub.dev**. The closest reusable code is **dartssh2** (MIT, actively maintained, v4.3.0). It has:
- the SSH wire reader and writer;
- openssh-key-v1, PEM and DEK-Info parsing;
- a pure-Dart port of OpenBSD `bcrypt_pbkdf`;
- a minimal `SSHKeyPairAgent` (REQUEST_IDENTITIES and SIGN_REQUEST, for agent forwarding).

Its crypto comes from **PointyCastle** (RSA, ECDSA) and **pinenacl** (Ed25519, a TweetNaCl port with no audit). PointyCastle RSA uses CRT `BigInt.modPow` with no blinding, and its EC arithmetic is BigInt-based. Neither is designed to be constant-time.

`package:cryptography` lacks pure-Dart ECDSA and RSA, so it is unusable for those on Linux and Windows.

A **native core** is the robust alternative, through flutter_rust_bridge or FFI: Rust `ssh-key` 0.6.x with `ssh-agent-lib` 0.6.0, or libsodium/OpenSSL. It trades build complexity for better crypto hygiene.

### Cited Findings

**dartssh2**
- 4.3.0, MIT, verified publisher victorcarreras.dev. 148 likes, 160 pub points, about 120k downloads. Dependencies: `pointycastle ^4.0.0`, `pinenacl ^0.6.0`, `asn1lib`, `ffi`. — [pub.dev dartssh2](https://pub.dev/packages/dartssh2)
- Repository `vicajilau/dartssh2` (moved from TerminalStudio), last push 2026-12-04, 263 stars. — [GitHub API / repo](https://github.com/vicajilau/dartssh2)
- `lib/src/ssh_agent.dart` defines `SSHAgentHandler` and `SSHKeyPairAgent`:
  - it handles only `requestIdentities` and `signRequest`, and everything else gets `_failure()`;
  - RSA flags map 0x04 to rsa-sha2-512, 0x02 to rsa-sha2-256, otherwise SHA-1;
  - RSA signing uses PointyCastle `RSASigner` with DigestInfo OIDs.
  - — [ssh_agent.dart](https://github.com/vicajilau/dartssh2/blob/main/lib/src/ssh_agent.dart)
- `lib/src/utils/bcrypt.dart` (1369 lines) is "a 1:1 port from the OpenBSD blowfish.c and bcrypt_pbkdf.c" and keeps the original BSD/ISC-style licences. — [bcrypt.dart](https://github.com/vicajilau/dartssh2/blob/main/lib/src/utils/bcrypt.dart)
- ECDSA signing in `OpenSSHEcdsaKeyPair.sign` uses PointyCastle `ECDSASigner(hash)` with a `FortunaRandom` seeded from 32 random bytes. That is random k, not RFC 6979. — [openssh_key_pair.dart](https://github.com/vicajilau/dartssh2/blob/main/lib/src/key_pair/openssh_key_pair.dart)
- Ed25519 uses `pinenacl` `SigningKey.fromValidBytes`. — [openssh_key_pair.dart](https://github.com/vicajilau/dartssh2/blob/main/lib/src/key_pair/openssh_key_pair.dart)

**PointyCastle (pc-dart)**
- `RSAEngine` does private operations with CRT: `input.remainder(p).modPow(_dP, p)` and the same for q, then `_qInv`. Grepping `rsa.dart` found no blinding code. — [pc-dart rsa.dart](https://github.com/bcgit/pc-dart/blob/master/lib/asymmetric/rsa.dart)
- `ECDSASigner([digest, kMac])` uses RFC 6979 deterministic k when a `kMac` (HMAC with the same digest) is supplied. — [pc-dart ecdsa_signer.dart](https://github.com/bcgit/pc-dart/blob/master/lib/signers/ecdsa_signer.dart)
- Kee Vault 2 already depends on `pointycastle: ^4.0.0`. — `/home/luckyrat/dev/flutter/keevault2/pubspec.yaml`
- IETF RSA implementation guidance says private-key modular exponentiation "MUST be constant time with regards to the exponent in all uses of the private key". — [draft-kario-rsa-guidance-02](https://datatracker.ietf.org/doc/html/draft-kario-rsa-guidance-02)

**pinenacl**
- 0.6.0, published about 2 years ago, MIT, about 264k downloads.
- A pure-Dart port of TweetNaCl: Ed25519, X25519, SHA-256/512, HMAC.
- Its own TODO list still has unchecked items "refactor, rewrite source code for security auditing" and "refactor for working in 32-bit systems and browser (js)". It makes no constant-time claims.
- — [pub.dev pinenacl](https://pub.dev/packages/pinenacl)

**package:cryptography**
- 2.9.0 (about 12 months old), Apache-2.0, about 1.61M downloads.
- **ECDSA P-256/384/521, RSA-PSS and RSASSA-PKCS1-v1_5 have no pure-Dart implementations**; they need platform or browser support.
- `cryptography_flutter` delegates to Android, iOS and macOS OS APIs, so not Windows or Linux.
- — [pub.dev cryptography](https://pub.dev/packages/cryptography)

**Rust: ssh-agent-lib**
- 0.6.0 (2026-05-21), Apache-2.0 OR MIT, a fork of sekey/ssh-agent.rs. Maintainers: wiktor-k, Xanewok, hko-s, dvzrv.
- Implements the agent protocol types per the IETF draft. An agent implements a `Session` trait (`request_identities`, `sign`) and serves it with `listen`.
- Supports Unix sockets and **Windows named pipes** (`NamedPipeListener`). Depends on `ssh-key ^0.6`, with optional `tokio`.
- — [docs.rs ssh-agent-lib](https://docs.rs/crate/ssh-agent-lib/latest)
- The unofficial Bitwarden CLI `bwx-cli` implements `ssh_agent_lib`'s `Agent`/`Session` traits, which shows the crate in real use. — [bwx-cli ssh_agent.rs](https://docs.rs/crate/bwx-cli/2.3.1/source/src/bin/bwx-agent/ssh_agent.rs)

**Rust: ssh-key**
- Stable 0.6.7 (2024-10-15). Prerelease 0.7.0-rc.13 is dated 2026-12-04.
- OpenSSH private key encode and decode, with encryption **only bcrypt-pbkdf + aes256-ctr**.
- Signing for Ed25519, ECDSA P-256/384/521, RSA and DSA. FIDO keys are verify-only.
- OpenSSH certificates (including CA builder). SSHSIG encode and decode. Zeroize support. Constant-time Base64 and PEM.
- — [docs.rs ssh-key](https://docs.rs/crate/ssh-key/latest)

**Rust: russh-keys**
- The last listed version is 0.50.0-beta.7 (Jan 2025). Newer `russh` (e.g. 0.59) has a `keys` module using `ssh_key` directly. — [docs.rs russh-keys](https://docs.rs/russh-keys); [russh 0.59 source](https://docs.rs/crate/russh/0.59.0/source/src/keys/key.rs)
- deps.rs flags russh-keys 0.49.2 as having known vulnerabilities. — [deps.rs](https://deps.rs/crate/russh-keys/0.49.2)
- russh uses a fork, `internal-russh-forked-ssh-key` (0.6.x). — [docs.rs](https://docs.rs/crate/internal-russh-forked-ssh-key/latest/source)

**Other agent implementations**
- Go's `golang.org/x/crypto/ssh/agent` implements both client and server sides. — [search result, pkg.go.dev](https://pkg.go.dev/github.com/pleme-io/x-crypto/ssh/agent)
- No Dart agent *server* package was found on pub.dev. The old `dartssh` 1.x has an agent-forwarding mixin, but nothing indicates it can act as a server. — [web search results](https://pub.dev/packages/dartssh/install)

### Inferences
- **Option A: pure Dart, reusing or vendoring parts of dartssh2.**
  - It is the least build work and works on all three desktops plus (hypothetically) mobile.
  - Risks:
    1. RSA private operations are variable-time `BigInt.modPow` without blinding. The attacker would have to measure timing through the agent socket, which is local only, or via a forwarded agent across a network where the noise is large. Exploitability is low but non-zero, and it fails the IETF "MUST" guidance.
    2. ECDSA with random k from Fortuna is fine if the RNG is good. Prefer RFC 6979 (`ECDSASigner(digest, HMac(digest, ...))`) to remove the RNG dependency.
    3. pinenacl Ed25519 is unaudited, though Ed25519 signing is deterministic and the TweetNaCl algorithms are designed to be branch-free (from memory). Whether that survives in Dart's int and VM semantics is unverified.
    4. BigInt secrets cannot be zeroed in Dart (they are immutable heap objects), so RSA and ECDSA private scalars linger until GC.
  - Adding RSA blinding by hand in Dart is about 20 lines: multiply by r^e, exponentiate, multiply by r^-1. It reduces but does not remove timing leakage.
- **Option B: native core, Rust via flutter_rust_bridge or a C ABI.**
  - Use `ssh-agent-lib` for framing and listeners (including Windows pipes), and `ssh-key` for parsing, signing, certificates and SSHSIG.
  - Gains: zeroize, fixed-size secret buffers, and mature RustCrypto `ed25519-dalek` and `p256`/`p384`/`p521` (constant-time by design, from memory).
  - Caveats:
    1. ssh-key's encrypted-key support is aes256-ctr only, so AEAD keys and PPK still need extra code.
    2. RustCrypto's `rsa` crate had a timing advisory (RUSTSEC-2023-0071 "Marvin", from memory; the search surfaced a Rust RSA crate non-constant-time advisory but I did not fetch RUSTSEC). Check its status before relying on it.
    3. ssh-agent-lib's listener model (tokio) would own the socket. That conflicts with doing per-request approval UI in Flutter unless requests are bridged back to Dart.
    4. Kee Vault already ships native Argon2 via FFI, so adding a Rust or C library is precedented. A flutter_rust_bridge toolchain on Windows, macOS universal and Flatpak builds is a significant addition.
- **Option C: Dart protocol layer with native crypto primitives only.**
  - Keep the wire protocol, approval logic and session-bind checks in Dart (easy to test, close to the vault and UI). Call native code only for sign operations: libsodium `crypto_sign_ed25519_detached`, and for RSA/ECDSA either OpenSSL/BoringSSL or platform APIs (Windows CNG, macOS Security.framework).
  - Platform API coverage of Ed25519 and P-521 varies (unverified). A single bundled library is simpler.
  - This is likely the best fit for Kee Vault's architecture, where KPRPC is already in Dart with its own SRP and crypto.
- **Performance.** No benchmark of Dart BigInt RSA signing was found. One RSA-4096 CRT private operation is two 2048-bit modPows. On the Dart VM that is probably in the tens of milliseconds (estimate, unverified). That is fine for interactive SSH logins, which happen once per connection, but measure before deciding.

### Gaps
- No published constant-time analysis of PointyCastle, pinenacl, or Dart's `BigInt.modPow` was found.
- No Dart vs native RSA signing benchmark was found.
- The current status of RUSTSEC-2023-0071 for the `rsa` crate (0.9.x / 0.10 prerelease) was not verified this session.
- Whether ssh-agent-lib 0.6.0 implements `session-bind@openssh.com` or `query` parsing was not confirmed. Its docs page did not mention extensions.

## 6. Security considerations

### Takeaway
The agent socket is an unauthenticated capability, so the vault agent has to protect it:
- restrict the socket to the owner and check peer credentials;
- hold decrypted keys only while the vault is unlocked, in zeroable buffers;
- refuse anything that loads code (PKCS#11, FIDO middleware) or adds keys from remote callers;
- treat forwarded and unbound connections as higher risk;
- classify sign requests by parsing the data: SSH userauth (with session-bind verification), SSHSIG (with namespace, e.g. `git`), or other. Prompt or deny accordingly.

### Cited Findings

**RFC 9987 Security Considerations**
- There is no authentication or transport security in the protocol, so restrict the socket to the owner (file permissions, SO_PEERCRED). — [RFC 9987 §10](https://www.rfc-editor.org/rfc/rfc9987.html)
- "SSH implementations SHOULD NOT forward use of an agent by default". Agents SHOULD add controls over key visibility and use for forwarded connections. — [RFC 9987 §10](https://www.rfc-editor.org/rfc/rfc9987.html)
- Protect agent memory from other processes, use side-channel-resistant crypto, and restrict loading of token libraries. — [RFC 9987 §10](https://www.rfc-editor.org/rfc/rfc9987.html)
- Agents should resist brute force of the LOCK passphrase. — [RFC 9987 §10](https://www.rfc-editor.org/rfc/rfc9987.html)
- The Confirm constraint is defined as explicit user confirmation for each private key operation. — [RFC 9987 §5.2.7.2](https://www.rfc-editor.org/rfc/rfc9987.html)

**OpenSSH history**
- CVE-2023-38408 (9.3p2): remote code execution through a forwarded agent loading PKCS#11 libraries. ssh-agent now refuses remote PKCS#11 loads by default. — [release notes](https://www.openssh.org/releasenotes.html)
- 9.9: keeps private keys out of core dumps for most of their lifespan. — [release notes](https://www.openssh.org/releasenotes.html)
- 10.5: lock/session-bind interaction allowed local-only operations remotely. — [release notes](https://www.openssh.org/releasenotes.html)

**SSHSIG (git/file signing)**
- The blob is `"SSHSIG"`, `uint32 version (1)`, `string publickey`, `string namespace` (must not be empty), `string reserved`, `string hash_algorithm` (`sha256` or `sha512`), `string signature`. — [PROTOCOL.sshsig](https://github.com/openssh/openssh-portable/blob/master/PROTOCOL.sshsig)
- **The data actually signed**, and so sent to the agent as the SIGN_REQUEST `data`, is `"SSHSIG" (6 raw bytes) || string namespace || string reserved || string hash_algorithm || string H(message)`. — [PROTOCOL.sshsig](https://github.com/openssh/openssh-portable/blob/master/PROTOCOL.sshsig)
- The message is pre-hashed so remote agents and hardware tokens handle small inputs.
- RSA must use rsa-sha2-256 or rsa-sha2-512.
- Armour is `-----BEGIN SSH SIGNATURE-----`, base64 wrapped at 76 columns.
- — [PROTOCOL.sshsig](https://github.com/openssh/openssh-portable/blob/master/PROTOCOL.sshsig)
- OpenSSH's ssh-agent has `parse_sshsig_request`, which checks the `SSHSIG` magic and parses namespace, reserved, hash and H(msg) with no trailing bytes. It does **not** compare the namespace against any allowed list. — [ssh-agent.c](https://github.com/openssh/openssh-portable/blob/master/ssh-agent.c)
- `ssh-keygen -Y sign -U` (since 9.1) signs with a key held in the agent. — [release notes](https://www.openssh.org/releasenotes.html)

**Prior art for vault agents**
- Bitwarden's agent serves list and sign only, using keys of the active, unlocked account. — [Bitwarden contributing docs (search snippet)](https://contributing.bitwarden.com/architecture/deep-dives/ssh/agent); [Bitwarden help: SSH agent](https://bitwarden.com/help/ssh-agent/)

### Inferences

**Classify every SIGN_REQUEST `data` blob**
1. **SSH userauth.** It starts with `string session_id`, then `byte 50`, `string user`, `string "ssh-connection"`, `string "publickey"` or `"publickey-hostbound-v00@openssh.com"`, `bool TRUE`, `string alg`, `string key blob`, and for hostbound, `string server hostkey`. This is the RFC 4252 §7 layout plus OpenSSH's extension, parsed exactly as `parse_userauth_request` does.
   - Show the user name, the host key fingerprint (from session-bind or the hostbound field) and a known_hosts-derived hostname in the prompt.
   - If a session-bind exists, require the session id to match the most recent binding, as OpenSSH does for constrained keys.
2. **SSHSIG.** It starts with the raw bytes `SSHSIG`. Show the namespace, e.g. `git` for Git commit and tag signing (Git calls `ssh-keygen -Y sign -n git`, from memory) or `file`. Offer per-key, per-namespace "always allow" rules.
3. **Anything else** (raw data, a future protocol, or a host-key or CA signing attempt). Deny by default, or require an explicit and scary prompt. Arbitrary-data signing is the confused-deputy channel: a malicious local process or a compromised forwarded host could get the agent to sign something that is valid in another protocol.
   - SSHSIG's namespace and magic, and userauth's session id, are what make those two kinds domain-separated.
   - CA signing via the agent (OpenSSH 10.2 "CA signing operations when the CA key is held in ssh-agent") would fall in this bucket. ssh-agent.c has an `XXX` noting CA signatures are not yet checked.

**Approval policy**
- Per-key settings: "require confirmation every time", "remember for N minutes per host key", "never over forwarded connections". The OpenSSH Confirm-constraint semantics are a good baseline.
- Never allow silent signing when the vault is locked. Either fail, or bring Kee Vault to the front with an unlock prompt and then sign. That needs a timeout shorter than the client's patience; `ssh` waits indefinitely on the agent (unverified).

**Memory hygiene in Dart**
- Keep private key bytes in `Uint8List` and overwrite with zeros on lock.
- Avoid `String` and `BigInt` for secrets where possible, since they are immutable and cannot be wiped. This is a reason to keep RSA and ECDSA private material in native memory (Option B or C), where it can be `mlock`ed or `VirtualLock`ed and `sodium_memzero`/`zeroize`d.
- Desktop swap and hibernation files can still capture memory. mlock reduces that risk but is limited by RLIMIT_MEMLOCK on Linux (from memory).

**Refuse whatever a vault agent does not need**
- Refuse ADD_SMARTCARD_KEY*, `sk-provider@openssh.com`, and ADD_IDENTITY from connections whose session-bind marks them forwarded. Those are the CVE-2023-38408 class of attack.
- If LOCK/UNLOCK is implemented, process session-bind while locked (the OpenSSH 10.5 lesson).

**Socket access control**
- Put the socket in a 0700 directory (Unix) and verify the peer uid via SO_PEERCRED or getpeereid. Peer pid and executable path (e.g. `/proc/<pid>/exe`, `proc_pidpath`, `GetNamedPipeClientProcessId`) can be shown in prompts.
- Pid-based identification is racy and can be spoofed by a same-user process, so it should be treated as informational only (from memory).
- On Windows, the named pipe needs a DACL that restricts it to the current user.
- Pageant's WM_COPYDATA mechanism checks the SID of the file mapping's owner (from memory; not verified). Copy that check if Kee Vault ever emulates Pageant.

**Forwarding**
- Forwarding exposes the agent to everyone with root on the remote host. Recommend `ProxyJump` over `ForwardAgent`. Where forwarding is needed, recommend per-key "deny when `is_forwarding`" or require confirmation.
- Kee Vault cannot apply OpenSSH-style restrict-destination unless keys are added with constraints. It can, however, implement an equivalent per-key "allowed host keys" policy itself, using the verified session-bind host key.

### Gaps
- I did not verify Git's exact `ssh-keygen` invocation (namespace `git`) from Git documentation this session.
- I did not verify how long `ssh` waits for an agent reply, which matters for unlock-then-sign UX.
- I did not verify Pageant's WM_COPYDATA SID check, or the access control in Pageant's named-pipe security descriptor, from source.
