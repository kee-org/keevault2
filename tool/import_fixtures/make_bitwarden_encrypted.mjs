// Regenerates test/fixtures/import/bitwarden/bitwarden_encrypted_pbkdf2.json, a password-protected Bitwarden export
// of bitwarden_export.json. Password: "fixture-password". Deterministic salt, IVs and validation string so the output is
// stable. The iteration count is far below Bitwarden's 600,000 default to keep tests fast; the importer must read the
// count from the file, not assume one.
//
// Format (as read by KeePassXC's BitwardenReader and Bitwarden's own importer):
//   key     = PBKDF2-SHA256(password, utf8(salt), kdfIterations, 32)        (kdfType 0)
//           | Argon2id(password, SHA256(utf8(salt)), t=kdfIterations, m=kdfMemory MiB, p=kdfParallelism)  (kdfType 1)
//   encKey  = HKDF-Expand-SHA256(key, "enc", 32);  macKey = HKDF-Expand-SHA256(key, "mac", 32)
//   EncString "2.<b64 iv>|<b64 AES-256-CBC(PKCS7) ciphertext>|<b64 HMAC-SHA256(macKey, iv || ciphertext)>"
//
// Usage: node tool/import_fixtures/make_bitwarden_encrypted.mjs
import { createCipheriv, createHmac, pbkdf2Sync } from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..', '..');
const dir = join(root, 'test', 'fixtures', 'import', 'bitwarden');
const password = 'fixture-password';
const salt = 'a2VlLXZhdWx0LWZpeHR1cmUtc2FsdA==';
const iterations = 5000;

const hkdfExpand = (prk, info) => createHmac('sha256', prk).update(Buffer.concat([Buffer.from(info), Buffer.from([1])])).digest();
const key = pbkdf2Sync(Buffer.from(password, 'utf8'), Buffer.from(salt, 'utf8'), iterations, 32, 'sha256');
const encKey = hkdfExpand(key, 'enc');
const macKey = hkdfExpand(key, 'mac');

function encString(plain, ivHex) {
  const iv = Buffer.from(ivHex, 'hex');
  const cipher = createCipheriv('aes-256-cbc', encKey, iv);
  const ct = Buffer.concat([cipher.update(Buffer.from(plain, 'utf8')), cipher.final()]);
  const mac = createHmac('sha256', macKey).update(Buffer.concat([iv, ct])).digest();
  return `2.${iv.toString('base64')}|${ct.toString('base64')}|${mac.toString('base64')}`;
}

const inner = JSON.parse(readFileSync(join(dir, 'bitwarden_export.json'), 'utf8'));
delete inner.encrypted;
const out = {
  encrypted: true,
  passwordProtected: true,
  salt,
  kdfType: 0,
  kdfIterations: iterations,
  kdfMemory: null,
  kdfParallelism: null,
  encKeyValidation_DO_NOT_EDIT: encString('5c1b8f2e-7d3a-4e6b-9f0c-1a2b3c4d5e6f', '000102030405060708090a0b0c0d0e0f'),
  data: encString(JSON.stringify(inner), '0f0e0d0c0b0a09080706050403020100'),
};
writeFileSync(join(dir, 'bitwarden_encrypted_pbkdf2.json'), JSON.stringify(out, null, 2) + '\n');
console.log('wrote bitwarden_encrypted_pbkdf2.json');
