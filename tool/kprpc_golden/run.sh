#!/usr/bin/env bash
#
# Regenerates the KeePassRPC golden fixtures (K0 contract fixtures) for Kee Vault 2.
#
# What it produces, in the keevault2 repo:
#   test/kprpc/fixtures/kprpc-main.kdbx, kprpc-overrides.kdbx,
#     kprpc-leakstatus.kdbx                                     fixture vaults (KDBX 4.1, AES KDF, 100 rounds)
#   test/kprpc/fixtures/README.md                               every fixture entry, its UUID and what it tests
#   test/kprpc/kprpc_fixtures.g.dart                            base64 of the vaults, the password and every golden
#   test/kprpc/golden/*.json, *.state.json, index.json          exact KeePassRPC JSON-RPC responses (and stored state)
#   test/kprpc/golden/README.md                                 hand-written: DTO v2 typings vs C# output (not generated)
#   test/kprpc/service/golden_cases.g.dart,
#     test/kprpc/dto/golden_write_params.dart,
#     test/kprpc/matching/find_entries_cases.g.dart             the case lists the Dart tests read, made from index.json
#                                                               by tool/kprpc_golden/generate_cases.dart (step 6)
#
# How it works:
#   1. Copies the KeePassRPC repository (without .git) into a temporary directory under $TMPDIR. The repository
#      itself is only read.
#   2. Patches the BUILD COPY (never the repo) so that KeePassRPC's GUI marshalling calls (MainWindow.Invoke and
#      BeginInvoke, which are not virtual and cannot be intercepted from outside) call KeePassRPC.HarnessSeam.
#      The seam is appended to Extensions.cs in the build copy. A diff of the patch is kept in the temp dir.
#   3. Builds KeePassRPC.dll from the build copy with msbuild (post-build copy skipped) and compiles
#      tool/kprpc_golden/Harness.cs with csc against KeePass.exe, KeePassRPC.dll and its dependencies.
#   4. Runs the harness TWICE into two temporary output directories and requires the golden files, index.json and
#      the fixture README to be identical. (The .kdbx bytes and the generated Dart file differ between runs because
#      KeePassLib uses fresh random seeds and IVs; the logical content does not.)
#   5. Copies the first run's outputs into the repo. Only test/kprpc/golden/*.json and index.json are replaced;
#      golden/README.md is kept.
#   6. Runs tool/kprpc_golden/generate_cases.dart, which writes the three Dart case lists from the new index.json.
#
# The harness creates each fixture with KeePassLib, saves it, and re-opens a fresh copy from disk for every request.
# Every request goes through KeePassRPC's own KprpcJsonRpcDispatcher (Jayrock), so the golden bytes are the wire
# output. Random values that KeePassRPC itself generates (field UUIDs of v1-converted configs, uniqueID and icon
# UUIDs of entries created by AddEntry) are replaced by <random-N> in the order they first appear; index.json
# "normalisation" says so. See the header comment of Harness.cs for every stub and environment setting.
#
# Last generated against KeePassRPC branch feature/dto-v2-r2, commit 54dd3fb, plugin version 2.1.0 (the commit and
# version are the script's own output, "KeePassRPC: <branch> @ <commit>", and index.json "pluginVersion"). The branch,
# commit and version used are always recorded in test/kprpc/golden/index.json ("keepassrpc"), which is what to trust.
#
# Rerun (after changing the fixtures or the harness):
#   tool/kprpc_golden/run.sh
# Required environment:
#   KEEPASSRPC_DIR    a KeePassRPC checkout (read only: the script builds a copy)
# Optional environment:
#   KEEPASS_DIR       default ~/keepass-dev (KeePass.exe and its plugins/resources)
#   PUBLIC_SUFFIX_LIST default <repo>/assets/public_suffix_list.dat
#   DART              the Dart SDK binary that runs generate_cases.dart (default: dart on the PATH). A wrapper that
#                     writes into its own SDK cache fails in a read-only sandbox: use the bare binary then, for example
#                     ~/fvm/versions/<.fvmrc version>/bin/cache/dart-sdk/bin/dart
# Requirements: mono, msbuild, csc, rsync, git, dart.
# The temporary directory is kept after the run so the build patch, logs and raw outputs can be inspected.
#
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
KEEPASSRPC_DIR="${KEEPASSRPC_DIR:?set KEEPASSRPC_DIR to a KeePassRPC checkout}"
DART="${DART:-dart}"
KEEPASS_DIR="${KEEPASS_DIR:-$HOME/keepass-dev}"
SUFFIX_LIST="${PUBLIC_SUFFIX_LIST:-$REPO/assets/public_suffix_list.dat}"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/kprpc-golden.XXXXXX")"

echo "work directory: $WORK"

RPC_COMMIT="$(git -C "$KEEPASSRPC_DIR" rev-parse --short HEAD)"
# Uncommitted changes in the checkout are built too, so the recorded commit says so.
if [ -n "$(git -C "$KEEPASSRPC_DIR" status --porcelain 2>/dev/null)" ]; then RPC_COMMIT="${RPC_COMMIT}+uncommitted"; fi
RPC_BRANCH="$(git -C "$KEEPASSRPC_DIR" rev-parse --abbrev-ref HEAD)"
echo "KeePassRPC: $RPC_BRANCH @ $RPC_COMMIT"

for tool in msbuild csc mono rsync; do
  command -v "$tool" >/dev/null || { echo "missing tool: $tool" >&2; exit 1; }
done
command -v "$DART" >/dev/null || { echo "missing tool: $DART (set DART to the Dart SDK binary)" >&2; exit 1; }
[ -f "$KEEPASS_DIR/KeePass.exe" ] || { echo "KeePass.exe not found in $KEEPASS_DIR" >&2; exit 1; }
[ -f "$SUFFIX_LIST" ] || { echo "public suffix list not found: $SUFFIX_LIST" >&2; exit 1; }

# 1. Build copy of KeePassRPC (the repository is never built in place)
rsync -a --exclude .git "$KEEPASSRPC_DIR/" "$WORK/keepassrpc/"
RPC_SRC="$WORK/keepassrpc/KeePassRPC"

# 2. Build-copy seam: route GUI marshalling through KeePassRPC.HarnessSeam
for f in KeePassRPCService.cs KeePassRPCService.JSONRPC.cs KeePassRPCClient.cs IconConverter.cs; do
  cp "$RPC_SRC/$f" "$WORK/$f.orig"
done
cat >> "$RPC_SRC/Extensions.cs" <<'SEAM'

namespace KeePassRPC
{
    // BUILD COPY ONLY (tool/kprpc_golden/run.sh). Replaces the GUI marshalling of the main window for the
    // golden harness: BeginInvoke is recorded and not run; Invoke runs the delegate on the calling thread.
    public static class HarnessSeam
    {
        public static readonly System.Collections.Generic.List<string> Deferred = new System.Collections.Generic.List<string>();

        public static object Invoke(object window, System.Delegate method, params object[] args)
        {
            return method.DynamicInvoke(args);
        }

        public static System.IAsyncResult BeginInvoke(object window, System.Delegate method, params object[] args)
        {
            Deferred.Add(method.Method.Name);
            return null;
        }
    }
}
SEAM
for f in KeePassRPCService.cs KeePassRPCService.JSONRPC.cs KeePassRPCClient.cs IconConverter.cs; do
  sed -i -E 's/(KPRPC\._host|_host|host)\.MainWindow\.(Invoke|BeginInvoke)\(/HarnessSeam.\2(\1.MainWindow, /g' "$RPC_SRC/$f"
  if grep -n "MainWindow\.\(Invoke\|BeginInvoke\)(" "$RPC_SRC/$f" >/dev/null; then
    echo "seam patch incomplete in $f" >&2
    exit 1
  fi
done
{
  for f in KeePassRPCService.cs KeePassRPCService.JSONRPC.cs KeePassRPCClient.cs IconConverter.cs; do
    diff -u "$WORK/$f.orig" "$RPC_SRC/$f" || true
  done
  diff -u "$KEEPASSRPC_DIR/KeePassRPC/Extensions.cs" "$RPC_SRC/Extensions.cs" || true
} > "$WORK/build-seam.diff"
echo "build seam: $(grep -c '^+ .*HarnessSeam\.' "$WORK/build-seam.diff") call sites routed (see $WORK/build-seam.diff)"

# 3. Build KeePassRPC.dll (build copy) and the harness
( cd "$WORK/keepassrpc" && msbuild KeePassRPC/KeePassRPC.csproj /p:Configuration=Debug /p:PostBuildEvent= /v:minimal > "$WORK/msbuild.log" 2>&1 ) \
  || { tail -40 "$WORK/msbuild.log"; echo "msbuild failed (log: $WORK/msbuild.log)" >&2; exit 1; }
RPC_BIN="$RPC_SRC/bin/Debug"
[ -f "$RPC_BIN/KeePassRPC.dll" ] || { echo "KeePassRPC.dll was not built" >&2; exit 1; }

HARNESS_DIR="$WORK/harness"
mkdir -p "$HARNESS_DIR"
cp "$KEEPASS_DIR/KeePass.exe" "$HARNESS_DIR/"
cp "$RPC_BIN/KeePassRPC.dll" "$RPC_BIN/Jayrock.dll" "$RPC_BIN/Jayrock.Json.dll" "$RPC_BIN/DomainPublicSuffix.dll" "$RPC_BIN/Fleck2.dll" "$HARNESS_DIR/"
( cd "$HARNESS_DIR" && csc -nologo -out:Harness.exe \
    -nowarn:0168,0219,0414,0649,0169,0162 \
    -r:KeePass.exe -r:KeePassRPC.dll -r:Jayrock.dll -r:Jayrock.Json.dll -r:DomainPublicSuffix.dll -r:Fleck2.dll \
    -r:System.Windows.Forms.dll -r:System.Drawing.dll \
    "$HERE/Harness.cs" ) > "$WORK/csc.log" 2>&1 \
  || { cat "$WORK/csc.log"; echo "csc failed" >&2; exit 1; }

# 4. Run twice and compare
run_harness() {
  local out="$1"
  mkdir -p "$out"
  ( cd "$HARNESS_DIR" && mono Harness.exe "$out" "$KEEPASS_DIR" "$HARNESS_DIR" "$RPC_COMMIT" "$RPC_BRANCH" "$SUFFIX_LIST" ) \
    > "$out.log" 2>&1 || { tail -30 "$out.log"; echo "harness failed (log: $out.log)" >&2; exit 1; }
  tail -1 "$out.log"
}
run_harness "$WORK/run1"
run_harness "$WORK/run2"

diff -r "$WORK/run1/golden" "$WORK/run2/golden" > "$WORK/determinism.diff" \
  || { cat "$WORK/determinism.diff" | head -40; echo "golden output differs between two runs" >&2; exit 1; }
cmp -s "$WORK/run1/index.json" "$WORK/run2/index.json" || { echo "index.json differs between two runs" >&2; exit 1; }
cmp -s "$WORK/run1/fixtures/README.md" "$WORK/run2/fixtures/README.md" || { echo "fixture README differs between two runs" >&2; exit 1; }
echo "determinism: golden files, index.json and fixture README are identical across two runs"

# 5. Copy the first run into the repo
TEST_DIR="$REPO/test/kprpc"
mkdir -p "$TEST_DIR/fixtures" "$TEST_DIR/golden"
cp "$WORK/run1/fixtures/"*.kdbx "$WORK/run1/fixtures/README.md" "$TEST_DIR/fixtures/"
cp "$WORK/run1/kprpc_fixtures.g.dart" "$TEST_DIR/kprpc_fixtures.g.dart"
rm -f "$TEST_DIR/golden/"*.json
cp "$WORK/run1/golden/"*.json "$TEST_DIR/golden/"
cp "$WORK/run1/index.json" "$TEST_DIR/golden/index.json"

# 6. The Dart case lists, made from the index.json that was just copied
"$DART" "$HERE/generate_cases.dart"

echo "golden files: $(ls "$TEST_DIR/golden" | grep -c '\.json$') (including index.json)"
echo "written: $TEST_DIR/fixtures, $TEST_DIR/kprpc_fixtures.g.dart, $TEST_DIR/golden"
echo "temporary directory kept for inspection: $WORK"
