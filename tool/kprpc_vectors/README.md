# KeePassRPC interop vectors: generator

Generates `test/kprpc/vectors/srp_vectors.json` and `test/kprpc/kprpc_vectors.g.dart`. The encodings and the
discrepancies found are in `test/kprpc/vectors/README.md`.

Files:
- `run.sh`: runs everything (about 3 seconds after the first msbuild).
- `gen_vectors.ts`: the TypeScript client side. Runs the browser-addon's real `kprpcClient`, `SRPc` and `utils`
  with injected randomness. Modes: `inputs`, `search`, `client`, `finalize`. `finalize` also runs the cross-checks on
  the error envelopes (an independent model of the pairing throttle, the socket-closing cases) and feeds each pairing
  failure envelope to the extension's real `kprpcClient.receive`.
- `bundle.mjs`: bundles `gen_vectors.ts` with the browser-addon's esbuild, resolving `addon/...` to the checkout and
  stubbing the extension modules that need browser APIs.
- `csharp/KprpcVectorHarness.cs`: the C# server side. Runs the real `SRP`, `KeyChallengeResponse`, `SrpPairing`,
  `PairingThrottle`, `KeePassRPCClientConnection.ReceiveMessage`, `OnPairingTimeout`, `Encrypt` and `Decrypt` of a
  KeePassRPC.dll built from the keepassrpc checkout. Modes: `server1`, `verify`.

What the C# harness reaches by reflection, because it is private or internal (a rename in the C# breaks the build or
fails with `no field ...`; update the name here and in `test/kprpc/vectors/README.md`):
- `SRP`: the fields `_I`, `_s`, `_x`, `_v`, `_b`, `_B`, `_Bstr` (set to the fixed inputs), `_S`, `_M` (read) and the
  `Authenticated` and `Key` properties, `Handshake`, `Authenticate`;
- `SrpPairing`: its public `(TimeSpan, Func<DateTime>)` constructor, and the private fields `_srp`, `_handshakeLive`
  and `_handshakeStarted` (set to a prepared, handshaken `SRP`, a live handshake and its start time); the static
  `DefaultPairingTimeout`;
- `PairingThrottle`: its public constructor with a clock, `TryBeginAttempt`, and the `Default...` limits;
- `KeePassRPCClientConnection`: the fields `_webSocketConnection`, `_authorised`, `securityLevel`,
  `securityLevelClientMinimum`, `_clientFeatures`, `_kcp`, `_keyContainer`, `_srpPairing`, `_pairingThrottle`; the
  methods `OnPairingTimeout`, `Encrypt`, `Decrypt`; the static `featuresOffered` and `ProtocolVersion`. The connection
  is created without running its constructor (which needs the KeePassRPCExt host and config), so `KPRPC` stays null.
- the fake websocket records every `Send` and counts `Close()` calls (the server closes the socket after a failed or
  refused pairing step), which the vectors store as `socketClosed`.

Executed or mirrored: every pairing failure vector (wrong proof, throttled identify, expired pairing by timer, late
proof, proof without a handshake) is executed through the real C# code. Only the lines listed in the "What is real code
and what is mirrored" section of `test/kprpc/vectors/README.md` are repeated by the harness instead of run (the
server's random draws, and the success-branch messages that need the host).

Requirements: `node`, `mono`, `csc`, `msbuild`, `rsync`, and `node_modules/esbuild` in the browser-addon checkout.
Nothing is installed; the browser-addon checkout is read only, and the keepassrpc checkout is copied (without `.git`)
into `$TMPDIR` before it is built.

Environment: `BROWSER_ADDON` and `KEEPASSRPC_DIR`. Working files go to `$TMPDIR/kprpc_vectors_work`.

```bash
bash tool/kprpc_vectors/run.sh
```

`run.sh` exits non-zero if any cross-check fails. The checks are listed in `checks.list` in the JSON. The output is
deterministic: all randomness is injected and the clocks are fixed, so running it twice gives identical files for the
same two checkouts.
