# KeePassRPC golden harness

Regenerates the K0 contract fixtures: the fixture vaults in `test/kprpc/fixtures`, the golden JSON responses in
`test/kprpc/golden`, the generated Dart data in `test/kprpc/kprpc_fixtures.g.dart` and the case lists the Dart tests read
(`test/kprpc/service/golden_cases.g.dart`, `test/kprpc/dto/golden_write_params.dart`,
`test/kprpc/matching/find_entries_cases.g.dart`).

Run it from anywhere, with the two sources (the base commit has no passkey methods):

    KEEPASSRPC_DIR=/path/to/keepassrpc KEEPASSRPC_REF=feature/dto-v2-r2@54dd3fb \
      KEEPASSRPC_PASSKEYS_REF=feature/passkeys-wip tool/kprpc_golden/run.sh

Environment:

- `KEEPASSRPC_DIR` (required): a KeePassRPC checkout. It is only read.
- `KEEPASSRPC_REF` (optional): the source of the base case set: a commit or a branch, or `label@commit` to record a branch
  name with the commit the goldens come from. Unset means the checkout's working tree (what the script did before). The
  committed base goldens come from `feature/dto-v2-r2@54dd3fb`.
- `KEEPASSRPC_PASSKEYS_REF` (optional): the source of the passkey case set, for example `feature/passkeys-wip`. Unset means
  no passkey goldens.
- `KEEPASS_DIR` (default `~/keepass-dev`): a KeePass install (`KeePass.exe` and its plugins and resources).
- `PUBLIC_SUFFIX_LIST` (default `assets/public_suffix_list.dat`).
- `DART` (default `dart`): the Dart binary that runs `generate_cases.dart`. In a read-only sandbox use the bare SDK binary,
  for example `~/fvm/versions/<.fvmrc version>/bin/cache/dart-sdk/bin/dart`.

Needs mono, msbuild, csc, rsync, git and dart.

The plugin version, branch and commit that the goldens come from are in `test/kprpc/golden/index.json`: `keepassrpc` for the
base set and `keepassrpcPasskeys` for the passkey set, read from the plugin itself and from git. A regeneration always records
what it used. `index.json` also records the KeePass version in `KEEPASS_DIR` (`keepass`), which changes with the installed
KeePass and is not part of the contract.

What it does: copies each KeePassRPC source into `$TMPDIR` (the repository is only read; a ref is read with `git archive`),
patches the build copy's GUI marshalling calls so no window is needed, builds `KeePassRPC.dll`, compiles `Harness.cs`, and
runs each case set twice, requiring identical outputs. The base run is copied into the repo (fixtures, fixture README,
goldens, `index.json`). The passkey run's golden files are added, and `generate_cases.dart --passkeys-index` merges its cases
into `index.json` before it writes the Dart files. The header comment of `run.sh` has the details.

Files:

- `run.sh`: the driver (build, seam patch, two runs per set, determinism check, copy into the repo).
- `generate_cases.dart`: merges the passkey cases into `index.json` (with `--passkeys-index`), then writes
  `kprpc_fixtures.g.dart` (the vaults and every golden, as Dart literals) and the case lists the Dart tests read. Run by
  `run.sh`; it can be run on its own with `dart tool/kprpc_golden/generate_cases.dart`.
- `Harness.cs`: builds the fixture vaults (main, overrides, leakstatus and passkeys) and sends JSON-RPC requests through
  KeePassRPC's own dispatcher. The `base` set (the default) writes the read and write cases. The `passkeys` set writes the
  passkey cases. The header comment of `Harness.cs` lists the set-specific details.

Files outside this directory that belong to the harness: `test/kprpc/golden/README.md` (hand-written notes on the wire format,
the normalisation and the passkey cases), and the Dart replay tests `test/kprpc/service/golden_*_test.dart`.

Cases whose success is random (`GeneratePasswordFromProfile`) are not recorded: the golden holds a fixed placeholder and
`index.json` has a `resultSummary` that the Dart test checks its own result against. Errors are recorded whole.

Do not edit the generated files under `test/kprpc` by hand; change `Harness.cs` (or `generate_cases.dart`) and rerun.
