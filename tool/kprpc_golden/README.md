# KeePassRPC golden harness

Regenerates the K0 contract fixtures: the fixture vaults in `test/kprpc/fixtures`, the golden JSON responses in
`test/kprpc/golden`, the generated Dart data in `test/kprpc/kprpc_fixtures.g.dart` and the case lists the Dart tests read
(`test/kprpc/service/golden_cases.g.dart`, `test/kprpc/dto/golden_write_params.dart`,
`test/kprpc/matching/find_entries_cases.g.dart`).

Run it from anywhere:

    KEEPASSRPC_DIR=/path/to/keepassrpc tool/kprpc_golden/run.sh

Environment: `KEEPASSRPC_DIR` (required: a KeePassRPC checkout, never modified), `KEEPASS_DIR` (default `~/keepass-dev`,
a KeePass install), `PUBLIC_SUFFIX_LIST` (default `assets/public_suffix_list.dat`), `DART` (the Dart binary that runs
`generate_cases.dart`, default `dart`; in a read-only sandbox use the bare SDK binary, for example
`~/fvm/versions/<.fvmrc version>/bin/cache/dart-sdk/bin/dart`). Needs mono, msbuild, csc, rsync, git and dart.

The plugin version, branch and commit that the goldens come from are in `test/kprpc/golden/index.json` (`keepassrpc`),
read from the plugin itself and from git, so a regeneration always records what it used. `index.json` also records the
KeePass version in `KEEPASS_DIR` (`keepass`), which changes with the installed KeePass and is not part of the contract.

What it does: copies KeePassRPC into `$TMPDIR` (the repository is only read), patches the build copy's GUI
marshalling calls so no window is needed, builds `KeePassRPC.dll`, compiles `Harness.cs`, runs it twice and requires
identical outputs, copies the first run into the repo and generates the Dart case lists from `index.json`. `run.sh`
header comment has the details.

Files:

- `run.sh`: the driver (build, seam patch, two runs, determinism check, copy into the repo).
- `generate_cases.dart`: turns `test/kprpc/golden/index.json` into the three Dart case lists (run by `run.sh`; can be run on
  its own with `dart tool/kprpc_golden/generate_cases.dart`).
- `Harness.cs`: builds the three fixture vaults (main, overrides, leakstatus) with KeePassLib and sends JSON-RPC requests through KeePassRPC's own
  dispatcher, writing the responses, the stored state after writes, `index.json`, the fixture README and the Dart file.
- `../../test/kprpc/golden/README.md`: hand-written notes on the wire format, the normalisation, the skipped items and
  the differences from the browser extension typings. Not generated.

Cases whose success is random (`GeneratePasswordFromProfile`) are not recorded: the golden holds a fixed placeholder and
`index.json` has a `resultSummary` that the Dart test checks its own result against. Errors are recorded whole.

Do not edit the generated files under `test/kprpc` by hand; change `Harness.cs` and rerun.
