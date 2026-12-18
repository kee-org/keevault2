#!/usr/bin/env bash
# Builds the web app for one stage and makes it deployable (spec 8.2).
#   tool/build_web.sh dev|beta|prod
# Output: build/web (serve with the headers from web_hosting/headers.js, see web_hosting/README.md)
set -euo pipefail
stage="${1:?usage: tool/build_web.sh dev|beta|prod}"
case "$stage" in
  dev) suffix=" (dev)" ;;
  beta) suffix=" (beta)" ;;
  prod) suffix="" ;;
  *) echo "unknown stage $stage" >&2; exit 64 ;;
esac
FLUTTER="${FLUTTER:-fvm flutter}"
# The app knows its version at build time (lib/app_package_info.dart): "2.8.0+61" in pubspec.yaml
version_line="$(sed -n 's/^version: *//p' pubspec.yaml | head -n1 | tr -d '[:space:]')"
app_version="${version_line%%+*}"
build_number="${version_line#*+}"
[ -n "$app_version" ] && [ "$build_number" != "$version_line" ] || { echo "cannot read version: x.y.z+n from pubspec.yaml" >&2; exit 65; }
DART="${DART:-fvm dart}"
# --no-deprecated-js-interop (hidden in `flutter build web -h`) makes the build fail on any direct or transitive import of
# dart:html, dart:js, dart:js_util, package:js ..., which Dart is going to remove, instead of waiting for that release.
$FLUTTER build web --wasm --release --no-web-resources-cdn --no-deprecated-js-interop --base-href / \
  --dart-define KEEVAULT_STAGE="$stage" \
  --dart-define KEEVAULT_NAME_SUFFIX="$suffix" \
  --dart-define KEEVAULT_CHANNEL=web \
  --dart-define KEEVAULT_VERSION="$app_version" \
  --dart-define KEEVAULT_BUILD_NUMBER="$build_number"
$DART run tool/generate_sw.dart build/web --stage="$stage" --name-suffix="$suffix" --max-bytes="${PRECACHE_BUDGET_BYTES:-22000000}"
