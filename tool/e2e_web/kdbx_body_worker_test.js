// Checks web/kdbx_body/kdbx_body_worker.js in Node (which has the same WebCrypto, CompressionStream, Blob and Response as
// browsers) against vectors that kdbx.dart's own code wrote (fixtures/kdbx_body_vectors.json, made by
// make_kdbx_body_vectors.dart):
//
// - it decodes what kdbx.dart encoded;
// - without compression, it encodes exactly what kdbx.dart encodes (AES-CBC and the HMAC blocks are deterministic);
// - with compression, what it encodes it decodes again (kdbx.dart's own tests check that it reads the browser's gzip);
// - a changed byte is reported as corrupted, and data that is cut short is not (the app then reads it itself).
//
//   node kdbx_body_worker_test.js
'use strict';

const assert = require('node:assert');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const workerSource = fs.readFileSync(path.join(__dirname, '../../web/kdbx_body/kdbx_body_worker.js'), 'utf8');
const vectors = JSON.parse(fs.readFileSync(path.join(__dirname, 'fixtures/kdbx_body_vectors.json'), 'utf8'));

/// The worker in a context of its own, with what a worker has; resolves each posted message
function startWorker() {
  const replies = new Map();
  const self = {
    postMessage(message) {
      replies.get(message.id)(message);
      replies.delete(message.id);
    },
  };
  const context = vm.createContext({
    self,
    crypto: globalThis.crypto,
    CompressionStream,
    DecompressionStream,
    Blob,
    Response,
    DataView,
    Uint8Array,
    Error,
    Math,
    String,
  });
  vm.runInContext(workerSource, context);
  let nextId = 0;
  return (request) =>
    new Promise((resolve) => {
      const id = nextId++;
      replies.set(id, resolve);
      self.onmessage({ data: { ...request, id } });
    });
}

const buffer = (base64) => new Uint8Array(Buffer.from(base64, 'base64')).buffer;
const bytes = (arrayBuffer) => Buffer.from(new Uint8Array(arrayBuffer));
const sha256 = (arrayBuffer) => require('node:crypto').createHash('sha256').update(bytes(arrayBuffer)).digest('hex');

/// As make_kdbx_body_vectors.dart makes it: content(n)[i] = 32 + (i * 7919 + seed) % 95
function content(length, seed) {
  const result = Buffer.alloc(length);
  for (let i = 0; i < length; i++) result[i] = 32 + ((i * 7919 + seed) % 95);
  return result;
}

async function main() {
  const send = startWorker();
  let checks = 0;
  for (const v of vectors) {
    const key = content(32 + 16 + 64, v.keySeed);
    const params = () => ({
      cipherKey: new Uint8Array(key.subarray(0, 32)).buffer,
      iv: new Uint8Array(key.subarray(32, 48)).buffer,
      hmacKey: new Uint8Array(key.subarray(48)).buffer,
      compressed: v.compressed,
    });
    const plain = content(v.length, v.seed);

    const ours = await send({ op: 'encode', data: new Uint8Array(plain).buffer, ...params() });
    assert.ok(ours.data, `${v.name}: encode failed: ${ours.error}`);
    if (!v.compressed) {
      // So decoding what kdbx.dart encoded is decoding this
      assert.strictEqual(sha256(ours.data), v.encodedSha256, `${v.name}: encodes exactly what kdbx.dart encodes`);
    }
    const encoded = v.encoded ? Buffer.from(v.encoded, 'base64') : bytes(ours.data);
    if (v.encoded) {
      const decoded = await send({ op: 'decode', data: buffer(v.encoded), ...params() });
      assert.ok(decoded.data, `${v.name}: decode failed: ${decoded.error}`);
      assert.ok(bytes(decoded.data).equals(plain), `${v.name}: decodes what kdbx.dart encoded`);
      checks++;
    }
    const again = await send({ op: 'decode', data: ours.data, ...params() });
    assert.ok(again.data && bytes(again.data).equals(plain), `${v.name}: decodes what it encoded`);

    // A byte of the first block's HMAC (a changed length is data cut short, below)
    const changed = Buffer.from(encoded);
    changed[0] ^= 1;
    const rejected = await send({ op: 'decode', data: new Uint8Array(changed).buffer, ...params() });
    assert.strictEqual(rejected.corrupted, true, `${v.name}: a changed byte is corrupted (${rejected.error})`);
    const changedData = Buffer.from(encoded);
    changedData[40] ^= 1;
    if (changedData.length > 40 + 36) {
      const rejectedData = await send({ op: 'decode', data: new Uint8Array(changedData).buffer, ...params() });
      assert.strictEqual(rejectedData.corrupted, true, `${v.name}: a changed data byte is corrupted`);
    }

    const cut = await send({ op: 'decode', data: new Uint8Array(encoded.subarray(0, 20)).buffer, ...params() });
    assert.ok(cut.error && !cut.corrupted, `${v.name}: data cut short is an error but not corrupted`);
    checks += 5;
    console.log(`ok - ${v.name}`);
  }
  console.log(`${checks} checks passed`);
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
