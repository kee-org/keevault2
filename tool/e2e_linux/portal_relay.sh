#!/usr/bin/env bash
# Checks that the protected Linux release build (linux/runner/process_hardening.cc) keeps other programs out and still works
# with the desktop portal through its relay (linux/runner/portal_relay_main.cc). Uses a PRIVATE X server, session bus,
# runtime directory and HOME, so that nothing touches the desktop session of whoever runs it.
#
#   tool/build_desktop.sh linux beta && tool/e2e_linux/portal_relay.sh
#
# Environment: XVFB, BUNDLE and TITLE as for run.sh, FLUTTER (default "fvm flutter").
# Needs xdg-desktop-portal with its GTK backend, and gsettings.
# Checks: another process of the same user cannot read the app through /proc; the app's bus connection belongs to the relay;
# the relay ends with the app, also when the app is killed, and the app does not end with the relay; dark mode is picked up; file dialogs are refused without the relay
# (which is why it exists) and work with it (test/desktop/portal_relay_test.dart).
set -uo pipefail
cd "$(dirname "$0")/../.."
BUNDLE="${BUNDLE:-build/linux/x64/release/bundle}"
BUNDLE="$(cd "$BUNDLE" && pwd)" || exit 2
TITLE="${TITLE:-Kee Vault (beta)}"
APP_ID="${APP_ID:-com.keevault.keevault.beta}"
XVFB="${XVFB:-Xvfb}"
FLUTTER="${FLUTTER:-fvm flutter}"
portal=/usr/libexec/xdg-desktop-portal
[ -x "$portal" ] || { echo "xdg-desktop-portal is not installed"; exit 2; }
work="$(mktemp -d)"
cleanup() { [ -n "${XPID:-}" ] && kill "$XPID" 2>/dev/null; rm -rf "$work"; }
trap cleanup EXIT

gcc -O1 -o "$work/xtool" tool/e2e_linux/xtool.c -lX11 || { echo "cannot compile xtool"; exit 2; }
exec 3<> "$work/displayfd"
"$XVFB" -displayfd 3 -screen 0 1600x1000x24 -nolisten tcp > "$work/xvfb.log" 2>&1 &
XPID=$!
for _ in $(seq 50); do [ -s "$work/displayfd" ] && break; sleep 0.1; done
num="$(head -n1 "$work/displayfd")"
[ -n "$num" ] || { echo "Xvfb did not start"; cat "$work/xvfb.log"; exit 2; }

# The tests use the real home (Flutter's caches); everything started on the private bus uses the private one.
export REAL_HOME="$HOME"
export DISPLAY=":$num" GDK_BACKEND=x11 LIBGL_ALWAYS_SOFTWARE=1
unset WAYLAND_DISPLAY
export HOME="$work/home" XDG_DATA_HOME="$work/home/.local/share" XDG_CONFIG_HOME="$work/home/.config" XDG_CACHE_HOME="$work/home/.cache"
export XDG_RUNTIME_DIR="$work/run" XDG_CURRENT_DESKTOP=KVTEST GIO_USE_VFS=local GVFS_DISABLE_FUSE=1 NO_AT_BRIDGE=1
mkdir -p "$XDG_CONFIG_HOME/xdg-desktop-portal" "$XDG_DATA_HOME" "$XDG_RUNTIME_DIR"; chmod 700 "$XDG_RUNTIME_DIR"
printf '[preferred]\ndefault=gtk\n' > "$XDG_CONFIG_HOME/xdg-desktop-portal/portals.conf"

check() { local what="$1"; shift; if "$@"; then echo "PASS $what"; else echo "FAIL $what"; touch "$work/failed"; fi; }
X() { "$work/xtool" "$@"; }
start_app() { # sets pid, win and relay
  "$BUNDLE/keevault" > "$work/app.log" 2>&1 &
  pid=$!
  for _ in $(seq 100); do win="$(X find "$TITLE" 2>/dev/null)" && [ -n "$win" ] && break; sleep 0.2; done
  [ -n "$win" ] || { echo "FAIL the window never appeared"; touch "$work/failed"; head -20 "$work/app.log"; return 1; }
  relay="$(pgrep -P "$pid" -f kv_portal_relay)"
  sleep 3
}
gone() { for _ in $(seq 50); do kill -0 "$1" 2>/dev/null || return 0; sleep 0.1; done; return 1; }
denied() { ! { cat "/proc/$1/$2" > /dev/null; } 2>/dev/null; }
no_link() { ! readlink "/proc/$1/$2" > /dev/null 2>&1; }

inner() {
  gsettings set org.gnome.desktop.interface color-scheme prefer-dark
  start_app || return
  for file in mem environ maps auxv; do check "another process cannot read the app's $file" denied "$pid" "$file"; done
  for link in exe root cwd; do check "another process cannot follow the app's $link" no_link "$pid" "$link"; done
  check "the relay runs" test -n "$relay"
  check "the portal can identify the relay" test "$(readlink "/proc/$relay/root")" = /
  owner="$(gdbus call --session --dest org.freedesktop.DBus --object-path /org/freedesktop/DBus \
    --method org.freedesktop.DBus.GetConnectionUnixProcessID "$APP_ID")"
  check "the app's bus connection belongs to the relay" test "$owner" = "(uint32 $relay,)"
  dark="$(X light "$win")"
  X close "$win"; gone "$pid" || kill "$pid"
  check "the relay ends when the app quits" gone "$relay"

  gsettings set org.gnome.desktop.interface color-scheme prefer-light
  start_app || return
  light="$(X light "$win")"
  check "dark mode is picked up (brightness $dark, light mode $light)" test "$dark" -lt 100 -a "$light" -gt 150
  kill -9 "$pid"
  check "the relay ends when the app is killed" gone "$relay"

  start_app || return
  kill -9 "$relay"; sleep 2
  check "the app keeps running when the relay is killed" kill -0 "$pid"
  X close "$win"
  check "and still quits normally" gone "$pid"

  env -u XDG_CONFIG_HOME -u XDG_CACHE_HOME -u XDG_DATA_HOME HOME="$REAL_HOME" KV_PORTAL_RELAY="$BUNDLE/lib/kv_portal_relay" KV_XTOOL="$work/xtool" \
    $FLUTTER test --no-pub -t e2e test/desktop/portal_relay_test.dart > "$work/dart.log" 2>&1
  check "file dialogs (test/desktop/portal_relay_test.dart)" grep -q "All tests passed" "$work/dart.log"
  grep -q "All tests passed" "$work/dart.log" || tail -30 "$work/dart.log"
}
export -f inner check X start_app gone denied no_link
export work BUNDLE TITLE APP_ID FLUTTER
dbus-run-session -- bash -c 'inner' > "$work/out" 2>&1 < /dev/null
grep -E "^(PASS|FAIL)|\[E\]|Expected|Actual" "$work/out" || cat "$work/out"
[ ! -e "$work/failed" ]
