#!/usr/bin/env bash
# Runs the web app for local development against the dev backend, at the origin that backend allows:
#   https://app-dev.kee.pm:8087
# (the dev backend's and the dev S3 bucket's CORS accept exactly that origin, and the links in dev emails point to it).
#
#   tool/dev_web.sh [--wasm] [flutter run args]
#   KEEVAULT_DEV_CERT=/path/to/fullchain.pem KEEVAULT_DEV_KEY=/path/to/key.pem tool/dev_web.sh [--wasm] [flutter run args]
#   tool/dev_web.sh --localhost [--wasm]      plain http://localhost:8087, no certificate or hosts entry needed
#
# Needs a hosts entry (or LAN DNS override) that maps app-dev.kee.pm to this machine, and a certificate and private key for
# that name. tool/dev_cert/dev_cert.sh obtains and renews a Let's Encrypt one; its files are used by default (in
# ${KEEVAULT_DEV_DIR:-${XDG_DATA_HOME:-~/.local/share}/keevault-dev}/tls/), and KEEVAULT_DEV_CERT and KEEVAULT_DEV_KEY
# name other files. They are per machine and are never written into the repository: the script writes a temporary
# web_dev_config.yaml (git-ignored) naming the two paths, and deletes it when the run ends. The server listens on the
# address the name resolves to here: 127.0.0.1 for this machine only, or this machine's LAN address so that other devices
# can open it too (they need the name to resolve to that address as well; see tool/dev_cert/README.md).
#
# --localhost uses http://localhost:8087, which the dev backend also allows (http://localhost:*). The page is then not a
# secure origin for everything the https one is (for example no service worker testing beyond localhost's own exemption),
# and the dev emails still link to app-dev.kee.pm:8087, so use the https form for anything involving email links.
#
# --wasm builds with dart2wasm (the production configuration); without it you get the default JavaScript compiler.
set -euo pipefail
cd "$(dirname "$0")/.."

localhost=0
args=()
for a in "$@"; do
  if [ "$a" = "--localhost" ]; then localhost=1; else args+=("$a"); fi
done

config="web_dev_config.yaml"
if [ -e "$config" ]; then
  echo "$config already exists. Remove it (or run flutter directly if you made it on purpose) and retry." >&2
  exit 1
fi
trap 'rm -f "$config"' EXIT

# Cross-origin isolation headers are added by the Flutter tool itself when --wasm is used, so none are listed here (listing
# them as well would send them twice).

if [ "$localhost" = "1" ]; then
  cat > "$config" <<YAML
server:
  host: localhost
  port: 8087
YAML
else
  # The same default location as tool/dev_cert/dev_cert.sh and tool/e2e_web/server.js.
  tls_dir="${KEEVAULT_DEV_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/keevault-dev}/tls"
  KEEVAULT_DEV_CERT="${KEEVAULT_DEV_CERT:-$tls_dir/fullchain.pem}"
  KEEVAULT_DEV_KEY="${KEEVAULT_DEV_KEY:-$tls_dir/key.pem}"
  if [ ! -r "$KEEVAULT_DEV_CERT" ] || [ ! -r "$KEEVAULT_DEV_KEY" ]; then
    echo "No readable certificate and key for app-dev.kee.pm at $KEEVAULT_DEV_CERT and $KEEVAULT_DEV_KEY." >&2
    echo "Get one with tool/dev_cert/dev_cert.sh (see tool/dev_cert/README.md), set KEEVAULT_DEV_CERT and KEEVAULT_DEV_KEY," >&2
    echo "or use --localhost." >&2
    exit 1
  fi
  # Renewal runs unattended, so this is where a renewal that has been failing shows up.
  if command -v openssl >/dev/null; then
    if ! openssl x509 -in "$KEEVAULT_DEV_CERT" -noout -checkend 0 >/dev/null 2>&1; then
      echo "The certificate $KEEVAULT_DEV_CERT has expired. Check tool/dev_cert/dev_cert.sh status." >&2
      exit 1
    elif ! openssl x509 -in "$KEEVAULT_DEV_CERT" -noout -checkend $((10 * 86400)) >/dev/null 2>&1; then
      echo "WARNING: the certificate $KEEVAULT_DEV_CERT expires within 10 days ($(openssl x509 -in "$KEEVAULT_DEV_CERT" -noout -enddate | cut -d= -f2))." >&2
      echo "         Automatic renewal may be failing: check tool/dev_cert/dev_cert.sh status." >&2
    fi
  fi
  # Any absolute path works (spaces and so on included). Use the full chain file for the certificate so that other devices
  # on the network can validate it. YAML single quotes: double any single quote in a path. The files are read when the
  # server starts, so restart after a renewal.
  cert_yaml=${KEEVAULT_DEV_CERT//\'/\'\'}
  key_yaml=${KEEVAULT_DEV_KEY//\'/\'\'}
  cat > "$config" <<YAML
server:
  host: app-dev.kee.pm
  port: 8087
  https:
    cert-path: '$cert_yaml'
    cert-key-path: '$key_yaml'
YAML
fi

FLUTTER="${FLUTTER:-fvm flutter}"
# The app knows its version at build time (lib/app_package_info.dart)
version_line="$(sed -n 's/^version: *//p' pubspec.yaml | head -n1 | tr -d '[:space:]')"
# --no-deprecated-js-interop: see tool/build_web.sh
$FLUTTER run -d "${DEVICE:-chrome}" \
  --no-deprecated-js-interop \
  --dart-define KEEVAULT_STAGE=dev \
  --dart-define KEEVAULT_CHANNEL=dev \
  --dart-define KEEVAULT_NAME_SUFFIX=" (dev)" \
  --dart-define KEEVAULT_VERSION="${version_line%%+*}" \
  --dart-define KEEVAULT_BUILD_NUMBER="${version_line#*+}" \
  ${args[@]+"${args[@]}"}
