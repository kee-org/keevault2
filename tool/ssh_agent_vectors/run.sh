#!/usr/bin/env bash
# Regenerates the SSH key-format and signature vectors in test/ssh_agent/vectors/ (see README.md).
#
# Every key is generated here, from scratch, on each run. File names, formats and expectations are fixed; the key
# bytes are random, so a rerun changes the key files and manifest.json fingerprints, and the tests read the
# committed files. Every key is TEST DATA. Passphrase for encrypted keys: "correct horse".
#
# Needs: ssh-keygen, ssh-agent, ssh-add (OpenSSH 9.x), openssl 3.x, python3 (standard library) and puttygen 0.81.
#   PUTTYGEN   path to puttygen (default: puttygen on PATH)
#
# The ssh-agent step binds a Unix socket under $TMPDIR. Sandboxes that deny socket bind must be turned off for this
# run; the socket and every file it touches stay under $TMPDIR and are removed at the end.
#
#   PUTTYGEN=/path/to/puttygen bash tool/ssh_agent_vectors/run.sh
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
OUT="$REPO/test/ssh_agent/vectors"
PUTTYGEN="${PUTTYGEN:-puttygen}"
PASS_TEXT="correct horse"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/ssh_agent_vectors.XXXXXX")"
AGENT_PID=""

cleanup() {
    if [ -n "$AGENT_PID" ]; then kill "$AGENT_PID" 2>/dev/null || true; fi
    rm -rf "$WORK"
}
trap cleanup EXIT

for tool in ssh-keygen ssh-agent ssh-add openssl python3; do
    command -v "$tool" >/dev/null || { echo "missing tool: $tool" >&2; exit 1; }
done
command -v "$PUTTYGEN" >/dev/null || { echo "missing puttygen (set PUTTYGEN)" >&2; exit 1; }

py() { python3 "$HERE/vectors.py" "$@"; }
# puttygen writes a random seed under $HOME; keep that out of the real home directory.
PG() { HOME="$WORK/home" "$PUTTYGEN" "$@"; }

TOOLS=(
    "ssh=$(ssh -V 2>&1 | head -n 1)"
    "openssl=$(openssl version)"
    "puttygen=$(PG --help 2>&1 | grep -m 1 -o 'Release [0-9.]*' || true)"
)

rm -rf "$OUT"
mkdir -p "$OUT"/{openssh,pem,pkcs8,ppk,sshsig,unsupported} "$WORK/home"
printf '%s' "$PASS_TEXT" > "$WORK/pass"
: > "$WORK/nopass"
ENTRIES="$WORK/entries.tsv"
SSHSIG="$WORK/sshsig.tsv"
: > "$ENTRIES"
: > "$SSHSIG"

fail() { echo "FAILED: $*" >&2; exit 1; }

# OpenSSH public key line (type and base64 only) of a .pub file.
pub_of() { awk '{ print $1 " " $2 }' "$1"; }

# SSH fingerprint line fields (bits, SHA256 fingerprint) of a public key line, from ssh-keygen -lf.
fingerprint_of() {
    printf '%s\n' "$1" > "$WORK/fp.pub"
    ssh-keygen -lf "$WORK/fp.pub" | awk '{ print $1 "\t" $2 }'
}

# record <file relative to vectors> <format> <cipher> <kdf> <passphrase or ""> <expect> <extra k=v;...> <public line>
record() {
    local rel="$1" fmt="$2" cipher="$3" kdf="$4" pass="$5" expect="$6" extra="$7" pub="$8"
    local bits fp src
    # A PEM or PPK made from an OpenSSH key must carry that key's public key.
    src="$(printf '%s\n' "$extra" | tr ';' '\n' | sed -n 's/^source=//p')"
    if [[ "$src" == openssh/*_plain ]]; then
        [ "$(pub_of "$OUT/$src.pub")" = "$pub" ] || fail "$rel does not carry the public key of $src"
    fi
    IFS=$'\t' read -r bits fp < <(fingerprint_of "$pub")
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$rel" "$fmt" "$bits" "$fp" "$cipher" "$kdf" "$pass" "$expect" "$extra" "$pub" >> "$ENTRIES"
}

# Map a key id to ssh-keygen arguments.
keygen_args() {
    case "$1" in
        ed25519-256) echo "-t ed25519" ;;
        ecdsa-256) echo "-t ecdsa -b 256" ;;
        ecdsa-384) echo "-t ecdsa -b 384" ;;
        ecdsa-521) echo "-t ecdsa -b 521" ;;
        rsa-2048) echo "-t rsa -b 2048" ;;
        rsa-3072) echo "-t rsa -b 3072" ;;
        rsa-4096) echo "-t rsa -b 4096" ;;
        *) fail "unknown key id $1" ;;
    esac
}

KEYS="ed25519-256 ecdsa-256 ecdsa-384 ecdsa-521 rsa-2048 rsa-3072 rsa-4096"
ENC_KEYS="ed25519-256 ecdsa-256 rsa-2048"

echo "== OpenSSH keys"
for K in $KEYS; do
    # shellcheck disable=SC2046
    ssh-keygen -q $(keygen_args "$K") -N '' -C kee-vault-test-key -f "$OUT/openssh/${K}_plain"
    record "openssh/${K}_plain" openssh none none "" parse "" "$(pub_of "$OUT/openssh/${K}_plain.pub")"
done

for K in $ENC_KEYS; do
    for C in aes256-ctr aes256-cbc aes256-gcm@openssh.com chacha20-poly1305@openssh.com; do
        tag="${C%@*}"
        # shellcheck disable=SC2046
        ssh-keygen -q $(keygen_args "$K") -Z "$C" -a 16 -N "$PASS_TEXT" -C kee-vault-test-key \
            -f "$OUT/openssh/${K}_${tag}"
        record "openssh/${K}_${tag}" openssh "$C" "bcrypt rounds=16" "$PASS_TEXT" parse "" \
            "$(pub_of "$OUT/openssh/${K}_${tag}.pub")"
    done
done
for R in 1 256; do
    ssh-keygen -q -t ed25519 -Z aes256-ctr -a "$R" -N "$PASS_TEXT" -C kee-vault-test-key \
        -f "$OUT/openssh/ed25519-256_aes256-ctr_rounds$R"
    record "openssh/ed25519-256_aes256-ctr_rounds$R" openssh aes256-ctr "bcrypt rounds=$R" "$PASS_TEXT" parse "" \
        "$(pub_of "$OUT/openssh/ed25519-256_aes256-ctr_rounds$R.pub")"
done

echo "== OpenSSH certificates"
ssh-keygen -q -t ed25519 -N '' -C kee-vault-test-ca -f "$WORK/ca"
cp "$WORK/ca.pub" "$OUT/openssh/ca-ed25519.pub"
for K in $KEYS; do
    ssh-keygen -q -s "$WORK/ca" -I "kee-vault-test-$K" -n user -z 1 "$OUT/openssh/${K}_plain.pub"
    cert="$OUT/openssh/${K}_plain-cert.pub"
    [ -f "$cert" ] || fail "no certificate written for $K"
    plain_fp="$(fingerprint_of "$(pub_of "$OUT/openssh/${K}_plain.pub")")"
    cert_fp="$(fingerprint_of "$(pub_of "$cert")")"
    [ "$plain_fp" = "$cert_fp" ] || fail "certificate fingerprint differs from its key for $K"
    record "openssh/${K}_plain-cert.pub" openssh-cert none none "" parse \
        "signed_by=openssh/ca-ed25519.pub;certificate_of=openssh/${K}_plain.pub" "$(pub_of "$cert")"
done

echo "== PEM"
cp "$OUT/openssh/rsa-2048_plain" "$OUT/pem/rsa-2048_plain.pem"
ssh-keygen -q -p -m PEM -N '' -f "$OUT/pem/rsa-2048_plain.pem" >/dev/null
cp "$OUT/openssh/rsa-4096_plain" "$OUT/pem/rsa-4096_encrypted.pem"
ssh-keygen -q -p -m PEM -N "$PASS_TEXT" -f "$OUT/pem/rsa-4096_encrypted.pem" >/dev/null
cp "$OUT/openssh/ecdsa-256_plain" "$OUT/pem/ecdsa-256_plain.pem"
ssh-keygen -q -p -m PEM -N '' -f "$OUT/pem/ecdsa-256_plain.pem" >/dev/null
cp "$OUT/openssh/ecdsa-384_plain" "$OUT/pem/ecdsa-384_encrypted.pem"
ssh-keygen -q -p -m PEM -N "$PASS_TEXT" -f "$OUT/pem/ecdsa-384_encrypted.pem" >/dev/null
cp "$OUT/openssh/ecdsa-521_plain" "$OUT/pem/ecdsa-521_plain.pem"
ssh-keygen -q -p -m PEM -N '' -f "$OUT/pem/ecdsa-521_plain.pem" >/dev/null
# openssl writes traditional PEM (PKCS#1 / SEC1) with AES-256-CBC; ssh-keygen writes AES-128-CBC
openssl rsa -in "$OUT/pem/rsa-2048_plain.pem" -traditional -aes256 -passout "file:$WORK/pass" \
    -out "$OUT/pem/rsa-2048_openssl-aes256.pem" 2>/dev/null
openssl ec -in "$OUT/pem/ecdsa-521_plain.pem" -aes256 -passout "file:$WORK/pass" \
    -out "$OUT/pem/ecdsa-521_openssl-aes256.pem" 2>/dev/null
grep -q '^-----BEGIN EC PRIVATE KEY-----' "$OUT/pem/ecdsa-521_openssl-aes256.pem" \
    || fail "openssl ec did not write a traditional EC PEM"
grep -q '^-----BEGIN RSA PRIVATE KEY-----' "$OUT/pem/rsa-2048_openssl-aes256.pem" \
    || fail "openssl rsa did not write a traditional RSA PEM"

for f in "$OUT"/pem/*.pem; do
    rel="pem/$(basename "$f")"
    dek="$(awk -F': ' '/^DEK-Info:/ { split($2, a, ","); print a[1] }' "$f")"
    if [ -n "$dek" ]; then
        cipher="$dek"; kdf="EVP_BytesToKey md5"; pass="$PASS_TEXT"
        pub="$(ssh-keygen -y -P "$PASS_TEXT" -f "$f" | awk '{ print $1 " " $2 }')"
    else
        cipher="none"; kdf="none"; pass=""
        pub="$(ssh-keygen -y -f "$f" | awk '{ print $1 " " $2 }')"
    fi
    case "$(basename "$f")" in
        rsa-2048_openssl-aes256.pem|ecdsa-521_openssl-aes256.pem) writer="openssl" ;;
        *) writer="ssh-keygen" ;;
    esac
    source="openssh/$(basename "$f" .pem | sed -e 's/_openssl-aes256//' -e 's/_encrypted//' -e 's/_plain//')_plain"
    record "$rel" pem "$cipher" "$kdf" "$pass" parse "writer=$writer;source=$source" "$pub"
done

echo "== PKCS#8"
genpkey_args() {
    case "$1" in
        rsa-2048) echo "-algorithm RSA -pkeyopt rsa_keygen_bits:2048" ;;
        ecdsa-256) echo "-algorithm EC -pkeyopt ec_paramgen_curve:P-256" ;;
        ed25519-256) echo "-algorithm ED25519" ;;
    esac
}
for K in rsa-2048 ecdsa-256 ed25519-256; do
    # shellcheck disable=SC2046
    openssl genpkey $(genpkey_args "$K") -out "$OUT/pkcs8/${K}_plain.pem" 2>/dev/null
    openssl pkcs8 -topk8 -v2 aes-256-cbc -v2prf hmacWithSHA256 -in "$OUT/pkcs8/${K}_plain.pem" \
        -out "$OUT/pkcs8/${K}_pbes2.pem" -passout "file:$WORK/pass"
    pub="$(py pkcs8-pub "$OUT/pkcs8/${K}_plain.pem")"
    record "pkcs8/${K}_plain.pem" pkcs8 none none "" parse "writer=openssl" "$pub"
    pub="$(py pkcs8-pub "$OUT/pkcs8/${K}_pbes2.pem" --passfile "$WORK/pass")"
    record "pkcs8/${K}_pbes2.pem" pkcs8 "pbes2 aes-256-cbc" "pbes2 pbkdf2 hmacWithSHA256" "$PASS_TEXT" parse \
        "writer=openssl" "$pub"
done

echo "== PPK"
ppk_variant() {  # ppk_variant <key id> <name> <encrypted: yes|no> <puttygen --ppk-param value or ->
    local K="$1" name="$2" enc="$3" params="$4"
    local file="$OUT/ppk/${K}_${name}.ppk" pass_file="$WORK/nopass" args=()
    if [ "$enc" = yes ]; then pass_file="$WORK/pass"; fi
    if [ "$params" != "-" ]; then args+=(--ppk-param "$params"); fi
    PG "$OUT/openssh/${K}_plain" -O private -q -o "$file" --new-passphrase "$pass_file" "${args[@]}"
    local header version encryption kdf cipher pass extra
    header="$(head -n 1 "$file")"
    version="${header##*-File-}"; version="${version%%:*}"
    encryption="$(awk -F': ' '/^Encryption:/ { print $2 }' "$file")"
    if [ "$version" = 3 ]; then
        kdf="$(awk -F': ' '/^Key-Derivation:/ { print $2 }' "$file")"
        kdf="${kdf:-none}"
        extra="$(awk -F': ' -v src="openssh/${K}_plain" '
            /^Argon2-Memory:/ { m = $2 } /^Argon2-Passes:/ { p = $2 } /^Argon2-Parallelism:/ { q = $2 }
            END { printf "source=%s;ppk_version=3;memory=%s;passes=%s;parallelism=%s", src, m, p, q }' "$file")"
    else
        kdf="none"
        if [ "$enc" = yes ]; then kdf="ppk v2 sha1 (no parameters)"; fi
        extra="source=openssh/${K}_plain;ppk_version=$version"
    fi
    cipher="$encryption"
    pass=""; if [ "$enc" = yes ]; then pass="$PASS_TEXT"; fi
    record "ppk/${K}_${name}.ppk" ppk "$cipher" "$kdf" "$pass" parse "$extra" \
        "$(PG "$file" -O public-openssh -q | awk '{ print $1 " " $2 }')"
}
for K in ed25519-256 ecdsa-256 rsa-2048; do
    ppk_variant "$K" v2_plain no version=2
    ppk_variant "$K" v2_encrypted yes version=2
    ppk_variant "$K" v3_plain no -
    ppk_variant "$K" v3_argon2id yes kdf=argon2id,memory=8192,passes=2,parallelism=1
    ppk_variant "$K" v3_argon2i yes kdf=argon2i,memory=8192,passes=2,parallelism=1
done

echo "== unsupported samples"
ssh-keygen -q -t dsa -b 1024 -N '' -C kee-vault-test-key -f "$OUT/unsupported/dsa-1024_plain"
record "unsupported/dsa-1024_plain" openssh none none "" unsupported "source=ssh-keygen -t dsa" \
    "$(pub_of "$OUT/unsupported/dsa-1024_plain.pub")"
py sk-line "$OUT/unsupported/sk-ssh-ed25519.pub"
record "unsupported/sk-ssh-ed25519.pub" openssh-public-only none none "" unsupported \
    "source=hand-written from PROTOCOL.u2f layout" "$(pub_of "$OUT/unsupported/sk-ssh-ed25519.pub")"

echo "== SSHSIG"
printf 'Kee Vault SSHSIG test message\n' > "$WORK/msg"
for K in $KEYS; do
    for NS in git file; do
        msg="sshsig/${K}_${NS}.msg"
        cp "$WORK/msg" "$OUT/$msg"
        ssh-keygen -Y sign -f "$OUT/openssh/${K}_plain" -n "$NS" "$OUT/$msg" >/dev/null 2>&1
        ssh-keygen -Y check-novalidate -n "$NS" -s "$OUT/$msg.sig" < "$OUT/$msg" >/dev/null 2>&1 \
            || fail "SSHSIG check failed for $K ($NS)"
        printf '%s\t%s\t%s\t%s\n' "$msg" "$msg.sig" "$NS" "openssh/${K}_plain.pub" >> "$SSHSIG"
    done
done

echo "== signatures from ssh-agent"
AGENT_SOCK="$WORK/agent.sock"
ssh-agent -a "$AGENT_SOCK" -s > "$WORK/agent.env"
# shellcheck disable=SC1091
. "$WORK/agent.env" >/dev/null
AGENT_PID="$SSH_AGENT_PID"
for K in $KEYS; do
    # ssh-add also loads the -cert.pub that sits beside each key
    SSH_AUTH_SOCK="$AGENT_SOCK" ssh-add -q "$OUT/openssh/${K}_plain"
done
py agent-sign "$AGENT_SOCK" "$OUT" "$OUT/signatures.json"
kill "$AGENT_PID" 2>/dev/null || true
AGENT_PID=""

echo "== manifest"
py manifest "$ENTRIES" "$SSHSIG" "$OUT/manifest.json" --dir "$OUT" \
    --tool "${TOOLS[0]}" --tool "${TOOLS[1]}" --tool "${TOOLS[2]}"
echo "wrote $OUT/manifest.json, $OUT/signatures.json and the key files under $OUT"
