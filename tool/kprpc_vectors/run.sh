#!/usr/bin/env bash
# Regenerates the KeePassRPC interop vectors:
#   test/kprpc/vectors/srp_vectors.json    (the vectors; see test/kprpc/vectors/README.md)
#   test/kprpc/kprpc_vectors.g.dart        (the same JSON as a Dart constant for browser tests)
#
# Steps (all randomness is fixed; see README.md):
#   1. build a copy of the keepassrpc server (KeePassRPC.dll, msbuild Debug) in $TMPDIR and compile the C# harness
#   2. TypeScript: bundle gen_vectors.ts with the browser-addon's esbuild and write the fixed inputs
#   3. C# server side: the server's SRP B/s/password and key-challenge sc (server1)
#   4. TypeScript client side: the extension's real kprpcClient/SRPc/encrypt code (client)
#   5. C# verification: real SRP, key challenge, ReceiveMessage error paths (including the pairing throttle, expired
#      pairings and the socket closing after a failed pairing step), Decrypt/Encrypt (verify)
#   6. TypeScript finalize: re-runs the client flows against the C# results, node:crypto checks, writes files
#
# Environment: BROWSER_ADDON, KEEPASSRPC_DIR
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
ADDON="${BROWSER_ADDON}"
KPRPC="${KEEPASSRPC_DIR}"
WORK="${TMPDIR:-/tmp}/kprpc_vectors_work"
export BROWSER_ADDON="$ADDON"

ADDON_COMMIT="$(git -C "$ADDON" rev-parse --short HEAD 2>/dev/null || echo unknown)"
KEEPASSRPC_COMMIT="$(git -C "$KPRPC" rev-parse --short HEAD 2>/dev/null || echo unknown)"
# Uncommitted changes in the checkout are built too, so the recorded commit says so.
if [ -n "$(git -C "$KPRPC" status --porcelain 2>/dev/null)" ]; then KEEPASSRPC_COMMIT="${KEEPASSRPC_COMMIT}+uncommitted"; fi
export ADDON_COMMIT KEEPASSRPC_COMMIT

ESBUILD="$ADDON/node_modules/esbuild/lib/main.js"
[ -f "$ESBUILD" ] || { echo "esbuild not found in $ADDON/node_modules (run npm install in browser-addon yourself)"; exit 1; }
for tool in node mono csc msbuild rsync; do
    command -v "$tool" >/dev/null || { echo "missing tool: $tool"; exit 1; }
done

mkdir -p "$WORK/run"
echo "== 1. build KeePassRPC.dll copy and the C# harness"
rsync -a --delete --exclude .git "$KPRPC/" "$WORK/keepassrpc/"
(cd "$WORK/keepassrpc" && msbuild KeePassRPC/KeePassRPC.csproj /p:Configuration=Debug /p:PostBuildEvent= /p:home="$HOME" /v:minimal > "$WORK/msbuild.log" 2>&1) \
    || { tail -30 "$WORK/msbuild.log"; exit 1; }
DLL_DIR="$WORK/keepassrpc/KeePassRPC/bin/Debug"
cp "$DLL_DIR"/KeePassRPC.dll "$DLL_DIR"/Jayrock.dll "$DLL_DIR"/Jayrock.Json.dll "$DLL_DIR"/Fleck2.dll \
   "$DLL_DIR"/DomainPublicSuffix.dll "$DLL_DIR"/KeePass.exe "$DLL_DIR"/KeePass.XmlSerializers.dll "$WORK/run/"
D="$DLL_DIR"
csc -nologo -target:exe -out:"$WORK/run/KprpcVectorHarness.exe" \
    -r:"$D/KeePassRPC.dll" -r:"$D/Jayrock.Json.dll" -r:"$D/Fleck2.dll" "$HERE/csharp/KprpcVectorHarness.cs"

echo "== 2. bundle the TypeScript generator and write the fixed inputs"
node "$HERE/bundle.mjs" "$HERE/gen_vectors.ts" "$WORK/gen.mjs"
node "$WORK/gen.mjs" search 2>/dev/null | sed 's/^/   search: /' || true
node "$WORK/gen.mjs" inputs "$WORK/inputs.json" 2>/dev/null

echo "== 3. C# server side (server1)"
(cd "$WORK/run" && KEEPASSRPC_COMMIT="$KEEPASSRPC_COMMIT" mono KprpcVectorHarness.exe server1 "$WORK/inputs.json" "$WORK/server1.json")

echo "== 4. TypeScript client side (extension code)"
node "$WORK/gen.mjs" client "$WORK/inputs.json" "$WORK/server1.json" "$WORK/client.json" 2>/dev/null

echo "== 5. C# verification"
(cd "$WORK/run" && KEEPASSRPC_COMMIT="$KEEPASSRPC_COMMIT" mono KprpcVectorHarness.exe verify "$WORK/inputs.json" "$WORK/server1.json" "$WORK/client.json" "$WORK/csharp.json")

echo "== 6. TypeScript finalize and write outputs"
mkdir -p "$REPO/test/kprpc/vectors"
node "$WORK/gen.mjs" finalize "$WORK/inputs.json" "$WORK/server1.json" "$WORK/client.json" "$WORK/csharp.json" \
    "$REPO/test/kprpc/vectors/srp_vectors.json" "$REPO/test/kprpc/kprpc_vectors.g.dart" 2>/dev/null
echo "wrote $REPO/test/kprpc/vectors/srp_vectors.json"
echo "wrote $REPO/test/kprpc/kprpc_vectors.g.dart"
