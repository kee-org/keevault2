#!/usr/bin/env bash
# Runs Patrol tests for the marketing screenshots and videos.
#
# Patrol stays commented out in pubspec.yaml (`#patrol: ^4.12.0` under dev_dependencies) because
# https://github.com/leancodepl/patrol/issues/681 is still open: a dev dependency with native code
# gets built into release apps. This script turns the dependency on for one run and turns it off
# again afterwards, so it cannot be committed by mistake.
#
# Usage:
#   tool/marketing/patrol.sh enable                 # uncomment patrol, backup pubspec.lock, flutter pub get
#   tool/marketing/patrol.sh disable                # comment patrol out again, restore pubspec.lock
#   tool/marketing/patrol.sh run <test file> [args] # generate-data, enable, patrol test --target <file> [args], disable
#   tool/marketing/patrol.sh generate-data          # only write integration_test/marketing_demo_data.g.dart
#
# The marketing vault is built on the device from the demo data, which lives outside this repository
# (kee-marketing, private). `run` and `generate-data` embed it as integration_test/marketing_demo_data.g.dart
# (git-ignored) from $MARKETING_DEMO_DATA, or ../kee-marketing/demo_data.json next to this repository.
#
# Examples:
#   tool/marketing/patrol.sh run integration_test/marketing_test.dart --record-video
#   tool/marketing/patrol.sh run integration_test/marketing_test.dart -d emulator-5554
#
# `run` disables the dependency on exit, including failures and Ctrl-C. Run `disable` by hand if a
# run was killed in a way that skipped it (for example, the machine lost power).
# The lock backup lives in .dart_tool/ (git-ignored). pubspec.yaml must still be checked before commit:
# tool/marketing/check_patrol_disabled.sh

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

PUBSPEC="$ROOT/pubspec.yaml"
LOCK="$ROOT/pubspec.lock"
BACKUP_DIR="$ROOT/.dart_tool/marketing"
BACKUP_LOCK="$BACKUP_DIR/pubspec.lock.before-patrol"
# Patrol's Android host test. It is committed commented out because it cannot compile without the patrol dependency.
HOST_TEST="$ROOT/android/app/src/androidTest/java/com/keevault/keevault/MainActivityTest.java"
BACKUP_HOST_TEST="$BACKUP_DIR/MainActivityTest.java.before-patrol"
# The demo data: $MARKETING_DEMO_DATA, or kee-marketing next to this repository, or one level up (the Linux layout).
if [ -n "${MARKETING_DEMO_DATA:-}" ]; then
  DEMO_DATA_SRC="$MARKETING_DEMO_DATA"
elif [ -f "$ROOT/../kee-marketing/demo_data.json" ]; then
  DEMO_DATA_SRC="$(cd "$ROOT/.." && pwd)/kee-marketing/demo_data.json"
else
  DEMO_DATA_SRC="$(cd "$ROOT/../.." && pwd)/kee-marketing/demo_data.json"
fi
DEMO_DATA_GEN="$ROOT/integration_test/marketing_demo_data.g.dart"

# Flutter comes from FVM when it is set up (.fvmrc pins the version).
if command -v fvm >/dev/null 2>&1 && [ -f "$ROOT/.fvmrc" ]; then
  FLUTTER=(fvm flutter)
  # patrol_cli runs `flutter` from PATH unless told otherwise, which may be a different version from .fvmrc's.
  export PATROL_FLUTTER_COMMAND="${PATROL_FLUTTER_COMMAND:-fvm flutter}"
else
  FLUTTER=(flutter)
fi
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Android/Sdk}"

# In-place edit that works with both GNU and BSD (macOS) sed: sed -i takes different arguments on each.
sed_in_place() {
  local expr="$1" file="$2"
  sed "$expr" "$file" > "$file.tmp" && cat "$file.tmp" > "$file" && rm -f "$file.tmp"
}

# Matches the commented dependency line exactly: two spaces, #patrol:, a version constraint.
COMMENTED_RE='^  #patrol: '
ENABLED_RE='^  patrol: '

enable_patrol() {
  mkdir -p "$BACKUP_DIR"
  if grep -q "$COMMENTED_RE" "$PUBSPEC"; then
    # Back up the lock only the first time, so a second `enable` never overwrites the original.
    if [ ! -f "$BACKUP_LOCK" ]; then
      cp "$LOCK" "$BACKUP_LOCK"
    fi
    sed_in_place "s/$COMMENTED_RE/  patrol: /" "$PUBSPEC"
    echo "patrol: enabled in pubspec.yaml"
    if [ ! -f "$BACKUP_HOST_TEST" ]; then
      cp "$HOST_TEST" "$BACKUP_HOST_TEST"
    fi
    sed_in_place 's|^//||' "$HOST_TEST"
    echo "patrol: Android host test (MainActivityTest.java) uncommented"
  elif grep -q "$ENABLED_RE" "$PUBSPEC"; then
    echo "patrol: already enabled in pubspec.yaml"
  else
    echo "patrol: no patrol dependency line found in pubspec.yaml" >&2
    return 1
  fi
  "${FLUTTER[@]}" pub get
}

disable_patrol() {
  if grep -q "$ENABLED_RE" "$PUBSPEC"; then
    sed_in_place "s/^  patrol: /  #patrol: /" "$PUBSPEC"
    echo "patrol: disabled in pubspec.yaml"
  fi
  if [ -f "$BACKUP_HOST_TEST" ]; then
    cp "$BACKUP_HOST_TEST" "$HOST_TEST"
    rm -f "$BACKUP_HOST_TEST"
    echo "patrol: Android host test restored (commented out)"
  fi
  if [ -f "$BACKUP_LOCK" ]; then
    cp "$BACKUP_LOCK" "$LOCK"
    rm -f "$BACKUP_LOCK"
    echo "patrol: pubspec.lock restored from backup"
  else
    echo "patrol: no pubspec.lock backup found, pubspec.lock left as it is" >&2
  fi
}

generate_demo_data() {
  if [ ! -f "$DEMO_DATA_SRC" ]; then
    echo "patrol: demo data not found at $DEMO_DATA_SRC (set MARKETING_DEMO_DATA)" >&2
    return 1
  fi
  # The JSON is embedded as a raw string, which ends at the first '''.
  if grep -q "'''" "$DEMO_DATA_SRC"; then
    echo "patrol: $DEMO_DATA_SRC contains ''' and cannot be embedded" >&2
    return 1
  fi
  {
    echo "// GENERATED by tool/marketing/patrol.sh from the marketing demo data. Do not edit."
    echo "// Git-ignored: the data is private to kee-marketing."
    echo "const String marketingDemoDataJson = r'''"
    cat "$DEMO_DATA_SRC"
    printf "\n''';\n"
  } > "$DEMO_DATA_GEN.tmp"
  mv "$DEMO_DATA_GEN.tmp" "$DEMO_DATA_GEN"
  echo "patrol: wrote $DEMO_DATA_GEN from $DEMO_DATA_SRC"
}

run_patrol() {
  if [ "$#" -lt 1 ]; then
    echo "usage: $0 run <test file> [extra patrol test args]" >&2
    exit 2
  fi
  local test_file="$1"
  shift

  # Restore on any exit, including Ctrl-C and SIGTERM (exit turns the signals into a normal exit).
  trap disable_patrol EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM

  generate_demo_data
  enable_patrol
  if ! command -v patrol >/dev/null 2>&1; then
    echo "patrol: patrol_cli not found. Install it with: dart pub global activate patrol_cli 4.10.0" >&2
    exit 1
  fi
  # --no-label: no test-name banner drawn over the app (these runs make marketing screenshots).
  patrol test --no-label --target "$test_file" "$@"
}

case "${1:-}" in
  enable)
    enable_patrol
    ;;
  generate-data)
    generate_demo_data
    ;;
  disable)
    disable_patrol
    ;;
  run)
    shift
    run_patrol "$@"
    ;;
  *)
    echo "usage: $0 enable|disable|run <test file> [extra patrol test args]" >&2
    exit 2
    ;;
esac
