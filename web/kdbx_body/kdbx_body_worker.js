// Web Worker that does the byte work of saving and opening a KDBX 4 vault off the UI thread: gzip, AES-256-CBC and the
// HMAC-SHA256 block stream, with the browser's own CompressionStream and WebCrypto. See README.md in this directory.
//
// Request:  { id, op: 'encode' | 'decode', data: ArrayBuffer, cipherKey: ArrayBuffer (32 bytes), iv: ArrayBuffer
//           (16 bytes), hmacKey: ArrayBuffer (64 bytes), compressed: boolean }
//           encode: data is the inner header and XML; the result is the HMAC block stream that follows the header.
//           decode: the reverse.
// Response: { id, data: ArrayBuffer } or { id, error: string, corrupted: boolean }. `corrupted` means that a block's
//           HMAC did not match (the file was changed or damaged); any other error makes the app do the work itself.
'use strict';

const BLOCK_SIZE = 1024 * 1024;

class CorruptedError extends Error {}

/// The first 8 bytes: blockIndex as a little-endian 64 bit integer (always below 2^32 here)
function uint64le(value) {
  const bytes = new Uint8Array(8);
  new DataView(bytes.buffer).setUint32(0, value, true);
  return bytes;
}

function concat(parts, length) {
  const result = new Uint8Array(length);
  let offset = 0;
  for (const part of parts) {
    result.set(part, offset);
    offset += part.length;
  }
  return result;
}

/// HMAC-SHA256 of a block, keyed with SHA-512(blockIndex || hmacKey), over blockIndex || length || data
async function blockHmac(hmacKey, blockIndex, data) {
  const index = uint64le(blockIndex);
  const blockKey = await crypto.subtle.digest('SHA-512', concat([index, hmacKey], 8 + hmacKey.length));
  const key = await crypto.subtle.importKey('raw', blockKey, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const length = new Uint8Array(4);
  new DataView(length.buffer).setInt32(0, data.length, true);
  return new Uint8Array(await crypto.subtle.sign('HMAC', key, concat([index, length, data], 12 + data.length)));
}

async function hmacBlocksEncode(hmacKey, data) {
  const parts = [];
  let length = 0;
  for (let blockIndex = 0, offset = 0; ; blockIndex++) {
    const block = data.subarray(offset, Math.min(offset + BLOCK_SIZE, data.length));
    const blockLength = new Uint8Array(4);
    new DataView(blockLength.buffer).setUint32(0, block.length, true);
    parts.push(await blockHmac(hmacKey, blockIndex, block), blockLength, block);
    length += 36 + block.length;
    if (block.length === 0) break;
    offset += block.length;
  }
  return concat(parts, length);
}

/// Truncated data is not reported as corrupted: the app then reads it itself and fails exactly as it always did
async function hmacBlocksDecode(hmacKey, stream) {
  const view = new DataView(stream.buffer, stream.byteOffset, stream.byteLength);
  const parts = [];
  let length = 0;
  for (let blockIndex = 0, offset = 0; ; blockIndex++) {
    if (offset + 36 > stream.length) throw new Error('Truncated hash block');
    const expected = stream.subarray(offset, offset + 32);
    const blockLength = view.getUint32(offset + 32, true);
    if (offset + 36 + blockLength > stream.length) throw new Error('Truncated hash block');
    const block = stream.subarray(offset + 36, offset + 36 + blockLength);
    const actual = await blockHmac(hmacKey, blockIndex, block);
    for (let i = 0; i < 32; i++) {
      if (actual[i] !== expected[i]) throw new CorruptedError('Invalid hash block.');
    }
    if (blockLength === 0) return concat(parts, length);
    parts.push(block);
    length += blockLength;
    offset += 36 + blockLength;
  }
}

async function transform(data, stream) {
  return new Uint8Array(await new Response(new Blob([data]).stream().pipeThrough(stream)).arrayBuffer());
}

async function aesKey(cipherKey, usage) {
  return crypto.subtle.importKey('raw', cipherKey, { name: 'AES-CBC' }, false, [usage]);
}

async function encode(request) {
  let data = new Uint8Array(request.data);
  if (request.compressed) data = await transform(data, new CompressionStream('gzip'));
  // WebCrypto's AES-CBC adds PKCS#7 padding, as KeePass does
  const key = await aesKey(request.cipherKey, 'encrypt');
  const encrypted = new Uint8Array(await crypto.subtle.encrypt({ name: 'AES-CBC', iv: request.iv }, key, data));
  return hmacBlocksEncode(new Uint8Array(request.hmacKey), encrypted);
}

async function decode(request) {
  const encrypted = await hmacBlocksDecode(new Uint8Array(request.hmacKey), new Uint8Array(request.data));
  const key = await aesKey(request.cipherKey, 'decrypt');
  const decrypted = new Uint8Array(await crypto.subtle.decrypt({ name: 'AES-CBC', iv: request.iv }, key, encrypted));
  return request.compressed ? transform(decrypted, new DecompressionStream('gzip')) : decrypted;
}

self.onmessage = async (event) => {
  const request = event.data;
  try {
    const result = await (request.op === 'encode' ? encode(request) : decode(request));
    // Exactly the result, never a view onto a larger buffer, and handed over rather than copied
    const buffer =
      result.byteOffset === 0 && result.byteLength === result.buffer.byteLength ? result.buffer : result.slice().buffer;
    self.postMessage({ id: request.id, data: buffer }, [buffer]);
  } catch (e) {
    self.postMessage({ id: request.id, error: String((e && e.message) || e), corrupted: e instanceof CorruptedError });
  } finally {
    // The keys were handed over to us so nobody else can see them, but do not leave them lying around
    new Uint8Array(request.cipherKey).fill(0);
    new Uint8Array(request.hmacKey).fill(0);
  }
};
