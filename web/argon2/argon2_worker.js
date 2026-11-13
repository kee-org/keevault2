// Web Worker that computes Argon2 off the UI thread. See README.md in this directory.
//
// Request:  { id, password: ArrayBuffer, salt: ArrayBuffer, memKiB, iterations, parallelism, hashLen, type, version }
//           type: 0 = Argon2d, 1 = Argon2i, 2 = Argon2id (the KDBX numbering)
// Response: { id, hash: ArrayBuffer } or { id, error: string }
'use strict';

// The page's content security policy requires Trusted Types (and the policy applies to this worker too), so importScripts
// needs a TrustedScriptURL. The only policy name allowed besides Flutter's own is "default", which here passes only URLs
// on this origin through.
if (self.trustedTypes && self.trustedTypes.createPolicy) {
  self.trustedTypes.createPolicy('default', {
    createScriptURL: function (url) {
      if (new URL(url, self.location.href).origin === self.location.origin) return url;
      throw new TypeError('Script URL blocked by the Argon2 worker Trusted Types policy');
    },
  });
}

// Defines self.hashwasm.{argon2d,argon2i,argon2id}. Resolved relative to this script.
importScripts('hash-wasm-argon2.umd.min.js');

const ARGON2_VERSION_13 = 0x13;

function algorithmFor(type) {
  switch (type) {
    case 0:
      return self.hashwasm.argon2d;
    case 1:
      return self.hashwasm.argon2i;
    case 2:
      return self.hashwasm.argon2id;
    default:
      return null;
  }
}

self.onmessage = async (event) => {
  const { id, memKiB, iterations, parallelism, hashLen, type, version } = event.data;
  const password = new Uint8Array(event.data.password);
  const salt = new Uint8Array(event.data.salt);
  try {
    if (version !== ARGON2_VERSION_13) {
      throw new Error('Unsupported Argon2 version ' + version);
    }
    const algorithm = algorithmFor(type);
    if (!algorithm) {
      throw new Error('Unsupported Argon2 type ' + type);
    }
    const hash = await algorithm({
      password,
      salt,
      memorySize: memKiB,
      iterations,
      parallelism,
      hashLength: hashLen,
      outputType: 'binary',
    });
    // Copy so that the transferred buffer is exactly the hash and never a view onto a larger buffer.
    const result = new Uint8Array(hash).buffer;
    self.postMessage({ id, hash: result }, [result]);
  } catch (e) {
    self.postMessage({ id, error: String((e && e.message) || e) });
  } finally {
    // The buffers were transferred to us so nobody else can see them, but do not leave the secret lying around.
    password.fill(0);
  }
};
