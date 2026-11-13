#!/usr/bin/env bash
# Checks, on a private Xvfb (X11), that linux/runner/secure_clipboard.cc offers the password manager hint next to the text:
# it compiles the real file into a tiny GTK program, copies a secret with copy_sensitive() and reads the offered targets with xclip.
#   XVFB=/path/to/Xvfb XCLIP=/path/to/xclip tool/e2e_linux/clipboard_hint_test.sh
# (xclip and Xvfb can be unpacked from `apt-get download` .deb files, see run_wayland.sh for how.) Wayland offers the same MIME
# type through wl_data_source and was not tested.
set -uo pipefail
cd "$(dirname "$0")/../.."
XVFB="${XVFB:-Xvfb}"; XCLIP="${XCLIP:-xclip}"
FLUTTER_ENGINE="${FLUTTER_ENGINE:-$(fvm flutter --version --machine 2>/dev/null | python3 -c 'import sys,json;print(json.load(sys.stdin)["flutterRoot"])')/bin/cache/artifacts/engine/linux-x64}"
work="$(mktemp -d)"; trap 'kill $XPID $OWNER 2>/dev/null; rm -rf "$work"' EXIT
cat > "$work/harness.cc" <<'CC'
#include "secure_clipboard.cc"
int main(int argc, char** argv) {
  gtk_init(&argc, &argv);
  if (!copy_sensitive("correct horse battery staple")) return 1;
  g_timeout_add_seconds(20, [](gpointer) -> gboolean { gtk_main_quit(); return FALSE; }, nullptr);
  gtk_main();
  return 0;
}
CC
g++ -std=c++17 -I linux/runner -I "$FLUTTER_ENGINE" $(pkg-config --cflags gtk+-3.0) "$work/harness.cc" -o "$work/harness" \
  $(pkg-config --libs gtk+-3.0) -L "$FLUTTER_ENGINE" -lflutter_linux_gtk -Wl,-rpath,"$FLUTTER_ENGINE" 2>"$work/cc.log" || { cat "$work/cc.log"; exit 2; }
exec 3<> "$work/d"
"$XVFB" -displayfd 3 -screen 0 800x600x24 -nolisten tcp >/dev/null 2>&1 &
XPID=$!
for _ in $(seq 50); do [ -s "$work/d" ] && break; sleep 0.1; done
export DISPLAY=":$(head -n1 "$work/d")"; unset WAYLAND_DISPLAY; export GDK_BACKEND=x11
"$work/harness" >/dev/null 2>&1 &
OWNER=$!
sleep 1.5
fail=0
targets="$("$XCLIP" -selection clipboard -t TARGETS -o 2>&1)"
echo "offered targets: $(echo "$targets" | tr '\n' ' ')"
echo "$targets" | grep -qx 'x-kde-passwordManagerHint' && echo "PASS the password manager hint is offered" || { echo "FAIL hint missing"; fail=1; }
[ "$("$XCLIP" -selection clipboard -t x-kde-passwordManagerHint -o 2>&1)" = "secret" ] && echo "PASS the hint's content is 'secret'" || { echo "FAIL hint content"; fail=1; }
[ "$("$XCLIP" -selection clipboard -t UTF8_STRING -o 2>&1)" = "correct horse battery staple" ] && echo "PASS the text is offered as UTF8_STRING" || { echo "FAIL text"; fail=1; }
exit $fail
