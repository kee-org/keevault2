#!/usr/bin/env bash
# Stage 0A driver (plan D7, prototype questions 4 and 5). Throwaway.
#
# Starts, in one process tree and in the background: a real OpenSSH ssh-agent (upstream, holds the test key), the
# Dart logging agent (tool/ssh_agent_spikes/unix_socket_spike.dart serve) and a non-root sshd on 127.0.0.1. Then runs
# ssh, ssh-add and PuTTY plink against the Dart agent and records which agent messages each client sends, in what
# order, and how long each waits on an agent that never replies (capped at 120 s).
#
# Environment (all optional):
#   DART       dart command (default: "fvm dart")
#   SSHD       sshd binary (default: sshd on PATH)
#   PLINK      PuTTY plink binary (default: plink on PATH)
#   WORK       working directory (default: a fresh directory under $TMPDIR)
#   SKIP_WAIT  set to 1 to skip the 120 s silent-agent timing phase
#
# Logs: $WORK/phase-*.log. Everything the Dart agent logs is types, names and lengths only.

set -u

SCRIPT_DIR=$(cd "$(dirname "$0")" && pwd)
REPO=$(cd "$SCRIPT_DIR/../.." && pwd)
read -r -a DART_CMD <<< "${DART:-fvm dart}"
SSHD=${SSHD:-$(command -v sshd || echo /usr/sbin/sshd)}
PLINK=${PLINK:-$(command -v plink || echo plink)}
WORK=${WORK:-$(mktemp -d "${TMPDIR:-/tmp}/kvspike0a.XXXXXX")}
PORT=$((20000 + RANDOM % 20000))
ME=$(id -un)
BIN="$WORK/kvagent"
PIDS=()

cleanup() {
  for p in "${PIDS[@]:-}"; do
    [ -n "$p" ] && kill "$p" 2>/dev/null
  done
  sleep 1
  for p in "${PIDS[@]:-}"; do
    [ -n "$p" ] && kill -9 "$p" 2>/dev/null
  done
}
trap cleanup EXIT

wait_for_socket() {
  for _ in $(seq 1 100); do
    [ -S "$1" ] && return 0
    sleep 0.1
  done
  echo "timed out waiting for socket $1" >&2
  return 1
}

echo "== work dir: $WORK  port: $PORT  user: $ME  sshd: $SSHD  plink: $PLINK"
echo "== ssh: $(ssh -V 2>&1)  sshd: $("$SSHD" -V 2>&1 | head -1)  plink: $("$PLINK" --version 2>&1 | head -1)"

# 1. Keys and config
ssh-keygen -q -t ed25519 -N '' -C kvspike-host -f "$WORK/hostkey" || exit 1
ssh-keygen -q -t ed25519 -N '' -C kvspike-client -f "$WORK/client_key" || exit 1
cp "$WORK/client_key.pub" "$WORK/authorized_keys"
HOSTFP=$(ssh-keygen -lf "$WORK/hostkey.pub" | awk '{print $2}')
echo "== host key fingerprint $HOSTFP"

cat > "$WORK/sshd_config" <<EOF
Port $PORT
ListenAddress 127.0.0.1
HostKey $WORK/hostkey
PidFile $WORK/sshd.pid
UsePAM no
StrictModes no
AuthorizedKeysFile $WORK/authorized_keys
PubkeyAuthentication yes
PasswordAuthentication no
KbdInteractiveAuthentication no
LogLevel VERBOSE
EOF

# 2. Compile the Dart agent (native exe, so the process we kill is the agent itself)
(cd "$REPO" && "${DART_CMD[@]}" compile exe tool/ssh_agent_spikes/unix_socket_spike.dart -o "$BIN") \
  > "$WORK/compile.log" 2>&1 || { echo "compile failed"; cat "$WORK/compile.log"; exit 1; }
echo "== compiled agent: $BIN"

# 3. Upstream real ssh-agent holding the test key
ssh-agent -D -a "$WORK/upstream.sock" > "$WORK/upstream-agent.log" 2>&1 &
PIDS+=($!)
wait_for_socket "$WORK/upstream.sock" || exit 1
SSH_AUTH_SOCK="$WORK/upstream.sock" ssh-add "$WORK/client_key" 2>&1 | sed 's/^/== upstream ssh-add: /'

# 4. sshd
"$SSHD" -D -e -f "$WORK/sshd_config" > "$WORK/sshd.log" 2>&1 &
PIDS+=($!)
for _ in $(seq 1 100); do
  (exec 3<>"/dev/tcp/127.0.0.1/$PORT") 2>/dev/null && break
  sleep 0.1
done
if ! (exec 3<>"/dev/tcp/127.0.0.1/$PORT") 2>/dev/null; then
  echo "== sshd did not listen; log follows"
  cat "$WORK/sshd.log"
  exit 2
fi
echo "== sshd listening on 127.0.0.1:$PORT"

SSH_OPTS=(-F /dev/null -o BatchMode=yes -o StrictHostKeyChecking=no -o "UserKnownHostsFile=$WORK/known_hosts"
  -o PasswordAuthentication=no -o IdentitiesOnly=no -p "$PORT")

# Phase A: proxy agent (answers identities, forwards signing to the upstream agent)
"$BIN" serve --socket "$WORK/proxy.sock" --pub "$WORK/client_key.pub" --upstream "$WORK/upstream.sock" \
  --mode proxy > "$WORK/phase-A-agent.log" 2>&1 &
PIDS+=($!)
wait_for_socket "$WORK/proxy.sock" || exit 1
echo "== phase A: proxy agent"

echo "== A1 ssh-add -l via SSH_AUTH_SOCK:"
SSH_AUTH_SOCK="$WORK/proxy.sock" timeout 20 ssh-add -l; echo "rc=$?"
echo "== A2 ssh -vvv with IdentityAgent:"
timeout 60 ssh "${SSH_OPTS[@]}" -o "IdentityAgent=$WORK/proxy.sock" -vvv -E "$WORK/phase-A-ssh-verbose.log" \
  "$ME@127.0.0.1" echo kv-ok; echo "rc=$?"
echo "== A3 plink -agent (SSH_AUTH_SOCK):"
SSH_AUTH_SOCK="$WORK/proxy.sock" timeout 60 "$PLINK" -agent -batch -ssh -P "$PORT" -hostkey "$HOSTFP" \
  "$ME@127.0.0.1" echo kv-ok; echo "rc=$?"
sleep 1
echo "== A4 agent message log (types, names, lengths only):"
cat "$WORK/phase-A-agent.log"
echo "== A5 ssh debug lines about the agent (phase A):"
grep -i "agent\|session-bind\|sign" "$WORK/phase-A-ssh-verbose.log" | grep -v "debug3: .*sshbuf" | head -60

# Phase B: same as A, but every EXTENSION request is answered with FAILURE
"$BIN" serve --socket "$WORK/fail.sock" --pub "$WORK/client_key.pub" --upstream "$WORK/upstream.sock" \
  --mode proxy --fail-extensions > "$WORK/phase-B-agent.log" 2>&1 &
PIDS+=($!)
wait_for_socket "$WORK/fail.sock" || exit 1
echo "== phase B: extensions answered with FAILURE"
timeout 60 ssh "${SSH_OPTS[@]}" -o "IdentityAgent=$WORK/fail.sock" -vvv -E "$WORK/phase-B-ssh-verbose.log" \
  "$ME@127.0.0.1" echo kv-ok; echo "B1 ssh rc=$?"
SSH_AUTH_SOCK="$WORK/fail.sock" timeout 60 "$PLINK" -agent -batch -ssh -P "$PORT" -hostkey "$HOSTFP" \
  "$ME@127.0.0.1" echo kv-ok; echo "B2 plink rc=$?"
sleep 1
echo "== B3 agent message log (phase B):"
cat "$WORK/phase-B-agent.log"

# Phase C: silent agent, never replies. Measures how long each client waits (cap 120 s).
if [ "${SKIP_WAIT:-0}" != "1" ]; then
  "$BIN" serve --socket "$WORK/silent.sock" --pub "$WORK/client_key.pub" --mode silent \
    > "$WORK/phase-C-agent.log" 2>&1 &
  PIDS+=($!)
  wait_for_socket "$WORK/silent.sock" || exit 1
  echo "== phase C: silent agent, timing (cap 120 s each, run in parallel)"
  t0=$(date +%s.%N)
  (SSH_AUTH_SOCK="$WORK/silent.sock" timeout 120 ssh-add -l > "$WORK/C-sshadd.out" 2>&1; echo $? > "$WORK/C-sshadd.rc") &
  CPIDS=($!)
  (timeout 120 ssh "${SSH_OPTS[@]}" -o "IdentityAgent=$WORK/silent.sock" "$ME@127.0.0.1" echo kv-ok \
    > "$WORK/C-ssh.out" 2>&1; echo $? > "$WORK/C-ssh.rc") &
  CPIDS+=($!)
  (SSH_AUTH_SOCK="$WORK/silent.sock" timeout 120 "$PLINK" -agent -batch -ssh -P "$PORT" -hostkey "$HOSTFP" \
    "$ME@127.0.0.1" echo kv-ok > "$WORK/C-plink.out" 2>&1; echo $? > "$WORK/C-plink.rc") &
  CPIDS+=($!)
  wait "${CPIDS[@]}"
  t1=$(date +%s.%N)
  for name in sshadd ssh plink; do
    echo "C $name: rc=$(cat "$WORK/C-$name.rc") (124 = timed out at 120 s), output: $(head -c 200 "$WORK/C-$name.out")"
  done
  echo "C total wall time (all three in parallel): $(awk -v a="$t0" -v b="$t1" 'BEGIN{printf "%.1f", b-a}') s"
  sleep 1
  echo "== C agent message log (silent agent):"
  cat "$WORK/phase-C-agent.log"
fi

echo "== done; logs in $WORK"
