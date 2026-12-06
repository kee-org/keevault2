#!/usr/bin/env python3
"""Helpers for tool/ssh_agent_vectors/run.sh. Standard library only. Test data only.

Subcommands:
  pkcs8-pub FILE [--passfile PASSFILE]
      Print the OpenSSH public key line of a PKCS#8 private key (openssl reads the key).
      OpenSSH 9.6 cannot read PKCS#8 Ed25519 keys, so the line is built here from the SubjectPublicKeyInfo.
  sk-line FILE
      Write a hand-made sk-ssh-ed25519@openssh.com public key line (PROTOCOL.u2f layout), for rejection tests.
  agent-sign SOCK DIR OUT
      Sign fixed data with the identities of a running ssh-agent (SIGN_REQUEST, RFC 4253/9.1 framing),
      verify every signature with openssl against the matching public key, and write OUT (signatures.json).
  manifest ENTRIES SSHSIG OUT [--tool NAME=VALUE]...
      Write manifest.json from the TSV rows that run.sh records.
"""

import argparse
import base64
import glob
import hashlib
import json
import os
import shutil
import socket
import struct
import subprocess
import sys
import tempfile

AGENT_DATA = b'Kee Vault SSH agent signing vector\n'

OID_ED25519 = bytes.fromhex('2b6570')
OID_RSA = bytes.fromhex('2a864886f70d010101')
OID_EC = bytes.fromhex('2a8648ce3d0201')
# ssh curve name -> (curve OID content, hash openssl uses for ECDSA on that curve)
CURVES = {
    'nistp256': (bytes.fromhex('2a8648ce3d030107'), 'sha256'),
    'nistp384': (bytes.fromhex('2b81040022'), 'sha384'),
    'nistp521': (bytes.fromhex('2b81040023'), 'sha512'),
}
# RSA signature algorithm name per agent flag (RFC 8332 and RFC 9987)
RSA_ALGS = {0: b'ssh-rsa', 2: b'rsa-sha2-256', 4: b'rsa-sha2-512'}
RSA_DIGESTS = {b'ssh-rsa': 'sha1', b'rsa-sha2-256': 'sha256', b'rsa-sha2-512': 'sha512'}


# ---------------------------------------------------------------- SSH wire format


def sshstr(b):
    return struct.pack('>I', len(b)) + b


def mpint(unsigned):
    b = unsigned.lstrip(b'\x00')
    if b and b[0] & 0x80:
        b = b'\x00' + b
    return sshstr(b)


class Reader:
    def __init__(self, data):
        self.data = data
        self.pos = 0

    def take(self, n):
        if n < 0 or self.pos + n > len(self.data):
            raise ValueError('truncated SSH data')
        out = self.data[self.pos:self.pos + n]
        self.pos += n
        return out

    def u32(self):
        return struct.unpack('>I', self.take(4))[0]

    def string(self):
        return self.take(self.u32())


def publine(blob):
    return f"{Reader(blob).string().decode()} {base64.b64encode(blob).decode()}"


def read_pub_blob(path):
    with open(path) as f:
        return base64.b64decode(f.read().split()[1])


# ---------------------------------------------------------------- DER


def der(tag, content):
    n = len(content)
    if n < 0x80:
        head = bytes([n])
    else:
        lb = n.to_bytes((n.bit_length() + 7) // 8, 'big')
        head = bytes([0x80 | len(lb)]) + lb
    return bytes([tag]) + head + content


def der_int(unsigned):
    b = unsigned.lstrip(b'\x00') or b'\x00'
    if b[0] & 0x80:
        b = b'\x00' + b
    return der(0x02, b)


def der_read(buf, pos=0):
    tag = buf[pos]
    first = buf[pos + 1]
    pos += 2
    if first & 0x80:
        nb = first & 0x7F
        n = int.from_bytes(buf[pos:pos + nb], 'big')
        pos += nb
    else:
        n = first
    if pos + n > len(buf):
        raise ValueError('truncated DER')
    return tag, buf[pos:pos + n], pos + n


def der_children(buf):
    out = []
    pos = 0
    while pos < len(buf):
        tag, body, pos = der_read(buf, pos)
        out.append((tag, body))
    return out


def spki_from_blob(blob):
    """SubjectPublicKeyInfo (DER) for an OpenSSH public key blob (ed25519, rsa, ecdsa)."""
    r = Reader(blob)
    kind = r.string()
    if kind == b'ssh-ed25519':
        key = r.string()
        return der(0x30, der(0x30, der(0x06, OID_ED25519)) + der(0x03, b'\x00' + key))
    if kind == b'ssh-rsa':
        e = r.string()
        n = r.string()
        rsa = der(0x30, der_int(n) + der_int(e))
        alg = der(0x30, der(0x06, OID_RSA) + der(0x05, b''))
        return der(0x30, alg + der(0x03, b'\x00' + rsa))
    if kind.startswith(b'ecdsa-sha2-'):
        curve = r.string().decode()
        point = r.string()
        alg = der(0x30, der(0x06, OID_EC) + der(0x06, CURVES[curve][0]))
        return der(0x30, alg + der(0x03, b'\x00' + point))
    raise ValueError('unsupported key type for openssl')


def blob_from_spki(spki):
    """OpenSSH public key blob from a SubjectPublicKeyInfo (DER)."""
    _, outer, _ = der_read(spki)
    children = der_children(outer)
    alg = children[0][1]
    key = children[1][1][1:]  # skip the unused-bits byte
    alg_parts = der_children(alg)
    oid = alg_parts[0][1]
    if oid == OID_ED25519:
        return sshstr(b'ssh-ed25519') + sshstr(key)
    if oid == OID_RSA:
        _, rsa_body, _ = der_read(key)
        nums = der_children(rsa_body)
        return sshstr(b'ssh-rsa') + mpint(nums[1][1]) + mpint(nums[0][1])
    if oid == OID_EC:
        for name, (curve_oid, _) in CURVES.items():
            if alg_parts[1][1] == curve_oid:
                return sshstr(f'ecdsa-sha2-{name}'.encode()) + sshstr(name.encode()) + sshstr(key)
        raise ValueError('unknown EC curve')
    raise ValueError('unknown public key algorithm')


def pem_public(blob):
    b64 = base64.b64encode(spki_from_blob(blob)).decode()
    lines = [b64[i:i + 64] for i in range(0, len(b64), 64)]
    return '-----BEGIN PUBLIC KEY-----\n' + '\n'.join(lines) + '\n-----END PUBLIC KEY-----\n'


# ---------------------------------------------------------------- commands


def cmd_pkcs8_pub(args):
    cmd = ['openssl', 'pkey', '-in', args.file, '-pubout', '-outform', 'DER']
    if args.passfile:
        cmd += ['-passin', 'file:' + args.passfile]
    spki = subprocess.run(cmd, check=True, capture_output=True).stdout
    print(publine(blob_from_spki(spki)))


def cmd_sk_line(args):
    key = hashlib.sha256(b'kee vault sk-ssh-ed25519 sample, unsupported').digest()
    blob = sshstr(b'sk-ssh-ed25519@openssh.com') + sshstr(key) + sshstr(b'ssh:')
    with open(args.file, 'w') as f:
        f.write(f'{publine(blob)} kee-vault-test-key\n')


class Agent:
    def __init__(self, path):
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.connect(path)

    def _recv_exact(self, n):
        buf = b''
        while len(buf) < n:
            chunk = self.sock.recv(n - len(buf))
            if not chunk:
                raise RuntimeError('agent closed the connection')
            buf += chunk
        return buf

    def request(self, body):
        self.sock.sendall(struct.pack('>I', len(body)) + body)
        (n,) = struct.unpack('>I', self._recv_exact(4))
        return self._recv_exact(n)

    def identities(self):
        resp = self.request(bytes([11]))  # SSH_AGENTC_REQUEST_IDENTITIES
        if resp[:1] != bytes([12]):  # SSH_AGENT_IDENTITIES_ANSWER
            raise RuntimeError(f'agent replied type {resp[:1].hex()} to REQUEST_IDENTITIES')
        r = Reader(resp[1:])
        blobs = []
        for _ in range(r.u32()):
            blobs.append(r.string())
            r.string()  # comment
        return blobs

    def sign(self, key_blob, data, flags):
        body = bytes([13]) + sshstr(key_blob) + sshstr(data) + struct.pack('>I', flags)  # SIGN_REQUEST
        resp = self.request(body)
        if resp[:1] != bytes([14]):  # SSH_AGENT_SIGN_RESPONSE
            raise RuntimeError(f'agent replied type {resp[:1].hex()} to SIGN_REQUEST')
        return Reader(resp[1:]).string()


def openssl_verify(pub_blob, sig_blob, data, tmp):
    """Verify an SSH signature blob with openssl. Returns the signature algorithm name."""
    pem = os.path.join(tmp, 'pub.pem')
    data_path = os.path.join(tmp, 'data')
    sig_path = os.path.join(tmp, 'sig.bin')
    with open(pem, 'w') as f:
        f.write(pem_public(pub_blob))
    with open(data_path, 'wb') as f:
        f.write(data)
    outer = Reader(sig_blob)
    alg = outer.string()
    raw = outer.string()
    if alg == b'ssh-ed25519':
        with open(sig_path, 'wb') as f:
            f.write(raw)
        cmd = ['openssl', 'pkeyutl', '-verify', '-pubin', '-inkey', pem, '-rawin', '-in', data_path,
               '-sigfile', sig_path]
    elif alg in RSA_DIGESTS:
        with open(sig_path, 'wb') as f:
            f.write(raw)
        cmd = ['openssl', 'dgst', '-' + RSA_DIGESTS[alg], '-verify', pem, '-signature', sig_path, data_path]
    elif alg.startswith(b'ecdsa-sha2-'):
        inner = Reader(raw)
        r_val = inner.string()
        s_val = inner.string()
        with open(sig_path, 'wb') as f:
            f.write(der(0x30, der_int(r_val) + der_int(s_val)))
        digest = CURVES[alg.decode()[len('ecdsa-sha2-'):]][1]
        cmd = ['openssl', 'dgst', '-' + digest, '-verify', pem, '-signature', sig_path, data_path]
    else:
        raise ValueError('unknown signature algorithm')
    result = subprocess.run(cmd, capture_output=True)
    if result.returncode != 0:
        raise RuntimeError(f'openssl did not verify the {alg.decode()} signature')
    return alg.decode()


def expected_alg(key_blob, flags):
    kind = Reader(key_blob).string()
    if kind == b'ssh-ed25519':
        return 'ssh-ed25519'
    if kind == b'ssh-rsa':
        return RSA_ALGS[flags].decode()
    return kind.decode().replace('-cert-v01@openssh.com', '')


def cmd_agent_sign(args):
    agent = Agent(args.sock)
    held = set(agent.identities())
    tmp = tempfile.mkdtemp(prefix='agent_verify.', dir=os.environ.get('TMPDIR') or None)
    results = []
    try:
        for pub in sorted(glob.glob(os.path.join(args.dir, 'openssh', '*_plain.pub'))):
            underlying = read_pub_blob(pub)
            identities = [(pub, underlying, False)]
            cert = pub[:-len('.pub')] + '-cert.pub'
            if os.path.exists(cert):
                identities.append((cert, read_pub_blob(cert), True))
            is_rsa = Reader(underlying).string() == b'ssh-rsa'
            flag_list = sorted(RSA_ALGS) if is_rsa else [0]
            for path, blob, is_cert in identities:
                if blob not in held:
                    raise RuntimeError(f'agent does not hold {os.path.relpath(path, args.dir)}')
                for flags in flag_list:
                    sig = agent.sign(blob, AGENT_DATA, flags)
                    alg = openssl_verify(underlying, sig, AGENT_DATA, tmp)
                    if alg != expected_alg(underlying, flags):
                        raise RuntimeError(f'unexpected algorithm {alg} for flags {flags}')
                    results.append({
                        'key_file': os.path.relpath(path, args.dir),
                        'certificate': is_cert,
                        'key_type': Reader(blob).string().decode(),
                        'flags': flags,
                        'signature_algorithm': alg,
                        'data_hex': AGENT_DATA.hex(),
                        'signature_hex': sig.hex(),
                        'verified_with_openssl': True,
                    })
    finally:
        shutil.rmtree(tmp, ignore_errors=True)
    agent.sock.close()
    doc = {
        'schema': 1,
        'note': 'Signatures recorded from OpenSSH ssh-agent (SIGN_REQUEST). Ed25519 and RSA PKCS#1 v1.5 '
                'signatures are deterministic: they must match byte for byte. ECDSA is checked by verification. '
                'Every key here is test data generated by run.sh.',
        'signatures': results,
    }
    with open(args.out, 'w') as f:
        json.dump(doc, f, indent=1)
        f.write('\n')
    print(f'agent: {len(results)} signatures, all verified with openssl')


def parse_extra(text):
    out = {}
    for part in filter(None, text.split(';')):
        key, _, value = part.partition('=')
        out[key] = value
    return out


def cmd_manifest(args):
    files = []
    with open(args.entries) as f:
        for line in f:
            line = line.rstrip('\n')
            if not line:
                continue
            rel, fmt, bits, fingerprint, cipher, kdf, passphrase, expect, extra, pub = line.split('\t')
            key_type = pub.split()[0]
            is_cert = key_type.endswith('-cert-v01@openssh.com')
            entry = {
                'file': rel,
                'format': fmt,
                'key_type': key_type,
                'bits': int(bits),
                'fingerprint': fingerprint,
                'cipher': cipher,
                'kdf': kdf,
                'passphrase': passphrase or None,
                'expect': expect,
                'certificate': is_cert,
                'public_key': pub,
            }
            if is_cert:
                entry['certificate_of'] = rel[:-len('-cert.pub')] + '.pub'
            entry.update(parse_extra(extra))
            files.append(entry)
    files.sort(key=lambda e: e['file'])

    sshsig = []
    with open(args.sshsig) as f:
        for line in f:
            line = line.rstrip('\n')
            if not line:
                continue
            message, signature, namespace, key_file = line.split('\t')
            with open(os.path.join(args.dir, key_file)) as kf:
                pub = ' '.join(kf.read().split()[:2])
            sshsig.append({
                'message': message,
                'signature': signature,
                'namespace': namespace,
                'signed_with_key_file': key_file,
                'public_key': pub,
            })

    tools = {}
    for item in args.tool or []:
        name, _, value = item.partition('=')
        tools[name] = value
    doc = {
        'schema': 1,
        'generator': 'tool/ssh_agent_vectors/run.sh',
        'note': 'Test data only. Every key is generated by run.sh and is public. Encrypted keys use the '
                'passphrase "correct horse". expect "parse" means the file must load; "unsupported" means it must '
                'be rejected gracefully. Fingerprints come from ssh-keygen -lf (certificates: the certificate '
                'line, which carries the key fingerprint).',
        'tools': tools,
        'ppk_argon2_params': 'memory=8192 passes=2 parallelism=1 (fixed for speed; puttygen default is time-based)',
        'files': files,
        'sshsig': sshsig,
        'agent_signatures': 'signatures.json',
    }
    with open(args.out, 'w') as f:
        json.dump(doc, f, indent=1)
        f.write('\n')

    counts = {}
    for e in files:
        key = f"{e['format']} / {e['key_type']} / {e['expect']}"
        counts[key] = counts.get(key, 0) + 1
    for key in sorted(counts):
        print(f'  {counts[key]:3d}  {key}')
    print(f'  {len(files):3d}  files in total; {len(sshsig)} sshsig signatures')


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest='command', required=True)

    p = sub.add_parser('pkcs8-pub')
    p.add_argument('file')
    p.add_argument('--passfile')
    p.set_defaults(func=cmd_pkcs8_pub)

    p = sub.add_parser('sk-line')
    p.add_argument('file')
    p.set_defaults(func=cmd_sk_line)

    p = sub.add_parser('agent-sign')
    p.add_argument('sock')
    p.add_argument('dir')
    p.add_argument('out')
    p.set_defaults(func=cmd_agent_sign)

    p = sub.add_parser('manifest')
    p.add_argument('entries')
    p.add_argument('sshsig')
    p.add_argument('out')
    p.add_argument('--dir', required=True)
    p.add_argument('--tool', action='append')
    p.set_defaults(func=cmd_manifest)

    args = parser.parse_args()
    try:
        args.func(args)
    except (RuntimeError, ValueError, subprocess.CalledProcessError, OSError) as e:
        # Messages name files and steps only; never key bytes, passphrases or signatures.
        print(f'vectors.py {args.command}: {e}', file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
