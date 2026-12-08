# Real-browser checks of the web build

Drives the built app in headless Chromium (puppeteer-core) against a small local server that sends the production headers
from `web_hosting/headers.js` (COOP/COEP, CSP) and can fail files, go offline or "deploy" another build.

```bash
tool/build_web.sh dev                 # produces build/web: sw.js and the entry points at the root, the rest in b/<build id>/
cd tool/e2e_web && npm install        # once
node run.js                           # BUILD_DIR, CHROME (default /snap/bin/chromium), DART, ONLY=<name substring or several separated by |>, HEADFUL=1, E2E_LOG=1 (the large vault check prints the page's console)
```

Results are printed and written to `.work/results.json`. Variants of the build for update checks are generated into
`.work/` with the real `tool/generate_sw.dart`.

What is checked: install and precache contents (the shared files plus only the program and renderer the browser used,
reported by the page); a group file that was not stored is stored with the rest of its group on first use; offline cold start with `crossOriginIsolated === true` and the Argon2
worker running; the CSP in report-only mode (and what `style-src 'self'` alone would break) and enforced mode (nothing
blocked, offline, Argon2 included); update flow (new version waits, `updateReady` is broadcast, nothing reloads by itself,
applies only when alone or on request; the new version stores the groups the browser used with the old one, the JS build
included, and starts offline); a 404 during install and a hash mismatch leave the previous version in charge;
takeover from Kee Vault 1's worker and `kee-static-cache`, which waits until Kee Vault 1 hands over (its update button's
`'skipWaiting'` message, or its worker on a single-tab load; `fixtures/kv1-sw.js` is a copy of `keevault/app/sw.js`); the rollback worker in `web_hosting/rollback/sw.js`; the layout (only `index.html`, `sw.js` and `manifest.json` at the root, the page's
links and the manifest's icons pointing into `b/<build id>/`, immutable caching of that directory and `no-cache` for the entry points); and a deploy with two builds on one host
(a visitor before, during and after the entry points are replaced gets files of one build only, and a tab of the old build keeps loading its own files, also after the new worker took over).

The cut-over from Kee Vault 1 (same origin, its worker and `kee-static-cache`; the stand-in page can also reload on a worker change, as the real one does) is checked further for:
- the banner clicked before Kee Vault 2's worker installed: v1's worker serves Kee Vault 2's page from its cache, with the headers cached with it (`crossOriginIsolated === true`). The server holds back a file the worker stores (`hold()` in `server.js`), which keeps the install running. The page's `register()` does not return until that install is done, so the app starts only then. With no other tab the page then reloads once, before the app exists (the waiting worker is applied); with another Kee Vault 1 tab open it does not reload at all and takes over without a reload once the other tab is closed. Neither leaves an update prompt (the worker takes over by itself).
- a second tab: opened while a Kee Vault 1 tab is open and v2 waits (v1's worker hands over, the blank page refreshes into Kee Vault 2, and **the open Kee Vault 1 tab reloads**, losing anything unsaved in it: this is Kee Vault 1's own code, see its `clients.matchAll().length < 2`), opened while Kee Vault 2 runs under v1's worker (the running tab is not reloaded), and opened after Kee Vault 2 took over (nothing reloads). Each asserts that both tabs run Kee Vault 2, controlled by its worker, isolated, and that for 8 s afterwards no tab navigates and the server gets no request for `/`.
- Kee Vault 1's data (`appSettings`, a `fileInfo<id>` key, KV1's `FilesCache` database): the first-visit page is skipped and the app starts (the remembered email address and the notice for Kee Vault 1 users are read from the accessibility tree); every pre-existing localStorage value is byte-for-byte the same, only `kv.` and `flutter.` keys (Kee Vault 2's own) are added, no `FilesCache` is created when there was none, and an existing one keeps its version and content. A clean profile still gets the first-visit page.

Which program and renderer Flutter's loader chooses is predicted twice (the page, for the loading page's progress bar, and the worker, for what it stores when it has
no record), by copies of the loader's rules (`chosenGroups()` in `web/flutter_bootstrap.js`, `predictedGroups()` in `web/sw.template.js`).
`build choice` checks both against the files a real Chromium fetches, with and without WasmGC, and, with `navigator.vendor` and the user agent faked, that Firefox 147+
gets the Wasm build with `skwasm_heavy` and Firefox 146 and Safari (not in the allow list) the JavaScript build. `test/web_build_choice_test.dart` fails when the Flutter SDK's loader changes.

The Kee browser extension bridge (plan 7.1, K2) is checked under the enforced policy with a stand-in for the extension's
link script (the page side only; the real extension's injected `chrome-extension://` script, open checks V-P1/V-P2 in
`KEEPASSRPC_INTEGRATION_PLAN.md` section 13, is not covered by it):
- `kee bridge: the page detects the extension, sends its features and tokens, and pings only after ackinit`: the magic span, `KeeAddonEnabled`, the features and `{tokens: {}}`, and no ping before `ackinit`, then a ping after it.
- `kee bridge: with no vault open, AllDatabases answers {dbs: [], config}, FindEntries answers null and asks for focus, and DTO v1 methods are refused`: the JSON-RPC replies over the bridge.
- `kee bridge: the heartbeat is the worker kprpc/heartbeat_worker.js, fetched or cached, and it is created once connected`: the page creates a dedicated worker at that URL after `ackinit` (so not the timer fallback), and the file was fetched or is in the build cache.
- `web tabs: a second tab does not insert the magic span while the first holds the active-tab lock`: the first tab holds the `keevault-active-tab` Web Lock in the same browser context, and a second tab leaves the span out. The negative is timing based (the second tab gets 5 s to start).

Each of these also asserts no CSP reports and no page errors.

`node kdbx_body_worker_test.js` checks the vault worker (`web/kdbx_body/kdbx_body_worker.js`) in Node, which has the
browsers' WebCrypto and compression streams, against vectors that kdbx.dart's own code wrote
(`fixtures/kdbx_body_vectors.json`; regenerate with `dart run tool/e2e_web/make_kdbx_body_vectors.dart` from the
repository root). Without compression its output must be byte for byte what kdbx.dart writes.

Saving a large vault through the app's own UI (`large vault: ...`), without an account. `flutter_ui.js` drives the app
through its accessibility tree with real mouse clicks and typing. The check creates a vault, then imports a generated vault
with the KDBX import (`tool/benchmark/bin/make_vault.dart`, made once into `.work/`; `E2E_VAULT_SHAPE` picks the shape,
default `large`: 3,000 entries, 3 MB). It then makes the next IndexedDB write abort, as a full or failing browser store
would, and presses Save. The app must show its "could not save your changes on this device" error with Try again, must
not show the dialog for unexpected errors, must keep Save offered, and must not store anything. Try again must then save
the vault, with its progress shown as it goes ("Saving: 45%", at least three steps; the import shows "Importing: N%") and the byte work done in the vault
worker (`web/kdbx_body/`). Finally it reloads, unlocks (with "Opening: N%" shown) and finds the imported entries. The note
gives the import, save and unlock times and how responsive the page stayed meanwhile: the long tasks, the frames drawn and
the longest time without one, and when the progress was first shown. All come from the page's own clock:
`page.evaluate` waits while the page is busy, so Node's clock would mislead. Compare with `tool/benchmark`. Before the sync fixes, this check failed: the
failed save showed the unexpected error dialog, Save disappeared, and nothing of the import was ever stored. Chromium
installed as a snap cannot read `/tmp`, so files that the page is given must be below the repository.

Web quick unlock (`quick unlock: ...`, the Settings group "Quick sign-in" and the unlock screen's "Unlock with your device",
`lib/widgets/quick_unlock_settings.dart`, `lib/credentials/quick_unlock/webauthn_prf_releaser.dart`) runs against a virtual
platform authenticator added through the Chrome DevTools Protocol (`WebAuthn.addVirtualAuthenticator`, internal transport,
resident keys, user verification, `hasPrf`), on `http://localhost` (a secure context the harness already serves). The
checks create a free vault through the UI, turn quick sign-in on, and check that exactly one credential exists for the
host and that the IndexedDB database `keevault-<stage>-quickunlock` holds a record without the vault password:
- `quick unlock: turn on with a PRF authenticator, lock, and unlock with the device`: Settings, "Turn on", then Lock and
  "Unlock with your device" opens the vault.
- `quick unlock: an authenticator without PRF is offered no quick sign-in`: with `hasPrf: false` the browser reports no PRF
  capability, so the reason is not shown up front. The check accepts the no-PRF reason (if shown) or the SnackBar after
  "Turn on"; the notes say which happened. Quick sign-in must not be on and no record may be stored.
- `quick unlock: no prompt at startup`: after enrolment and a reload the unlock screen shows the button with no
  `navigator.credentials` create or get call before it is pressed (counted by wrapping both before the page's scripts run),
  and pressing it makes one `get`.

Not automated for quick unlock: a real platform authenticator (Touch ID, Windows Hello, Android), the browser's own
passkey dialogs, quick sign-in surviving a browser restart, Firefox and Safari. Those are in `reports/quick_unlock_manual_checks.md`.

Not covered (no such browsers here, or needs a human): Firefox and Safari (Firefox 160 was run once by hand through WebDriver BiDi, a real HTTPS origin, uploading to
the Kee Vault service (signing in needs an account; the upload and sync logic are covered by the Dart tests), the iOS PWA.
