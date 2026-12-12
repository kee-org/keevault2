#!/usr/bin/env bash
# Native marketing captures on the iOS simulator (macOS only): the scenes that show something iOS draws, which the
# in-process renderer (test/marketing) cannot. Today that is the iPhone `search` scene with the software keyboard.
#
# Patrol 4 cannot take iOS screenshots (that support is in the unreleased 5.0), so this script takes them itself:
# integration_test/marketing_ios_test.dart drives the app and writes a request file at each capture point, and the
# watcher below answers with `xcrun simctl io <device> screenshot`. The result goes where the renderer's captures go:
# build/marketing/raw/kee-vault/<target>/<scene>.png.
#
# Usage:
#   tool/marketing/ios_native.sh [run]         # every native iOS scene (iphone_6_9/search)
#   tool/marketing/ios_native.sh run search    # named scenes only
#   tool/marketing/ios_native.sh shutdown      # shut the marketing simulator down
#   tool/marketing/ios_native.sh erase         # erase it (the next run starts from a fresh device)
#
# The simulator is a dedicated one, kv_marketing_iphone (iPhone 17 Pro Max: 440x956 points at 3x, so 1320x2868, the
# App Store's 6.9" size), created on the first run with the newest installed iOS runtime that supports it. It runs headless (Simulator.app
# is not opened), so no hardware keyboard is attached and iOS shows its own keyboard. Its status bar is set to 9:41 with
# full signal and battery, and its appearance to dark (the search scene is dark). The app's data on it is replaced on
# every run. MARKETING_IOS_DEVICE overrides the simulator's name, MARKETING_IOS_DEVICE_TYPE its device type.
#
# integration_test is added to dev_dependencies for the run only and pubspec.yaml, pubspec.lock and ios/Podfile.lock
# are restored afterwards, even on failure or Ctrl-C (as tool/marketing/patrol.sh does for Patrol). The demo data comes
# from kee-marketing, as for patrol.sh.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

if [ "$(uname)" != "Darwin" ]; then
  echo "ios_native: the iOS simulator needs macOS" >&2
  exit 1
fi

DEVICE_NAME="${MARKETING_IOS_DEVICE:-kv_marketing_iphone}"
DEVICE_TYPE="${MARKETING_IOS_DEVICE_TYPE:-com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro-Max}"
TARGET_ID="iphone_6_9"
EXPECTED_SIZE="1320x2868"
BUNDLE_ID="com.keevault.keevault.dev"
ALL_SCENES="search"

PUBSPEC="$ROOT/pubspec.yaml"
LOCK="$ROOT/pubspec.lock"
PODLOCK="$ROOT/ios/Podfile.lock"
BACKUP_DIR="$ROOT/.dart_tool/marketing/ios_native"
SYNC_DIR="$ROOT/build/marketing/ios_native_sync"
RAW_DIR="$ROOT/build/marketing/raw/kee-vault/$TARGET_ID"

if command -v fvm >/dev/null 2>&1 && [ -f "$ROOT/.fvmrc" ]; then
  FLUTTER=(fvm flutter)
else
  FLUTTER=(flutter)
fi

log() { echo "ios_native: $*"; }

# The UDID of the marketing simulator, created if it does not exist yet.
device_udid() {
  local udid
  udid=$(xcrun simctl list devices -j | python3 -c '
import json, sys
name = sys.argv[1]
for runtime, devices in json.load(sys.stdin)["devices"].items():
    for d in devices:
        if d["name"] == name and d.get("isAvailable", True):
            print(d["udid"]); sys.exit(0)
' "$DEVICE_NAME")
  if [ -z "$udid" ]; then
    # The newest installed runtime that can run the device type (not every runtime supports every device).
    local runtime
    runtime=$(xcrun simctl list runtimes -j | python3 -c '
import json, sys
kind = sys.argv[1]
ios = [r for r in json.load(sys.stdin)["runtimes"] if r.get("isAvailable") and r.get("platform") == "iOS"
       and any(d["identifier"] == kind for d in r.get("supportedDeviceTypes", []))]
print(ios[-1]["identifier"] if ios else "")
' "$DEVICE_TYPE")
    if [ -z "$runtime" ]; then
      echo "ios_native: no installed iOS runtime supports $DEVICE_TYPE (Xcode > Settings > Components)" >&2
      return 1
    fi
    udid=$(xcrun simctl create "$DEVICE_NAME" "$DEVICE_TYPE" "$runtime") || return 1
    log "created simulator $DEVICE_NAME ($udid) on $runtime" >&2
  fi
  echo "$udid"
}

prepare_device() {
  local udid="$1"
  xcrun simctl bootstatus "$udid" -b >/dev/null
  # The en_US region, so the status bar reads 9:41 as in the rendered images (24-hour regions such as en_GB show
  # 09:41 even with the override). Takes effect after a restart, so the first run restarts the simulator once.
  if [ "$(xcrun simctl spawn "$udid" defaults read -g AppleLocale 2>/dev/null)" != en_US ]; then
    xcrun simctl spawn "$udid" defaults write -g AppleLocale en_US
    xcrun simctl shutdown "$udid"
    xcrun simctl bootstatus "$udid" -b >/dev/null
  fi
  # As in the rendered images: 9:41, full signal and battery, no carrier name
  xcrun simctl status_bar "$udid" override --time 9:41 --dataNetwork wifi --wifiMode active --wifiBars 3 \
    --cellularMode active --cellularBars 4 --operatorName '' --batteryState discharging --batteryLevel 100
  xcrun simctl ui "$udid" appearance dark
  # A fresh install, so nothing from an earlier run (settings, a stored vault) is on screen
  xcrun simctl uninstall "$udid" "$BUNDLE_ID" 2>/dev/null || true
}

enable_integration_test() {
  mkdir -p "$BACKUP_DIR"
  # Back up once, so a second run after a crash never overwrites the originals with the modified files.
  for f in "$PUBSPEC" "$LOCK" "$PODLOCK"; do
    [ -f "$BACKUP_DIR/$(basename "$f")" ] || cp "$f" "$BACKUP_DIR/$(basename "$f")"
  done
  if ! grep -q '^  integration_test:' "$PUBSPEC"; then
    awk '{ print } /^dev_dependencies:/ { print "  integration_test:"; print "    sdk: flutter" }' "$PUBSPEC" > "$PUBSPEC.tmp"
    cat "$PUBSPEC.tmp" > "$PUBSPEC"
    rm -f "$PUBSPEC.tmp"
    log "integration_test added to dev_dependencies for this run"
  fi
}

restore() {
  local status=$?
  [ -n "${WATCHER_PID:-}" ] && kill "$WATCHER_PID" 2>/dev/null || true
  for f in "$PUBSPEC" "$LOCK" "$PODLOCK"; do
    if [ -f "$BACKUP_DIR/$(basename "$f")" ]; then
      cat "$BACKUP_DIR/$(basename "$f")" > "$f"
      rm -f "$BACKUP_DIR/$(basename "$f")"
    fi
  done
  log "pubspec.yaml, pubspec.lock and ios/Podfile.lock restored"
  "${FLUTTER[@]}" pub get >/dev/null || echo "ios_native: flutter pub get failed after restoring; run it by hand" >&2
  exit "$status"
}

# Answers each <scene>.request in the sync folder with a screenshot of the whole simulator screen.
watch_requests() {
  local udid="$1"
  while true; do
    for request in "$SYNC_DIR"/*.request; do
      [ -e "$request" ] || continue
      local scene
      scene=$(basename "$request" .request)
      local out="$RAW_DIR/$scene.png"
      # debug-* screenshots (what was on screen when a step timed out) stay in the sync folder
      case "$scene" in debug-*) out="$SYNC_DIR/$scene.png" ;; esac
      mkdir -p "$RAW_DIR"
      xcrun simctl io "$udid" screenshot --type=png "$out" >/dev/null 2>&1
      local size
      size=$(sips -g pixelWidth -g pixelHeight "$out" | awk '/pixel/ { print $2 }' | paste -sd x -)
      if [ "$size" != "$EXPECTED_SIZE" ]; then
        echo "ios_native: WARNING $out is $size, not $EXPECTED_SIZE (is $DEVICE_NAME a 6.9\" iPhone?)" >&2
      fi
      log "captured $TARGET_ID/$scene.png ($size)"
      rm -f "$request"
      touch "$SYNC_DIR/$scene.done"
    done
    sleep 0.2
  done
}

run() {
  local scenes="${*:-$ALL_SCENES}"
  scenes="${scenes// /,}"

  tool/marketing/patrol.sh generate-data

  local udid
  udid=$(device_udid) || exit 1
  log "simulator $DEVICE_NAME ($udid)"
  prepare_device "$udid"

  rm -rf "$SYNC_DIR"
  mkdir -p "$SYNC_DIR"

  trap restore EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  enable_integration_test
  "${FLUTTER[@]}" pub get >/dev/null

  watch_requests "$udid" &
  WATCHER_PID=$!

  # Tried twice: the app's first launch on a simulator that has just started sometimes never shows its first screen.
  local attempt
  for attempt in 1 2; do
    if "${FLUTTER[@]}" test integration_test/marketing_ios_test.dart -d "$udid" \
      --dart-define "MARKETING_CAPTURE_DIR=$SYNC_DIR" --dart-define "MARKETING_SCENES=$scenes"; then
      log "done: $RAW_DIR"
      return 0
    fi
    [ "$attempt" = 1 ] && log "the test failed; trying once more (debug screenshots, if any, are in $SYNC_DIR)"
  done
  return 1
}

case "${1:-run}" in
  run)
    shift || true
    run "$@"
    ;;
  shutdown)
    xcrun simctl shutdown "$(device_udid)" || true
    ;;
  erase)
    udid=$(device_udid)
    xcrun simctl shutdown "$udid" 2>/dev/null || true
    xcrun simctl erase "$udid"
    ;;
  *)
    echo "usage: $0 [run [scene...]] | shutdown | erase" >&2
    exit 2
    ;;
esac
