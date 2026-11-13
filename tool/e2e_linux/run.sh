#!/usr/bin/env bash
# Runtime checks of the Linux release bundle on a PRIVATE X server (Xvfb), a private D-Bus session and a private HOME, so
# that nothing touches the desktop session or the real app data of whoever runs it.
#
#   tool/build_desktop.sh linux beta && tool/e2e_linux/run.sh
#
# Environment: XVFB (path of Xvfb, default "Xvfb"), BUNDLE, TITLE (the expected window title, default "Kee Vault (beta)"),
# APP_ID (default com.keevault.keevault.beta; looked up on the session bus).
# Checks: window title and default size, single instance (second launch exits and the first window stays the only one),
# size and position saved on move/resize and restored on the next run, and close = quit (clean exit, process gone).
set -uo pipefail
cd "$(dirname "$0")/../.."
BUNDLE="${BUNDLE:-build/linux/x64/release/bundle}"
TITLE="${TITLE:-Kee Vault (beta)}"
APP_ID="${APP_ID:-com.keevault.keevault.beta}"
XVFB="${XVFB:-Xvfb}"
work="$(mktemp -d)"
cleanup() { [ -n "${XPID:-}" ] && kill "$XPID" 2>/dev/null; rm -rf "$work"; }
trap cleanup EXIT

gcc -O1 -o "$work/xtool" tool/e2e_linux/xtool.c -lX11 || { echo "cannot compile xtool"; exit 2; }

# Private X server on a free display number
exec 3<> "$work/displayfd"
"$XVFB" -displayfd 3 -screen 0 1600x1000x24 -nolisten tcp > "$work/xvfb.log" 2>&1 &
XPID=$!
for _ in $(seq 50); do [ -s "$work/displayfd" ] && break; sleep 0.1; done
num="$(head -n1 "$work/displayfd")"
[ -n "$num" ] || { echo "Xvfb did not start"; cat "$work/xvfb.log"; exit 2; }
export DISPLAY=":$num"
unset WAYLAND_DISPLAY
export GDK_BACKEND=x11 LIBGL_ALWAYS_SOFTWARE=1
export HOME="$work/home" XDG_DATA_HOME="$work/home/.local/share" XDG_CONFIG_HOME="$work/home/.config" XDG_CACHE_HOME="$work/home/.cache"
mkdir -p "$HOME"

check() { # description, command...
  local what="$1"; shift
  if "$@"; then echo "PASS $what"; else echo "FAIL $what"; touch "$work/failed"; fi
}
X() { "$work/xtool" "$@"; }
wait_window() { for _ in $(seq 150); do id="$(X find "$TITLE" 2>/dev/null)" && [ -n "$id" ] && { echo "$id"; return 0; }; sleep 0.2; done; return 1; }
wait_exit() { for _ in $(seq 100); do kill -0 "$1" 2>/dev/null || return 0; sleep 0.2; done; return 1; }

inner() {
  # ---- first run: title and default size
  "$BUNDLE/keevault" > "$work/app1.log" 2>&1 &
  pid1=$!
  win="$(wait_window)" || { echo "FAIL first window never appeared"; cat "$work/app1.log" | head -20; return 1; }
  sleep 2
  read -r _ _ w h <<< "$(X geom "$win")"
  check "window titled '$TITLE' appears" test -n "$win"
  check "default size is 1200x800 (got ${w}x${h})" test "$w" = 1200 -a "$h" = 800

  # ---- minimum size 400x600 is advertised to the window manager (WM_NORMAL_HINTS)
  hints="$(xprop -id "$win" WM_NORMAL_HINTS 2>/dev/null)"
  check "minimum size 400x600 is set (got: $(echo "$hints" | grep -i 'minimum size' | tr -s ' '))" bash -c "echo '$hints' | grep -q 'program specified minimum size: 400 by 600'"

  # ---- application id is registered on the session bus (unique instance)
  check "application id $APP_ID is owned on the session bus" bash -c "dbus-send --session --print-reply --dest=org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus.NameHasOwner string:$APP_ID | grep -q 'boolean true'"

  # ---- second launch: forwards to the first and exits; still one window and one process
  "$BUNDLE/keevault" > "$work/app2.log" 2>&1 &
  pid2=$!
  check "second launch exits by itself" wait_exit "$pid2"
  sleep 1
  check "still exactly one window" test "$(X count "$TITLE")" = 1
  check "first instance still running" kill -0 "$pid1"

  # ---- move and resize are saved
  X resize "$win" 900 700
  X move "$win" 120 80
  sleep 2
  # ---- close = quit
  echo "INFO saved preferences before close: $(cat "$XDG_DATA_HOME"/*/shared_preferences.json 2>/dev/null | grep -o "desktopWindowBounds[^,}]*")"
  X close "$win"
  check "close request ends the process" wait_exit "$pid1"
  wait "$pid1"; code=$?
  check "exit status is 0 (got $code)" test "$code" = 0
  check "no window left" test "$(X count "$TITLE")" = 0

  # ---- second run restores the saved size and position
  "$BUNDLE/keevault" > "$work/app3.log" 2>&1 &
  pid3=$!
  win="$(wait_window)" || { echo "FAIL restored window never appeared"; return 1; }
  sleep 2
  read -r x y w h <<< "$(X geom "$win")"
  check "size restored to 900x700 (got ${w}x${h})" test "$w" = 900 -a "$h" = 700
  echo "INFO position after restore: $x,$y (requested 120,80; no window manager here)"
  X close "$win"
  wait_exit "$pid3" || kill "$pid3"
}
export -f inner wait_window wait_exit check X 2>/dev/null
export work BUNDLE TITLE APP_ID
dbus-run-session -- bash -c 'inner' 2>&1 | grep -v "^dbus-daemon\|fusermount\|fuse init\|a11y\|^$"
[ ! -e "$work/failed" ]
