# Vault performance benchmark

Measures how long Kee Vault takes to open, save, store and merge vaults of realistic sizes. It also measures how
long the UI is frozen meanwhile ("longest stall"). Use it to judge any change that might affect performance with
large vaults, and to compare platforms. It runs as shipped (release builds of the web app's two compilers, and an
ahead-of-time VM binary), or under `flutter test`.

```bash
cd tool/e2e_web && npm ci && cd -        # once: the web runs use its puppeteer-core
tool/benchmark/run.sh                    # vm, js and wasm release builds; typical and large vaults; 5 iterations
tool/benchmark/run.sh -p js,wasm -s huge -i 3 -l before-change
tool/benchmark/run.sh -p js,wasm -s huge -i 3 -l after-change -b build/benchmark/before-change-<time>
dart run tool/benchmark/report.dart build/benchmark/<run> [--baseline build/benchmark/<other run>]
```

`run.sh -h` lists the options. Each run writes `build/benchmark/<label>-<time>/`, which holds one `.jsonl` file per
platform (one JSON object per result) and `results.md` (the table that is also printed). Pass `-b` with an earlier
run to add a column with the change against it.

## What is measured

| Scenario      | What the app does                                                                                     |
|---------------|-------------------------------------------------------------------------------------------------------|
| `open`        | Unlock: decrypt and parse the vault (`LocalVaultFile.unlock`; the copy for merging is read when needed) |
| `open-copy`   | Decrypt and parse one copy: a server copy, or the merge target before a merge                           |
| `save`        | Change one entry and serialise the whole vault (`LocalVaultRepository.save` without storage)            |
| `import`      | Import a vault of the same shape from a KDBX file into an empty one: open it, add all of it (`VaultCubit.importKdbx`) |
| `open-sliced`, `save-sliced` | `open` and `save` as the app does them: in 12 ms slices with a pause for the event loop after each (`VaultWork`). Compare the time with `open` and `save` for the cost of slicing; the longest stall shows how responsive the UI stays. The byte work is still done here (the app does it in a worker or isolate) |
| `store`       | Write the saved bytes to the platform's vault storage (IndexedDB on the web, files elsewhere)           |
| `reconcile`   | An upload or refresh that finds a newer version on the server: open the server copy and the merge target, merge, serialise, store |
| `xml`, `gzip-encode`, `aes-encrypt`, `hmac` | The stages of a save, timed on their own                              |
| `gzip-decode`, `aes-decrypt` | Stages of an open                                                                      |
| `protect`, `unprotect` | Encrypting every protected value (part of `xml`) and decrypting them (part of an open)      |

The gzip stages time what saving and opening use: the browser's `CompressionStream` and `DecompressionStream` on the
web (since December 2026; earlier results there are package:archive's pure Dart gzip) and zlib elsewhere.

The stages show where the time goes: the parsing part of `open` is about `open-copy` minus `gzip-decode`,
`aes-decrypt` and `hmac`. A user's save costs `save` plus `store`. If the server has a version this device has not
seen, add `reconcile`, plus the network.

- **median / min / max ms**: wall-clock time over the timed iterations (after `-w` untimed warm-up iterations).
- **longest stall ms**: the longest time that the event loop could not run a timer. On the web, and in the app's UI
  isolate everywhere, the app can neither draw nor react to input meanwhile. Under ~16 ms is smooth; hundreds of
  ms feel frozen. Browsers clamp timers to about 4 ms, which is the smallest stall they can report. When the
  stall is close to the duration, the work blocks the UI for its whole length; when it is much smaller (as for
  `store`), the work is asynchronous.
- **KB**: the size of the data the scenario works on.

Argon2 is replaced by a fast stand-in. The app caches the derived key while the vault is open, so a save never
derives it and an open does so once. Its cost also depends on the user's settings, not on the vault, so measure it
with the Argon2 tests. Everything else is the app's own code: kdbx.dart with the app's header and KDF settings
(`StrengthAssessedCredentials.createNewKdbxHeader`), `KdbxFormat.dartWebWorkaround` on the web as `main()` sets it,
and the same gzip, AES and HMAC implementations.

## Vault shapes

`-s` takes presets (`small`, `typical`, `large`, `huge`; see `test/benchmark/src/vault_shape.dart` for what each contains), or a
custom shape such as `entries=5000,groups=200,history=10,fields=2,notes=100,attachEvery=20,attachBytes=10000,tags=1,name=mine`
(separate several custom shapes with `;`). Generation (`test/benchmark/src/vault_generator.dart`) is deterministic, so a shape is
the same vault on every platform and in every run. Entries look like Kee Vault's: protected passwords, URLs, the Kee
extension's `KPRPC JSON` settings, notes, tags, extra fields, attachments and history. `huge` is close to the
server's 10 MB limit.

## Platforms

| `-p`        | Built with                                          | Storage                              | Stands for            |
|-------------|-----------------------------------------------------|--------------------------------------|-----------------------|
| `vm`        | `dart compile exe` (ahead of time)                  | files, temporary file then rename    | Android, iOS, desktop |
| `js`        | `dart compile js -O4` (as `flutter build web`)      | IndexedDB, `strict` durability       | the web app (JS)      |
| `wasm`      | `dart compile wasm -O2` (as `flutter build web --wasm`) | IndexedDB, `strict` durability   | the web app (Wasm)    |
| `test-vm`, `test-js`, `test-wasm` | `flutter test test/benchmark/vault_benchmark.dart` | the app's own `VaultStorage` | checks; slower than shipped code |

The benchmark itself is in `test/benchmark/src/`, because `flutter test` only compiles files below `test/` for the
browser. `test/benchmark/vault_benchmark.dart` is the `flutter test` entry point. It is not named `_test.dart`, so a
plain `flutter test` (and CI) skips it. The release entry points here (`bin/vm.dart`, `web/main.dart`) are plain
Dart, because the app's Flutter code cannot be compiled that way. For the same reason their storage is a small copy
of the app's (`test/benchmark/src/indexeddb_store.dart`, `_FileStore` in `bin/vm.dart`): keep it in step with
`lib/storage/`. The `test-*` platforms use the app's storage
itself. The web runs use headless Chromium (`CHROME`, default `/snap/bin/chromium`) with background timer throttling
off. Close other heavy work while measuring, as it adds noise.

## Extending it

- A new scenario: add it to `scenarios` and to `VaultBenchmark.run` in `test/benchmark/src/vault_benchmark.dart` (call `measure`).
  It then runs on every platform and appears in every report.
- A new preset: add it to `VaultShape.presets`.
- Comparing an experiment (such as moving a stage to WebCrypto or a worker): run with `-l baseline` first, change
  the code, then run again with `-b build/benchmark/baseline-<time>`.

The app also logs `[perf]` lines (`lib/logging/perf_trace.dart`) for the real save, upload and merge, stage by stage.
Users' shared logs show them, which helps to check that these results match what happens on their devices.
