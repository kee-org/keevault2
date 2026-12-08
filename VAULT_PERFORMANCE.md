# Vault performance: status, remaining steps and advice

This covers the work of December 2026 on saving, opening, merging and importing large vaults. It was mainly for the web
build, but most of it applies to every platform. Read it before changing how vaults are read, written, merged or synced.

## Where things stand

On the `large` benchmark vault (3,000 entries, 5 history items each, 3 MB file), in the real app in Chrome (Wasm):

| | Before | Now | Longest the screen goes without a frame |
|---|---|---|---|
| Unlock | 2.8 s, frozen | 1.1 s | 0.08 s |
| Save | 2.8 s, frozen | 1.3 s | 0.08 s |
| Import (KDBX) | 5.6 s, frozen | 2.8 s | 0.05 s |

Progress ("Saving: 45%", "Opening", "Merging", "Importing") shows within about 0.15 s of starting.

What was done, in order:

1. **Sync fixes (app):**
   - Save, upload, refresh and merges run one at a time (`VaultSyncQueue`).
   - Every failure leaves the busy state with a retryable error ("Try again").
   - A stale vault is never put back, and "Save needed" can always be saved.
   - `[perf]` and ETag logging (`PerfTrace`).
2. **Faster XML (kdbx.dart):**
   - Elements are no longer copied once per nesting level.
   - A fast writer (`writeXml`) and parser (`parseXmlDocument`) replace package:xml's for vault documents, with golden tests showing they give identical output.
   - Unlocking reads one copy of the vault instead of two.
3. **Browser gzip:** `CompressionStream` / `DecompressionStream` (`gzipEncodeAsync` / `gzipDecodeAsync`).
4. **Dirty tracking (kdbx.dart):**
   - `dirtyObject` no longer copies the whole set on every change, which was quadratic and cost 6 s of a 3,000-entry import on the VM.
   - A change made while a save is still running stays dirty rather than being marked saved.
5. **Slicing:** reading, saving, merging and importing work in slices of about 12 ms, with pauses for the event loop and progress reports (`KdbxProgress`, `VaultWork`).
6. **Byte work off the UI thread:** gzip, AES and HMAC run in a Web Worker on the web (`web/kdbx_body/`) and in an isolate on native platforms (`KdbxBodyTransformer`, `lib/vault_body/`).
7. **UI:**
   - Determinate progress indicators (`lib/widgets/vault_work_indicator.dart`).
   - A save waits for the frame that shows "saving" before it starts work (`VaultWork.showBusyState`).

`CLAUDE.md` ("Vault work off the UI") and `CHANGELOG.md` in kdbx.dart describe the design. The tests that pin it down:

| Repo | Test | What it checks |
|---|---|---|
| kdbx.dart | `test/xml_output_test.dart` | the XML written is byte-for-byte unchanged (goldens) |
| kdbx.dart | `test/xml_parser_test.dart` | the fast parser gives package:xml's tree |
| kdbx.dart | `test/sliced_work_test.dart` | sliced read, save, merge and import give the same results |
| kdbx.dart | `test/dirty_tracking_test.dart` | changes during a save stay dirty |
| kdbx.dart | `test/gzip_test.dart` | browser and Dart gzip read each other's output |
| app | `test/vault_work_test.dart` | slicing, progress and the indicators |
| app | `test/vault_cubit_sync_queue_test.dart` | the sync queue and failure recovery |
| app | `tool/e2e_web/kdbx_body_worker_test.js` | the worker against kdbx.dart's output |
| app | the `large vault` check of `tool/e2e_web/run.js` | the whole flow in the real app |

## The save loop ("Save needed" with no other device)

Fixed in December 2026, after the performance work. From the 2nd save on, every save (and every refresh) could take
the app's own upload for a change from elsewhere: download it, merge it and upload again. That was slow, and with
changes open it showed "Save needed" for changes that did not exist, so saving went round in circles. The
recorded ETag (from the upload's response) and the ETag of the version check (HEAD) compared differently, although
nothing else had changed. The fix (`lib/sync_record.dart`, `lib/remote_vault_repository.dart`):

- ETags are compared and stored normalised, without quotes or `W/`, as Kee Vault 1 did.
- A server copy that is byte for byte the one this device last synchronised (SHA-256 recorded with the ETag) is not a
  change, whatever its ETag: its ETag is recorded and nothing is merged.
- The version check and the download ask not to be answered from the browser's cache (`Cache-Control: no-cache`; the
  storage's CORS rules allow any request header). The links are reused for 4 minutes, and S3's responses allow
  heuristic caching.
- A 403 from the storage is retried once with new links (they are presigned URLs that expire) before it means "sign in
  again", as Kee Vault 1 did. Before, the first 403 asked for the password, or, with changes open, to save first,
  which then failed the same way.

`test/vault_cubit_sync_queue_test.dart` (group "the server copy that this device last synchronised...") reproduces the
loop with a fake server: two of its tests fail without the fix. Which trigger hit real use is not known: the logs
would show it. The `[sync]` lines name both ETags whenever the server's copy looks different, and "...found the copy
this device last synchronised..." now marks a phantom change that was ignored. If that line keeps appearing, compare
the two ETags it gives, and check whether the browser serves the HEAD or GET from its cache (DevTools, Network,
"Size" column). Not covered by tests: the 403 retry (the repository makes its own `Dio`, so it would need an
injectable client or a fake storage server) and the `Cache-Control` header against the real S3 CORS rules.

## Before release (blocking)

1. **Ship kdbx.dart.**
   - Commit and push its `feature/save-performance` branch (branched from `origin/master` 6e04bd4, so it includes the Argon2id work).
   - Change the `kdbx` git ref in `pubspec.yaml` and remove the `dependency_overrides` entry that points at `../kdbx.dart/`. CI fails early, on purpose, until then.
   - kdbx.dart now requires Dart 3.4. The app already needs more.
2. **Commit the app.** Several commits make review easier: sync fixes; benchmark and e2e tooling; slicing, worker and indicators.
3. **Run the dev-account check by hand** (`tool/dev_web.sh`, sign in, use it for a while). The e2e suite cannot cover it because it needs an account. Watch the `[perf]` and `[sync]` log lines:
   - Two tabs or devices editing and saving: no "Save needed" that cannot be resolved, and no lost edits.
   - A refresh that merges a server change shows "Merging: N%" and the UI stays responsive.
   - The upload after a save always clears `uploadPending`, and a `[sync]` line about an unexpected server version should be rare.
4. **Try Firefox (113 or later) and Safari (16.4 or later) by hand.** The worker uses `CompressionStream`, WebCrypto AES-CBC and transferable `ArrayBuffer`s. Only Chromium is automated. If the worker fails, the app falls back to Dart and logs `Saving without the vault worker` or `Opening without the vault worker`; it should not fail. Check the iOS home-screen PWA as well.
5. **Native smoke test.** Open and save a large vault on Android, iOS and a desktop. The isolate transformer is used above 256 KB. Confirm the iOS autofill extension still opens a vault saved by the app: the gzip bytes now come from a different encoder, but the format is standard.

## Remaining improvements, most useful first

1. **Save only what changed (biggest remaining win).**
   - Building and writing the XML is now most of a save: about 0.8 s on Wasm and 1.1 s on JS for the large vault, sliced but still work.
   - An entry's XML depends only on the entry, so it could be cached per entry and rebuilt only for entries that are dirty since the last save. `generateXmlAsync` already builds entries one at a time into a map (`KdbxGroup.toXmlUsing`), so the cache would go there.
   - Protected values are re-encrypted every save (new inner-stream key), so cache the XML before protection and protect on output.
   - Prove it with the golden tests: a cached and an uncached save must give the same bytes.
2. **Make the pending-copy merge in `LocalVaultRepository.save` sliced.**
   - It still runs in one piece. Its result replaces the open vault, so an edit made during a pause would be lost.
   - It only happens when server changes were merged while the user had unsaved edits.
   - To slice it: hold edits during that merge (the UI already shows saving), or merge into the open vault and keep the pending copy only for the remote version.
3. **ChaCha20 vaults on the web** do their byte work on the UI thread, in Dart, because WebCrypto has no ChaCha20. Kee Vault creates AES vaults, but imported or KeePassXC vaults can use ChaCha20. A small ChaCha20 in the worker would fix it: test it against RFC 8439 vectors and add a vector to `make_kdbx_body_vectors.dart`.
4. **KDBX 3 vaults** do not use the body transformer: their compression and AES run in Dart on the UI thread. These are legacy files and Kee Vault upgrades them on open (`ensureLatestVersion`), so they are low priority.
5. **Protected values** cost about 70 ms of a save and 55 ms of an open (the `protect` and `unprotect` benchmark stages). Two low-risk options:
   - One keystream pass for all values instead of one cipher call per value.
   - Record the protected elements while parsing, rather than scanning the tree again.

   Not worth it: decrypting values only when needed (every save decrypts them all anyway), or reusing the keystream between saves (unsafe, and not what KeePass does).
6. **Merges stay in memory:** the server-copy merge reads `remoteMergeTarget` (a second parse of the vault) before every merge. Keeping the merge target as a parsed copy after a save would save about one unlock's worth of work on each reconcile, at the cost of memory. Measure with the `reconcile` benchmark scenario.
7. **Benchmark gaps:**
   - `reconcile` and `import` still time the one-piece `merge` and `import`. Add sliced variants as was done for `open-sliced` and `save-sliced`.
   - The web benchmark cannot load the app's worker script, so its byte stages run in Dart. To measure the worker there, copy `web/kdbx_body/kdbx_body_worker.js` into the benchmark's served directory.
8. **Argon2 workers:** `createArgon2()` makes a new `WebArgon2`, and so a new worker on first use, for every `KdbxFormat`, and `createKdbxFormat()` is called per operation. Check whether workers pile up and share one instance as the body transformer does (`lib/kdbx_format_factory.dart`).
9. **The whole model in a worker or isolate** would keep the UI thread completely free, but means rewriting how the app reads the vault: cubits, widgets, autofill and the KeePassRPC server all use `KdbxFile` directly. Consider it only if slicing turns out to be insufficient on slow phones.

## Measuring

- **Benchmark:** `tool/benchmark/run.sh` (see `tool/benchmark/README.md`).
  - Example: `-p vm,js,wasm -s large -b build/benchmark/<earlier run>` compares with an earlier run.
  - Shapes go from `small` to `huge`; `make_vault.dart` writes real vault files.
  - The `*-sliced` scenarios show what slicing costs (0–3%), and their "longest stall" how responsive the UI stays.
- **Real app:** `tool/build_web.sh dev`, then `cd tool/e2e_web && ONLY='large vault' node run.js`.
  - The note gives each step's time, long tasks, frames drawn, the longest gap between frames and when progress first showed. `E2E_VAULT_SHAPE=huge` uses a bigger vault.
  - Slicing pays off in "longest without a frame", not in total time.
- **Logs:** `[perf]` lines (`PerfTrace`) time the stages of real saves, uploads, refreshes and merges on any platform.

## Pitfalls met along the way

- **Tests and slicing:**
  - `test/flutter_test_config.dart` turns slicing and the frame wait off for every app test: in a widget test's fake time a pause only ends when the test pumps.
  - A test that needs slicing turns it on and back off, as `test/vault_work_test.dart` does.
  - kdbx.dart's own tests slice only when given a `KdbxProgress`.
- **Async gzip still blocks:** `CompressionStream` is asynchronous but still runs on the thread that calls it. Only in a worker does it stop blocking the UI.
- **Use a `MessageChannel` to yield on the web:** chained zero-length timers are clamped to 4 ms each by browsers (a third of a slice). The app yields with a `MessageChannel` instead (`lib/vault_work/event_loop_yield_web.dart`). Frames are still drawn between slices; the e2e check counts them.
- **dart2wasm byte arrays:**
  - `Uint8List.toJS` copies into a new JavaScript array.
  - `JSArrayBuffer.toDart` stays in JavaScript memory, where `utf8.decode` uses the browser's fast `TextDecoder`.
  - dart2js shares memory, so never transfer a buffer the Dart side still owns (`_ownBuffer` in `vault_body_transformer_web.dart`).
- **Dirty marks and pauses:** a save marks objects clean only if they were not changed after its XML was built (`KdbxFile.beginSave` / `endSave`). Keep that in mind when adding any pause between building the XML and finishing a save.
- **Changes during a pause:** sliced merges and imports go one whole entry at a time, so a change made during a pause is merged as if it had been made before or after that entry. Do not pause inside an entry's merge.
- **e2e helpers:**
  - `ui.measure` must await an async "done" condition. It used to treat a pending promise as done, and only gave correct answers because the frozen page prevented the poll from running early.
  - `observeLongTasks` also records frames and progress labels.
- **Running browser tests on this machine:**
  - Snap Chromium cannot read `/tmp`: put files the page needs below the repository, and set `TMPDIR` inside the repository for `dart test -p chrome`.
  - `dart test -p chrome` prints its results but then does not exit with snap Chromium: capture the output to a file and use a timeout.
- **Running commands:**
  - `flutter` and `dart` commands (including `gen-l10n`) need to run outside the sandbox.
  - The sandbox cannot write to the sibling `../kdbx.dart` checkout: edit it with the editor tools, or copy files there from outside the sandbox.
- **Times are to the second:** KDBX stores modification times to the second, in memory too (the model is XML
  nodes). Two copies of an entry changed within the same second look the same to a merge, which then keeps the
  target's version. Tests that edit and then merge must make the edit at least a second later (set
  `lastModificationTime`), or they fail now and then.
- **Flaky test:** the KeePassRPC end-to-end test `AddEntry through the event session...` gives up after about 1 s (`waitUntil`, 500 × 2 ms). It failed once under full-suite load and passes on its own. Raising that limit is reasonable if it recurs.
