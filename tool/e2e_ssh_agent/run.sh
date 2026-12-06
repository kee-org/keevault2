#!/usr/bin/env bash
# Runs the SSH agent end-to-end test (test/ssh_agent/e2e, tag `e2e`) against real OpenSSH and PuTTY clients on this
# machine: the real controller, key registry and Unix listener, a throwaway sshd, ssh, ssh-add, ssh-keygen, git and plink.
# See tool/e2e_ssh_agent/README.md.
#
# Environment (all optional):
#   SSHD        sshd binary. Default: sshd on PATH, else /usr/sbin/sshd. Without one the test group is skipped.
#   PLINK       PuTTY plink binary. Default: plink on PATH. Without one only the plink case is skipped.
#   FLUTTER     the flutter command (default: "fvm flutter")
#   KV_SSH_CRYPTO_LIB
#               the native signer library. When it is unset and cargo is installed, native/kv_ssh_crypto is built
#               (release) and its library is used, so the native signer is exercised. Set it to a path to use that
#               library instead of building. Leave it unset with no cargo to exercise the Dart signer.
#
# Run it outside the Bash sandbox (the sockets, sshd and the Flutter SDK cache need it). Any arguments are passed to
# `flutter test`, e.g. --plain-name 'ssh-add'.

set -eu

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$SCRIPT_DIR/../.." && pwd)
read -r -a FLUTTER_CMD <<< "${FLUTTER:-fvm flutter}"

SSHD=${SSHD:-$(command -v sshd || true)}
if [ -z "$SSHD" ] && [ -x /usr/sbin/sshd ]; then
  SSHD=/usr/sbin/sshd
fi
PLINK=${PLINK:-$(command -v plink || true)}
export SSHD PLINK

if [ -z "${KV_SSH_CRYPTO_LIB:-}" ]; then
  if command -v cargo >/dev/null 2>&1; then
    echo "== building native/kv_ssh_crypto (release)"
    (cd "$REPO/native/kv_ssh_crypto" && cargo build --release)
    case "$(uname -s)" in
      Darwin) LIB=libkv_ssh_crypto.dylib ;;
      MINGW*|MSYS*|CYGWIN*) LIB=kv_ssh_crypto.dll ;;
      *) LIB=libkv_ssh_crypto.so ;;
    esac
    KV_SSH_CRYPTO_LIB="$REPO/native/kv_ssh_crypto/target/release/$LIB"
    export KV_SSH_CRYPTO_LIB
  else
    echo "== cargo not found: the Dart signer is used (KV_SSH_CRYPTO_LIB unset)"
  fi
fi
echo "== sshd: ${SSHD:-<none, the group will skip>}"
echo "== plink: ${PLINK:-<none, the plink case will skip>}"
echo "== native signer library: ${KV_SSH_CRYPTO_LIB:-<unset>}"

cd "$REPO"
exec "${FLUTTER_CMD[@]}" test -t e2e test/ssh_agent/e2e/ "$@"
