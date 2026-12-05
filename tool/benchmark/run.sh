#!/usr/bin/env bash
# Runs the vault performance benchmark (see tool/benchmark/README.md) and writes the results to a directory of .jsonl
# files plus results.md.
#
#   tool/benchmark/run.sh [-p platforms] [-s shapes] [-i iterations] [-w warmup] [-c scenarios] [-n changes]
#                         [-l label] [-b baseline] [-o out dir]
#
#   -p  Comma separated, default vm,js,wasm:
#         vm         ahead-of-time compiled, as the Android, iOS and desktop apps are (dart compile exe)
#         js, wasm   release builds as the web app's (dart2js -O4, dart2wasm -O2) in headless Chromium
#         test-vm, test-js, test-wasm   under `flutter test`, through the app's own vault storage, but compiled for
#                    testing, so slower than the apps
#   -s  Vault shapes: presets small, typical, large, huge (comma separated), or one custom shape such as
#       "entries=5000,history=10,notes=100"; separate several custom shapes with ';'. Default typical,large.
#   -i  Timed iterations per scenario (default 5); -w untimed warm-up iterations first (default 1)
#   -c  Only these scenarios, comma separated (default all; `dart run tool/benchmark/bin/vm.dart --help` lists them)
#   -n  Entries changed elsewhere for the reconcile scenario (default 10)
#   -l  Label for this run, such as an experiment's name (default: the git revision)
#   -b  A previous run's directory (or .jsonl file) to compare with
#   -o  Where to write (default build/benchmark/<label>-<time>)
#
# Environment: CHROME (default /snap/bin/chromium) for the web runs. The js and wasm runs use tool/e2e_web's
# puppeteer-core, so run `npm ci` in tool/e2e_web once first.
set -euo pipefail

REPO=$(cd "$(dirname "$0")/../.." && pwd)
cd "$REPO"

PLATFORMS=vm,js,wasm
SHAPES=typical,large
ITERATIONS=5
WARMUP=1
SCENARIOS=
CHANGES=10
LABEL=
BASELINE=
OUT=
usage() { sed -n '2,25p' "$0" | sed 's/^# \{0,1\}//'; }
while getopts "p:s:i:w:c:n:l:b:o:h" opt; do
  case $opt in
    p) PLATFORMS=$OPTARG ;;
    s) SHAPES=$OPTARG ;;
    i) ITERATIONS=$OPTARG ;;
    w) WARMUP=$OPTARG ;;
    c) SCENARIOS=$OPTARG ;;
    n) CHANGES=$OPTARG ;;
    l) LABEL=$OPTARG ;;
    b) BASELINE=$OPTARG ;;
    o) OUT=$OPTARG ;;
    h) usage; exit 0 ;;
    *) usage; exit 2 ;;
  esac
done

if command -v fvm >/dev/null 2>&1 && [ -f .fvmrc ]; then
  DART=(fvm dart)
  FLUTTER=(fvm flutter)
else
  DART=(dart)
  FLUTTER=(flutter)
fi
export CHROME=${CHROME:-/snap/bin/chromium}
export CHROME_EXECUTABLE=${CHROME_EXECUTABLE:-$CHROME}

REVISION=$(git rev-parse --short HEAD)$(git diff --quiet HEAD -- lib pubspec.lock tool/benchmark || echo '+changes')
LABEL=${LABEL:-$REVISION}
OUT=${OUT:-build/benchmark/${LABEL//[^A-Za-z0-9._+-]/_}-$(date +%Y%m%d-%H%M%S)}
BUILD="$OUT/build"
mkdir -p "$BUILD"
echo "Revision $REVISION, label '$LABEL', results in $OUT"

ARGS=("shapes=$SHAPES" "iterations=$ITERATIONS" "warmup=$WARMUP" "scenarios=$SCENARIOS" "changes=$CHANGES" "label=$LABEL")
DEFINES=()
for arg in "${ARGS[@]}"; do
  key=${arg%%=*}
  DEFINES+=("--dart-define=BENCH_${key^^}=${arg#*=}")
done

# Keeps the BENCH lines of a run's output (without the prefix) as .jsonl
# (the web runs of flutter test print every line twice, so exact repeats are dropped)
collect() { grep -o 'BENCH {.*' | sed 's/^BENCH //' | awk '!seen[$0]++' > "$1"; [ -s "$1" ] || { echo "No results in $1" >&2; return 1; }; }

WEB_COMPILERS=()
for platform in ${PLATFORMS//,/ }; do
  case $platform in
    vm)
      echo "== vm (ahead of time)"
      "${DART[@]}" compile exe tool/benchmark/bin/vm.dart -o "$BUILD/vm_benchmark" >/dev/null
      "$BUILD/vm_benchmark" "${ARGS[@]}" mode=release | collect "$OUT/vm.jsonl"
      ;;
    js | wasm)
      WEB_COMPILERS+=("$platform")
      ;;
    test-vm | test-js | test-wasm)
      echo "== $platform (flutter test)"
      TEST_ARGS=()
      [ "$platform" != test-vm ] && TEST_ARGS+=(--platform chrome)
      [ "$platform" = test-wasm ] && TEST_ARGS+=(--wasm)
      "${FLUTTER[@]}" test test/benchmark/vault_benchmark.dart "${TEST_ARGS[@]}" "${DEFINES[@]}" \
        --timeout none -r expanded 2>&1 | tee "$BUILD/$platform.log" | grep --line-buffered '^# \|BENCH {' \
        | sed -u 's/"shapeSpec":{[^}]*},//' || true
      collect "$OUT/$platform.jsonl" < "$BUILD/$platform.log"
      ;;
    *)
      echo "Unknown platform $platform" >&2
      exit 2
      ;;
  esac
done

if [ ${#WEB_COMPILERS[@]} -gt 0 ]; then
  WEB="$BUILD/web"
  mkdir -p "$WEB"
  cp tool/benchmark/web/index.html "$WEB/"
  for compiler in "${WEB_COMPILERS[@]}"; do
    echo "== $compiler (release build)"
    if [ "$compiler" = js ]; then
      "${DART[@]}" compile js -O4 tool/benchmark/web/main.dart -o "$WEB/main.js" >/dev/null
    else
      "${DART[@]}" compile wasm -O2 tool/benchmark/web/main.dart -o "$WEB/main.wasm" >/dev/null
    fi
  done
  QUERY=$(node -e 'const q = new URLSearchParams(); for (const a of process.argv.slice(1)) { const i = a.indexOf("="); q.set(a.slice(0, i), a.slice(i + 1)); } console.log(q.toString())' "${ARGS[@]}")
  COMPILERS=$(IFS=,; echo "${WEB_COMPILERS[*]}")
  # A failed or partial web run still reports what it measured
  node tool/benchmark/web/run_web.js "$WEB" "$COMPILERS" "$QUERY" "$OUT" || echo "Some web runs failed; see above" >&2
fi

REPORT=("${DART[@]}" run tool/benchmark/report.dart "$OUT")
[ -n "$BASELINE" ] && REPORT+=(--baseline "$BASELINE")
"${REPORT[@]}" | tee "$OUT/results.md"
echo "Results: $OUT/results.md"
