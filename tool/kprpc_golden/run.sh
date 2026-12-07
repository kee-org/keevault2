#!/usr/bin/env bash
#
# Regenerates the KeePassRPC golden fixtures (K0 contract fixtures) for Kee Vault 2.
#
# What it produces, in the keevault2 repo:
#   test/kprpc/fixtures/kprpc-main.kdbx, kprpc-overrides.kdbx, kprpc-leakstatus.kdbx, kprpc-passkeys.kdbx
#                                                             fixture vaults (KDBX 4.1, AES KDF, 100 rounds)
#   test/kprpc/fixtures/README.md                             every fixture entry, its UUID and what it tests
#   test/kprpc/golden/*.json, *.state.json, index.json        exact KeePassRPC JSON-RPC responses (and stored state)
#   test/kprpc/golden/README.md                               hand-written: DTO v2 typings vs C# output (not generated)
#   test/kprpc/kprpc_fixtures.g.dart                          base64 of the vaults, the password and every golden
#                                                             (written by generate_cases.dart from the files above)
#   test/kprpc/service/golden_cases.g.dart,
#     test/kprpc/dto/golden_write_params.dart,
#     test/kprpc/matching/find_entries_cases.g.dart           the case lists the Dart tests read, made from index.json
#                                                             by tool/kprpc_golden/generate_cases.dart (step 6)
#
# How it works:
#   1. Copies the KeePassRPC source tree (without .git) into a temporary directory under $TMPDIR. The repository
#      itself is only read. The tree is the working tree, or, with KEEPASSRPC_REF, the content of that git ref
#      (git archive: nothing is checked out in the repository).
#   2. Patches the BUILD COPY (never the repo) so that KeePassRPC's GUI marshalling calls (MainWindow.Invoke and
#      BeginInvoke, which are not virtual and cannot be intercepted from outside) call KeePassRPC.HarnessSeam. The
#      passkey writes (KeePassRPCService.Passkeys.cs, when the file exists) run their UI-thread work at once and
#      their save succeeds in memory. The seam is appended to Extensions.cs in the build copy. A diff of the patch
#      is kept in the temp dir.
#   3. Builds KeePassRPC.dll from the build copy with msbuild (post-build copy skipped) and compiles
#      tool/kprpc_golden/Harness.cs with csc against KeePass.exe, KeePassRPC.dll and its dependencies.
#   4. For each case set (base, and passkeys when KEEPASSRPC_PASSKEYS_REF is set): runs the harness TWICE into two
#      temporary output directories and requires the golden files, index.json and the fixture README to be identical.
#      (The .kdbx bytes differ between runs because KeePassLib uses fresh random seeds and IVs; the logical content
#      does not.)
#   5. Copies the base run into the repo: the fixture vaults, the fixture README, and test/kprpc/golden/*.json and
#      index.json (golden/README.md is kept). With the passkeys set, its golden files are copied in too.
#   6. Runs tool/kprpc_golden/generate_cases.dart: merges the passkeys index into test/kprpc/golden/index.json (when
#      there is one), then writes kprpc_fixtures.g.dart and the three Dart case lists from the index.json and files.
#
# The harness creates each fixture with KeePassLib, saves it, and re-opens a fresh copy from disk for every request.
# Every request goes through KeePassRPC's own KprpcJsonRpcDispatcher (Jayrock), so the golden bytes are the wire
# output. Random values that KeePassRPC itself generates (field UUIDs of v1-converted configs, uniqueID and icon
# UUIDs of entries created by AddEntry, and the passkey credential ids, keys and entry uuids) are replaced by
# <random-N> in the order they first appear; index.json "normalisation" and "passkeyNormalisation" say so. See the
# header comment of Harness.cs for every stub and environment setting.
#
# Which KeePassRPC the goldens come from: index.json "keepassrpc" (the base set) and "keepassrpcPasskeys" (the
# passkey set) record the branch, commit and plugin version, read from git and from the plugin itself. The committed
# base goldens come from feature/dto-v2-r2 at 54dd3fb (Version 2.1.0). Reproduce them with
#   KEEPASSRPC_REF=feature/dto-v2-r2@54dd3fb
# feature/passkeys-wip does not reproduce them (its IconConverter and DTO code differ: the icon PNG bytes and some find
# replies change), so the passkey set is recorded from it separately, with
#   KEEPASSRPC_PASSKEYS_REF=feature/passkeys-wip
#
# Rerun (after changing the fixtures or the harness):
#   KEEPASSRPC_DIR=/path/to/keepassrpc KEEPASSRPC_REF=feature/dto-v2-r2@54dd3fb KEEPASSRPC_PASSKEYS_REF=feature/passkeys-wip tool/kprpc_golden/run.sh
# Required environment:
#   KEEPASSRPC_DIR    a KeePassRPC checkout (read only: the script builds a copy)
# Optional environment:
#   KEEPASSRPC_REF           a git ref of KEEPASSRPC_DIR for the base set (default: the working tree, as before)
#   KEEPASSRPC_PASSKEYS_REF  a git ref of KEEPASSRPC_DIR for the passkey set (default: none, no passkey goldens)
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

for tool in msbuild csc mono rsync; do
  command -v "$tool" >/dev/null || { echo "missing tool: $tool" >&2; exit 1; }
done
command -v "$DART" >/dev/null || { echo "missing tool: $DART (set DART to the Dart SDK binary)" >&2; exit 1; }
[ -f "$KEEPASS_DIR/KeePass.exe" ] || { echo "KeePass.exe not found in $KEEPASS_DIR" >&2; exit 1; }
[ -f "$SUFFIX_LIST" ] || { echo "public suffix list not found: $SUFFIX_LIST" >&2; exit 1; }

# The source of one case set: a directory to copy, its commit and its branch label.
# Usage: source_of <set> <ref-or-empty>. Sets SRC_DIR, SRC_COMMIT, SRC_BRANCH.
source_of() {
  local ref="$2"
  if [ -z "$ref" ]; then
    # The working tree, as before. Uncommitted changes in the checkout are built too, so the recorded commit says so.
    SRC_DIR="$KEEPASSRPC_DIR"
    SRC_COMMIT="$(git -C "$KEEPASSRPC_DIR" rev-parse --short HEAD)"
    if [ -n "$(git -C "$KEEPASSRPC_DIR" status --porcelain 2>/dev/null)" ]; then SRC_COMMIT="${SRC_COMMIT}+uncommitted"; fi
    SRC_BRANCH="$(git -C "$KEEPASSRPC_DIR" rev-parse --abbrev-ref HEAD)"
  else
    # REF is a commit or a branch, or LABEL@COMMIT to record a branch name with the commit the goldens come from
    SRC_DIR=""
    local commit="$ref" label="$ref"
    if [[ "$ref" == *@* ]]; then label="${ref%@*}"; commit="${ref##*@}"; fi
    SRC_COMMIT="$(git -C "$KEEPASSRPC_DIR" rev-parse --short "$commit^{commit}")"
    SRC_BRANCH="$label"
    SRC_REV="$commit"
  fi
}

# Builds KeePassRPC.dll and the harness for one case set, in $WORK/<set>.
# Usage: build_set <set> <ref-or-empty>
build_set() {
  local set="$1" ref="$2"
  local dir="$WORK/$set"
  local rpc_src="$dir/keepassrpc/KeePassRPC"
  source_of "$set" "$ref"
  echo "[$set] KeePassRPC: $SRC_BRANCH @ $SRC_COMMIT"
  mkdir -p "$dir/keepassrpc"
  if [ -n "$SRC_DIR" ]; then
    rsync -a --exclude .git "$SRC_DIR/" "$dir/keepassrpc/"
  else
    git -C "$KEEPASSRPC_DIR" archive --format=tar "$SRC_REV" | tar -x -C "$dir/keepassrpc"
  fi

  # The seam: GUI marshalling goes through KeePassRPC.HarnessSeam (build copy only)
  local files="KeePassRPCService.cs KeePassRPCService.JSONRPC.cs KeePassRPCClient.cs IconConverter.cs"
  for f in $files; do
    cp "$rpc_src/$f" "$dir/$f.orig"
  done
  [ -f "$rpc_src/KeePassRPCService.Passkeys.cs" ] && cp "$rpc_src/KeePassRPCService.Passkeys.cs" "$dir/KeePassRPCService.Passkeys.cs.orig"
  cp "$rpc_src/Extensions.cs" "$dir/Extensions.cs.orig"
  cat >> "$rpc_src/Extensions.cs" <<'SEAM'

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

        // Passkey writes (KeePassRPCService.Passkeys.cs) need their UI-thread work to run, or the write is abandoned.
        // The work runs at once, on this thread. The save then succeeds in memory: the database is marked unmodified,
        // which is what a successful save does, and nothing is written to disk. The UI refresh does nothing.
        public static void PasskeyRun(object window, System.Delegate method, params object[] args)
        {
            method.DynamicInvoke(args);
        }

        // The database the saver names is marked saved. (The saver's own active-document switch is a no-op here: setting
        // it throws on the harness's document manager, which has no window behind it.)
        public static bool PasskeyFileSave(object window, KeePassLib.PwDatabase database, bool saveAs)
        {
            if (database == null)
                return false;
            database.Modified = false;
            return true;
        }

        public static void PasskeyActivate(object documents, object document)
        {
        }

        public static void PasskeyUpdateUI(object window, params object[] args)
        {
        }
    }
}
SEAM
  for f in $files; do
    sed -i -E 's/(KPRPC\._host|_host|host)\.MainWindow\.(Invoke|BeginInvoke)\(/HarnessSeam.\2(\1.MainWindow, /g' "$rpc_src/$f"
    if grep -n "MainWindow\.\(Invoke\|BeginInvoke\)(" "$rpc_src/$f" >/dev/null; then
      echo "seam patch incomplete in $f" >&2
      exit 1
    fi
  done
  if [ -f "$rpc_src/KeePassRPCService.Passkeys.cs" ]; then
    local pk="$rpc_src/KeePassRPCService.Passkeys.cs"
    sed -i -E 's/_host\.MainWindow\.BeginInvoke\(/HarnessSeam.PasskeyRun(_host.MainWindow, /g; s/_host\.MainWindow\.UIFileSave\(/HarnessSeam.PasskeyFileSave(_host.MainWindow, database, /g; s/_host\.MainWindow\.UpdateUI\(/HarnessSeam.PasskeyUpdateUI(_host.MainWindow, /g; s/documents\.ActiveDocument = (document|previous);/HarnessSeam.PasskeyActivate(documents, \1);/g' "$pk"
    if grep -n "MainWindow\.\(Invoke\|BeginInvoke\|UIFileSave\|UpdateUI\)(\|documents\.ActiveDocument = " "$pk" >/dev/null; then
      echo "seam patch incomplete in KeePassRPCService.Passkeys.cs" >&2
      exit 1
    fi
  fi
  {
    for f in $files; do
      diff -u "$dir/$f.orig" "$rpc_src/$f" || true
    done
    [ -f "$dir/KeePassRPCService.Passkeys.cs.orig" ] && diff -u "$dir/KeePassRPCService.Passkeys.cs.orig" "$rpc_src/KeePassRPCService.Passkeys.cs" || true
    diff -u "$dir/Extensions.cs.orig" "$rpc_src/Extensions.cs" || true
  } > "$dir/build-seam.diff"
  echo "[$set] build seam: $(grep -c '^+ .*HarnessSeam\.' "$dir/build-seam.diff") call sites routed (see $dir/build-seam.diff)"

  ( cd "$dir/keepassrpc" && msbuild KeePassRPC/KeePassRPC.csproj /p:Configuration=Debug /p:PostBuildEvent= /v:minimal > "$dir/msbuild.log" 2>&1 ) \
    || { tail -40 "$dir/msbuild.log"; echo "msbuild failed (log: $dir/msbuild.log)" >&2; exit 1; }
  local rpc_bin="$rpc_src/bin/Debug"
  [ -f "$rpc_bin/KeePassRPC.dll" ] || { echo "KeePassRPC.dll was not built" >&2; exit 1; }

  local harness_dir="$dir/harness"
  mkdir -p "$harness_dir"
  cp "$KEEPASS_DIR/KeePass.exe" "$harness_dir/"
  cp "$rpc_bin/KeePassRPC.dll" "$rpc_bin/Jayrock.dll" "$rpc_bin/Jayrock.Json.dll" "$rpc_bin/DomainPublicSuffix.dll" "$rpc_bin/Fleck2.dll" "$harness_dir/"
  # The passkey code (KeePassRPC 2.1+ on the passkeys branch) uses BouncyCastle at run time. Without this file the
  # passkey self-test fails, and the server answers PASSKEY_DISABLED to every passkey call.
  if [ -f "$rpc_bin/BouncyCastle.Cryptography.dll" ]; then cp "$rpc_bin/BouncyCastle.Cryptography.dll" "$harness_dir/"; fi
  ( cd "$harness_dir" && csc -nologo -out:Harness.exe \
      -nowarn:0168,0219,0414,0649,0169,0162 \
      -r:KeePass.exe -r:KeePassRPC.dll -r:Jayrock.dll -r:Jayrock.Json.dll -r:DomainPublicSuffix.dll -r:Fleck2.dll \
      -r:System.Windows.Forms.dll -r:System.Drawing.dll \
      "$HERE/Harness.cs" ) > "$dir/csc.log" 2>&1 \
    || { cat "$dir/csc.log"; echo "csc failed" >&2; exit 1; }
}

# Runs the harness of one set once. Usage: run_harness <set> <out>
run_harness() {
  local set="$1" out="$2"
  local dir="$WORK/$set"
  mkdir -p "$out"
  ( cd "$dir/harness" && mono Harness.exe "$out" "$KEEPASS_DIR" "$dir/harness" "$RPC_COMMIT" "$RPC_BRANCH" "$SUFFIX_LIST" "$set" ) \
    > "$out.log" 2>&1 || { tail -30 "$out.log"; echo "harness failed (log: $out.log)" >&2; exit 1; }
  tail -1 "$out.log"
}

# Runs one set twice and requires identical output. Usage: run_twice <set>
run_twice() {
  local set="$1"
  run_harness "$set" "$WORK/$set/run1"
  run_harness "$set" "$WORK/$set/run2"
  diff -r "$WORK/$set/run1/golden" "$WORK/$set/run2/golden" > "$WORK/$set/determinism.diff" \
    || { head -40 "$WORK/$set/determinism.diff"; echo "[$set] golden output differs between two runs" >&2; exit 1; }
  cmp -s "$WORK/$set/run1/index.json" "$WORK/$set/run2/index.json" || { echo "[$set] index.json differs between two runs" >&2; exit 1; }
  cmp -s "$WORK/$set/run1/fixtures/README.md" "$WORK/$set/run2/fixtures/README.md" || { echo "[$set] fixture README differs between two runs" >&2; exit 1; }
  echo "[$set] determinism: golden files, index.json and fixture README are identical across two runs"
}

# Base set: the repository's existing goldens. The working tree unless KEEPASSRPC_REF names a ref.
build_set base "${KEEPASSRPC_REF:-}"
RPC_COMMIT="$SRC_COMMIT"; RPC_BRANCH="$SRC_BRANCH"
run_twice base

# Passkey set (optional): recorded from its own ref
PASSKEYS_RUN=""
if [ -n "${KEEPASSRPC_PASSKEYS_REF:-}" ]; then
  build_set passkeys "$KEEPASSRPC_PASSKEYS_REF"
  RPC_COMMIT="$SRC_COMMIT"; RPC_BRANCH="$SRC_BRANCH"
  run_twice passkeys
  PASSKEYS_RUN="$WORK/passkeys/run1"
fi

# Copy the base run into the repo. Only test/kprpc/golden/*.json and index.json are replaced; golden/README.md is kept.
TEST_DIR="$REPO/test/kprpc"
mkdir -p "$TEST_DIR/fixtures" "$TEST_DIR/golden"
cp "$WORK/base/run1/fixtures/"*.kdbx "$WORK/base/run1/fixtures/README.md" "$TEST_DIR/fixtures/"
rm -f "$TEST_DIR/golden/"*.json
cp "$WORK/base/run1/golden/"*.json "$TEST_DIR/golden/"
cp "$WORK/base/run1/index.json" "$TEST_DIR/golden/index.json"
if [ -n "$PASSKEYS_RUN" ]; then
  cp "$PASSKEYS_RUN/golden/"*.json "$TEST_DIR/golden/"
fi

# The Dart files: the passkeys index is merged into golden/index.json, then the Dart case lists and fixtures are written
if [ -n "$PASSKEYS_RUN" ]; then
  "$DART" "$HERE/generate_cases.dart" --passkeys-index "$PASSKEYS_RUN/index.json"
else
  "$DART" "$HERE/generate_cases.dart"
fi

echo "golden files: $(ls "$TEST_DIR/golden" | grep -c '\.json$') (including index.json)"
echo "written: $TEST_DIR/fixtures, $TEST_DIR/kprpc_fixtures.g.dart, $TEST_DIR/golden"
echo "temporary directory kept for inspection: $WORK"
