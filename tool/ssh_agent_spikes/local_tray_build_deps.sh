#!/usr/bin/env bash
# Checks the Linux build dependencies of the tray icon (tray_manager 0.9, which compiles the nativeapi core in its build hook).
# It needs the GTK 3, X11 and Xi development files; it does NOT need libayatana-appindicator (that was tray_manager 0.5).
#
# If one is missing and you have no root, this downloads the -dev packages with apt-get download (no install), unpacks them
# under $TMPDIR and prints the PKG_CONFIG_PATH to use for the build. The unpacking path was written but not exercised on the
# machine it was written on (all three were installed there); it is a fallback. Usage:
#   tool/ssh_agent_spikes/local_tray_build_deps.sh
#   eval "$(tool/ssh_agent_spikes/local_tray_build_deps.sh | grep '^export ')"  # then: fvm flutter build linux --debug
set -euo pipefail

PACKAGES=(gtk+-3.0 x11 xi)
DEB_PACKAGES=(libgtk-3-dev libx11-dev libxi-dev)

missing=()
for pc in "${PACKAGES[@]}"; do
  if ! pkg-config --exists "$pc"; then missing+=("$pc"); fi
done

if [ ${#missing[@]} -eq 0 ]; then
  echo "All Linux tray build dependencies are installed: ${PACKAGES[*]}" >&2
  for pc in "${PACKAGES[@]}"; do echo "#   $pc $(pkg-config --modversion "$pc")" >&2; done
  exit 0
fi

echo "Missing pkg-config files: ${missing[*]}. Fetching ${DEB_PACKAGES[*]} without root." >&2
base="${TRAY_DEPS_DIR:-${TMPDIR:-/tmp}/tray_build_deps}"
mkdir -p "$base/debs" "$base/root"
(cd "$base/debs" && apt-get download "${DEB_PACKAGES[@]}")
for deb in "$base"/debs/*.deb; do dpkg -x "$deb" "$base/root"; done

# The .pc files name the prefix they were built for: point them at the unpacked tree
for pc in "$base"/root/usr/lib/*/pkgconfig/*.pc "$base"/root/usr/share/pkgconfig/*.pc; do
  [ -e "$pc" ] || continue
  sed -i "s|^prefix=.*|prefix=$base/root/usr|" "$pc"
done

echo "export PKG_CONFIG_PATH=$base/root/usr/lib/x86_64-linux-gnu/pkgconfig:$base/root/usr/share/pkgconfig:\${PKG_CONFIG_PATH:-}"
