#!/usr/bin/env bash
# Copies approved marketing images from kee-marketing's out/<route>/ to where this repository keeps them for the store
# (plan 3.4), so a refresh shows up as an ordinary diff here. Every image the route kept before is removed first:
# fastlane uploads whatever is in the folder.
#
# Usage: tool/marketing/publish.sh <route>
#   app-store   out/app-store/iphone-6.9/*.png and ipad-13/*.png -> ios/fastlane/screenshots/en-GB/
#               (then, when asked: cd ios && bundle exec fastlane ios screenshots_only)
#
# Google Play (Route A) and the web (Route C) are still to be added here.
#
# kee-marketing is found next to this repository or one level up; KEE_MARKETING overrides it. Only approved images
# are in out/ (the compositor writes build/; approving means copying to out/ and committing there).

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
if [ -n "${KEE_MARKETING:-}" ]; then
  MARKETING="$KEE_MARKETING"
elif [ -d "$ROOT/../kee-marketing" ]; then
  MARKETING="$(cd "$ROOT/../kee-marketing" && pwd)"
else
  MARKETING="$(cd "$ROOT/../.." && pwd)/kee-marketing"
fi

fail() {
  echo "publish: $*" >&2
  exit 1
}

# Width x height of a PNG, from its header (works the same on macOS and Linux).
png_size() {
  od -An -tu1 -j16 -N8 "$1" | awk 'NF { printf "%dx%d", $1*16777216+$2*65536+$3*256+$4, $5*16777216+$6*65536+$7*256+$8 }'
}

# The PNG colour type: 2 is RGB, 6 is RGBA. The App Store refuses images with an alpha channel.
png_colour_type() {
  od -An -tu1 -j25 -N1 "$1" | tr -d ' '
}

# Copies every PNG in <from> to <to>/<prefix><name>, checking its size (and, with no_alpha, that it has no alpha).
copy_set() {
  local from="$1" to="$2" prefix="$3" size="$4" min="$5" max="$6" no_alpha="${7:-}"
  [ -d "$from" ] || fail "no approved images in $from"
  local count=0
  for f in "$from"/*.png; do
    [ -e "$f" ] || continue
    local got
    got=$(png_size "$f")
    [ "$got" = "$size" ] || fail "$f is $got, not $size"
    if [ -n "$no_alpha" ] && [ "$(png_colour_type "$f")" != 2 ]; then
      fail "$f has an alpha channel (or is not RGB), which the store refuses"
    fi
    cp "$f" "$to/$prefix$(basename "$f")"
    count=$((count + 1))
  done
  [ "$count" -ge "$min" ] && [ "$count" -le "$max" ] || fail "$from has $count images; the route wants $min to $max"
  echo "publish: $count from $from"
}

publish_app_store() {
  local src="$MARKETING/out/app-store"
  local dest="$ROOT/ios/fastlane/screenshots/en-GB"
  # Check both sets before anything is removed
  [ -d "$src/iphone-6.9" ] && [ -d "$src/ipad-13" ] || fail "approve the images first: $src/iphone-6.9 and $src/ipad-13"
  rm -rf "$dest"
  mkdir -p "$dest"
  # Prefixes keep the two sets apart; deliver orders each device's images by file name (1-vault, 2-search, ...).
  copy_set "$src/iphone-6.9" "$dest" "iphone69-" 1320x2868 1 10 no_alpha
  copy_set "$src/ipad-13" "$dest" "ipad13-" 2064x2752 1 10 no_alpha
  echo "publish: app-store images are in ${dest#"$ROOT"/}. Upload (only when asked): cd ios && bundle exec fastlane ios screenshots_only"
}

case "${1:-}" in
  app-store) publish_app_store ;;
  *)
    echo "usage: $0 app-store" >&2
    exit 2
    ;;
esac
