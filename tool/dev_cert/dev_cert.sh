#!/usr/bin/env bash
# Obtains and automatically renews a publicly trusted (Let's Encrypt) certificate for the local dev web origin,
# https://app-dev.kee.pm:8087, so that this machine and other devices on the LAN trust it without any local CA.
#
#   tool/dev_cert/dev_cert.sh install        install the pinned acme.sh release and a cron job that renews (once per machine)
#   tool/dev_cert/dev_cert.sh issue          first certificate (asks for the deSEC token unless DEDYN_TOKEN is set)
#   tool/dev_cert/dev_cert.sh status         certificate expiry, next renewal time, last cron run
#   tool/dev_cert/dev_cert.sh renew [--force]
#   tool/dev_cert/dev_cert.sh set-token      replace the stored deSEC token (asks for it unless DEDYN_TOKEN is set)
#   tool/dev_cert/dev_cert.sh uninstall      remove the cron job and everything under the state directory
#
# How it works (details and the one-off DNS setup: tool/dev_cert/README.md): Let's Encrypt validates with DNS-01. The
# record it looks up, _acme-challenge.app-dev.kee.pm, is a CNAME to _acme-challenge.development.keevault.pm in a deSEC zone,
# and acme.sh writes the TXT record there with a deSEC token whose only write permission is that one TXT RRset. No port is
# opened and nothing on this machine is reachable from outside.
#
# State lives outside the repository, in $KEEVAULT_DEV_DIR (default ${XDG_DATA_HOME:-~/.local/share}/keevault-dev, mode 700):
#   acme/                   the acme.sh installation, its ACME account key and account.conf (which holds the deSEC token, 600)
#   tls/fullchain.pem       the certificate chain, rewritten on every renewal
#   tls/key.pem             its private key (600)
# tool/dev_web.sh and `node tool/e2e_web/server.js --dev-local` use the two tls/ files when KEEVAULT_DEV_CERT and
# KEEVAULT_DEV_KEY are not set. They read them at start: restart them after a renewal (well before the old one expires).
set -euo pipefail

# The pinned acme.sh release. 3.1.6 or later is required: it takes the renewal time from the CA's ARI window and never
# schedules a renewal after expiry, so shorter Let's Encrypt lifetimes need no change here. To upgrade, change both values
# (the commit is the one the release tag points to) and run `install` again; the configuration and certificate are kept.
ACME_SH_VERSION=3.1.6
ACME_SH_COMMIT=807da6498377ee5e0cf43a78091f46f12dc59a89
ACME_SH_REPO=https://github.com/acmesh-official/acme.sh.git

DOMAIN=app-dev.kee.pm
# The zone that _acme-challenge.app-dev.kee.pm is a CNAME into (acme.sh "DNS alias mode").
CHALLENGE_ALIAS=${KEEVAULT_DEV_CHALLENGE_ALIAS:-development.keevault.pm}
DESEC_API=https://desec.io/api/v1

STATE_DIR=${KEEVAULT_DEV_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/keevault-dev}
ACME_HOME="$STATE_DIR/acme"
TLS_DIR="$STATE_DIR/tls"
CERT_FILE="$TLS_DIR/fullchain.pem"
KEY_FILE="$TLS_DIR/key.pem"
CRON_MARKER="# keevault-dev-cert"

umask 077

die() { echo "dev_cert: $*" >&2; exit 1; }
acme() { "$ACME_HOME/acme.sh" --home "$ACME_HOME" "$@"; }
need_acme() { [ -x "$ACME_HOME/acme.sh" ] || die "acme.sh is not installed in $ACME_HOME; run: $0 install"; }

# The token comes from DEDYN_TOKEN or a prompt that does not echo, so it never appears in shell history or a process list.
read_token() {
  if [ -z "${DEDYN_TOKEN:-}" ]; then
    [ -t 0 ] || die "set DEDYN_TOKEN (no terminal to ask on)"
    read -rsp "deSEC token (write access to _acme-challenge.$CHALLENGE_ALIAS TXT only): " DEDYN_TOKEN
    echo
  fi
  [[ "$DEDYN_TOKEN" =~ ^[A-Za-z0-9_-]+$ ]] || die "that does not look like a deSEC token"
}

# GET a deSEC API path with the token, printing only the HTTP status. The header goes through curl's stdin config so that
# the token is not in curl's argument list.
desec_status() {
  printf 'header = "Authorization: Token %s"\n' "$DEDYN_TOKEN" |
    curl --silent --show-error --config - --output /dev/null --write-out '%{http_code}' "$DESEC_API/$1"
}

check_token() {
  local s
  s=$(desec_status "domains/$CHALLENGE_ALIAS/") || die "could not reach $DESEC_API"
  case "$s" in
    200) ;;
    401) die "deSEC rejected the token (401): wrong, expired or deleted" ;;
    404) die "the token's account has no zone $CHALLENGE_ALIAS (404)" ;;
    *) die "unexpected deSEC response $s for domains/$CHALLENGE_ALIAS/" ;;
  esac
  # deSEC refuses account information to tokens that have scoping policies, so a 200 here means the token is unrestricted.
  s=$(desec_status "auth/account/") || true
  if [ "$s" = "200" ]; then
    echo "WARNING: this deSEC token is unrestricted: it can change every record in the account. Give it a default policy" >&2
    echo "         without write permission and one policy allowing writes to $CHALLENGE_ALIAS / _acme-challenge / TXT." >&2
  fi
}

# Only a warning: a LAN DNS override for app-dev.kee.pm (dnsmasq address=/app-dev.kee.pm/..., for example) also answers
# for its subdomains, while Let's Encrypt and acme.sh's own check use public DNS.
check_cname() {
  command -v dig >/dev/null || { echo "(dig not found: skipping the CNAME check)"; return 0; }
  local got
  got=$(dig +short +time=5 +tries=2 CNAME "_acme-challenge.$DOMAIN" 2>/dev/null | grep -v '^;' | head -n1) || true
  if [ "$got" != "_acme-challenge.$CHALLENGE_ALIAS." ]; then
    echo "WARNING: _acme-challenge.$DOMAIN should be a CNAME to _acme-challenge.$CHALLENGE_ALIAS. but this machine's" >&2
    echo "         resolver says '${got:-nothing}'. Continuing: validation uses public DNS." >&2
  fi
}

cron_line() {
  # Twice a day at a fixed random minute; acme.sh only contacts the CA when a renewal is due. The last run's output is kept.
  printf '%d %d,%d * * * "%s/acme.sh" --cron --home "%s" > "%s/cron.log" 2>&1 %s\n' \
    $((RANDOM % 60)) $((RANDOM % 12)) $((RANDOM % 12 + 12)) "$ACME_HOME" "$ACME_HOME" "$ACME_HOME" "$CRON_MARKER"
}

# Prints the current crontab, or nothing when there is none. Fails (so the caller does not overwrite the crontab with a
# partial list) on any other error.
current_crontab() {
  local out
  if out=$(crontab -l 2>&1); then
    printf '%s\n' "$out"
  elif grep -qi 'no crontab' <<<"$out"; then
    :
  else
    die "cannot read the crontab: $out"
  fi
}

install_cron() {
  command -v crontab >/dev/null || die "crontab not found. Run this every day instead: \"$ACME_HOME/acme.sh\" --cron --home \"$ACME_HOME\""
  local existing
  existing=$(current_crontab)
  if grep -qF "$CRON_MARKER" <<<"$existing"; then
    echo "Cron job already present."
    return
  fi
  { [ -n "$existing" ] && printf '%s\n' "$existing"; cron_line; } | crontab -
  echo "Added cron job: $(crontab -l | grep -F "$CRON_MARKER")"
}

remove_cron() {
  command -v crontab >/dev/null || return 0
  local existing
  existing=$(current_crontab)
  grep -qF "$CRON_MARKER" <<<"$existing" || return 0
  { grep -vF "$CRON_MARKER" <<<"$existing" || true; } | crontab -
  echo "Removed the cron job."
}

cmd_install() {
  command -v git >/dev/null || die "git is required"
  command -v curl >/dev/null || die "curl is required"
  command -v openssl >/dev/null || die "openssl is required"
  mkdir -p "$STATE_DIR" "$TLS_DIR"
  chmod 700 "$STATE_DIR" "$TLS_DIR"
  src=$(mktemp -d)
  trap 'rm -rf "$src"' EXIT
  git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$ACME_SH_VERSION" "$ACME_SH_REPO" "$src/acme.sh"
  local head
  head=$(git -C "$src/acme.sh" rev-parse HEAD)
  [ "$head" = "$ACME_SH_COMMIT" ] || die "acme.sh $ACME_SH_VERSION is commit $head, expected $ACME_SH_COMMIT; not installing"
  # --nocron: our own cron entry is added below (acme.sh skips its own when any other acme.sh install already has one).
  # --noprofile: no alias in the shell profile; this copy is only used through this script.
  (cd "$src/acme.sh" && ./acme.sh --install --home "$ACME_HOME" --nocron --noprofile >/dev/null) ||
    die "acme.sh --install failed"
  chmod 700 "$ACME_HOME"
  echo "Installed acme.sh $ACME_SH_VERSION in $ACME_HOME"
  install_cron
}

cmd_issue() {
  need_acme
  check_cname
  read_token
  check_token
  local rc=0
  DEDYN_TOKEN="$DEDYN_TOKEN" acme --issue --server letsencrypt --dns dns_desec --challenge-alias "$CHALLENGE_ALIAS" \
    -d "$DOMAIN" --keylength ec-256 || rc=$?
  # 2 means a valid certificate already exists and is not due for renewal.
  case "$rc" in
    0) ;;
    2) echo "A certificate already exists and is not due for renewal (use: $0 renew --force)." ;;
    *) die "acme.sh --issue failed ($rc)" ;;
  esac
  # Records the destination in acme.sh's domain configuration, so every renewal copies the new files here too.
  acme --install-cert -d "$DOMAIN" --ecc --fullchain-file "$CERT_FILE" --key-file "$KEY_FILE" >/dev/null ||
    die "acme.sh --install-cert failed"
  chmod 600 "$KEY_FILE"
  echo
  cmd_status
}

cmd_renew() {
  need_acme
  local rc=0
  acme --renew -d "$DOMAIN" --ecc "$@" || rc=$?
  case "$rc" in
    0 | 2) ;;
    *) die "acme.sh --renew failed ($rc)" ;;
  esac
}

cmd_status() {
  if [ -r "$CERT_FILE" ]; then
    echo "Certificate: $CERT_FILE"
    echo "Key:         $KEY_FILE"
    openssl x509 -in "$CERT_FILE" -noout -subject -issuer -enddate | sed 's/^/  /'
    openssl x509 -in "$CERT_FILE" -noout -checkend 0 >/dev/null || echo "  EXPIRED"
  else
    echo "No certificate at $CERT_FILE (run: $0 issue)"
  fi
  if [ -x "$ACME_HOME/acme.sh" ]; then
    local next
    next=$(acme --info -d "$DOMAIN" --ecc 2>/dev/null | sed -n 's/^Le_NextRenewTimeStr=//p' | tr -d "'") || true
    [ -n "$next" ] && echo "Next renewal attempt from: $next"
    if command -v crontab >/dev/null && current_crontab | grep -qF "$CRON_MARKER"; then
      echo "Cron job: present"
    else
      echo "Cron job: MISSING (run: $0 install)"
    fi
    if [ -f "$ACME_HOME/cron.log" ]; then
      echo "Last cron run: $(date -r "$ACME_HOME/cron.log" '+%Y-%m-%d %H:%M')"
      grep -iE 'error|fail' "$ACME_HOME/cron.log" | sed 's/^/  /' || true
    fi
  else
    echo "acme.sh is not installed (run: $0 install)"
  fi
}

cmd_set_token() {
  need_acme
  read_token
  check_token
  local conf="$ACME_HOME/account.conf" tmp
  tmp=$(mktemp "$ACME_HOME/account.conf.XXXXXX")
  { grep -v '^SAVED_DEDYN_TOKEN=' "$conf" || true; printf "SAVED_DEDYN_TOKEN='%s'\n" "$DEDYN_TOKEN"; } >"$tmp"
  chmod 600 "$tmp"
  mv "$tmp" "$conf"
  echo "Stored the new token in $conf. It is used from the next renewal on."
}

cmd_uninstall() {
  # Not acme.sh --uninstall: that removes every acme.sh cron job, including ones that belong to other installations.
  remove_cron
  rm -rf "$STATE_DIR"
  echo "Removed $STATE_DIR. Delete the deSEC token as well if it is no longer needed."
}

case "${1:-}" in
  install) cmd_install ;;
  issue) cmd_issue ;;
  renew) shift; cmd_renew "$@" ;;
  status) cmd_status ;;
  set-token) cmd_set_token ;;
  uninstall) cmd_uninstall ;;
  *) sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//' >&2; exit 64 ;;
esac
