#!/usr/bin/env bash
# Runtime checks of the Linux release bundle under WAYLAND, on a private headless Weston with a private D-Bus session and HOME.
#
#   tool/build_desktop.sh linux beta && WESTON_ROOT=/path/to/unpacked tool/e2e_linux/run_wayland.sh
#
# WESTON_ROOT is a directory with Weston unpacked into it, so that nothing is installed system-wide:
#   mkdir -p $WESTON_ROOT && cd $WESTON_ROOT && apt-get download weston libweston-13-0 && for d in *.deb; do dpkg -x "$d" .; done
# (Ubuntu 24.04 package names). Weston's headless backend with the kiosk shell has no input devices and makes every window full
# screen, so what can be checked here is what the client says to the compositor (WAYLAND_DEBUG=client): title, application id,
# minimum size; that the app starts and keeps running; and the single-instance behaviour through D-Bus. Window size and position
# restore, and the close path, need a compositor with a window manager and input; they are not checked here.
set -uo pipefail
cd "$(dirname "$0")/../.."
BUNDLE="${BUNDLE:-build/linux/x64/release/bundle}"
TITLE="${TITLE:-Kee Vault (beta)}"
APP_ID="${APP_ID:-com.keevault.keevault.beta}"
: "${WESTON_ROOT:?Set WESTON_ROOT to a directory with weston unpacked (see the header of this script)}"
work="$(mktemp -d)"
cleanup() { [ -n "${WPID:-}" ] && kill "$WPID" 2>/dev/null; rm -rf "$work"; }
trap cleanup EXIT

L="$WESTON_ROOT/usr/lib/x86_64-linux-gnu"
export LD_LIBRARY_PATH="$L/weston:$L"
export XDG_RUNTIME_DIR="$work/run"; mkdir -p "$XDG_RUNTIME_DIR"; chmod 700 "$XDG_RUNTIME_DIR"
WESTON_MODULE_MAP="headless-backend.so=$L/libweston-13/headless-backend.so;kiosk-shell.so=$L/weston/kiosk-shell.so" \
  "$WESTON_ROOT/usr/bin/weston" --backend=headless-backend.so --renderer=pixman --shell=kiosk-shell.so \
  --socket=kv-wayland --width=1600 --height=1000 --no-config > "$work/weston.log" 2>&1 &
WPID=$!
for _ in $(seq 50); do [ -S "$XDG_RUNTIME_DIR/kv-wayland" ] && break; sleep 0.1; done
[ -S "$XDG_RUNTIME_DIR/kv-wayland" ] || { echo "Weston did not start"; tail "$work/weston.log"; exit 2; }

unset DISPLAY
export WAYLAND_DISPLAY=kv-wayland GDK_BACKEND=wayland LIBGL_ALWAYS_SOFTWARE=1
export HOME="$work/home" XDG_DATA_HOME="$work/home/.local/share" XDG_CONFIG_HOME="$work/home/.config" XDG_CACHE_HOME="$work/home/.cache"
mkdir -p "$HOME"
check() { local what="$1"; shift; if "$@"; then echo "PASS $what"; else echo "FAIL $what"; touch "$work/failed"; fi; }

inner() {
  WAYLAND_DEBUG=client "$BUNDLE/keevault" > "$work/app1.log" 2>&1 &
  pid1=$!
  for _ in $(seq 150); do grep -q 'set_title' "$work/app1.log" && break; sleep 0.2; done
  sleep 3
  check "the app starts on Wayland and keeps running" kill -0 "$pid1"
  check "xdg_toplevel title is '$TITLE'" grep -q "set_title(\"$TITLE\")" "$work/app1.log"
  check "xdg_toplevel app id is $APP_ID" grep -q "set_app_id(\"$APP_ID\")" "$work/app1.log"
  check "minimum size 400x600 is sent to the compositor" grep -q 'set_min_size(400, 600)' "$work/app1.log"
  check "application id $APP_ID is owned on the session bus" bash -c "dbus-send --session --print-reply --dest=org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus.NameHasOwner string:$APP_ID | grep -q 'boolean true'"
  "$BUNDLE/keevault" > "$work/app2.log" 2>&1 &
  pid2=$!
  for _ in $(seq 100); do kill -0 "$pid2" 2>/dev/null || break; sleep 0.2; done
  check "second launch exits by itself" bash -c "! kill -0 $pid2 2>/dev/null"
  check "first instance still running" kill -0 "$pid1"
  check "only one toplevel was created" test "$(grep -c 'xdg_wm_base.*get_xdg_surface' "$work/app1.log")" = 1
  kill "$pid1" 2>/dev/null
}
export -f inner check
export work BUNDLE TITLE APP_ID
dbus-run-session -- bash -c 'inner' 2>&1 | grep -E "^(PASS|FAIL)"
[ ! -e "$work/failed" ]
