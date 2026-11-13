# Web Argon2

Argon2 for the web build of Kee Vault runs in a dedicated Web Worker so that unlocking never blocks the UI thread.

- `argon2_worker.js` is the worker (written for Kee Vault).
- `hash-wasm-argon2.umd.min.js` is a vendored, unmodified third-party build that embeds the WebAssembly module.
- `LICENSE-hash-wasm` is its licence.

Both JavaScript files must be precached by the service worker (spec section 8.6) so that unlocking works offline. The
Dart side is `lib/kdf/argon2_web.dart`.

## Vendored build

| | |
| --- | --- |
| Package | `hash-wasm` |
| Version | 4.12.0 |
| Source | https://registry.npmjs.org/hash-wasm/-/hash-wasm-4.12.0.tgz (https://github.com/Daninet/hash-wasm) |
| Licence | MIT (Copyright (c) 2020 Dani Biro) |
| npm tarball SHA-256 | `1db32a125fb46177932ec8ac438d3cd8214ebdfaccb5d6611b657d88eb586f92` |
| npm tarball integrity (sha512) | `sha512-+/2B2rYLb48I/evdOIhP+K/DD2ca2fgBjp6O+GBEnCDk2e4rpeXIK8GvIyRPjTezgmWn9gmKwkQjjx6BtqDHVQ==` |
| File in tarball | `package/dist/argon2.umd.min.js` |
| SHA-256 of `hash-wasm-argon2.umd.min.js` | `dcec617a2e1b700fa132d1583a186cb70611113395e869f2dd6cc82b415d3094` |
| SHA-256 of `LICENSE-hash-wasm` | `c14dea172f72f2714284a0ac2ab1b00b5352a01409d58255a46227ffc541debd` |

To verify or update:

```bash
npm pack hash-wasm@<version>
sha256sum hash-wasm-<version>.tgz            # compare with the table above, update the table
tar xzf hash-wasm-<version>.tgz package/dist/argon2.umd.min.js package/LICENSE
sha256sum package/dist/argon2.umd.min.js     # must equal web/argon2/hash-wasm-argon2.umd.min.js
```

Notes about this implementation:

- It supports Argon2 version 0x13 only (what Kee Vault and KeePass use). The worker rejects other versions.
- It is single threaded: the `parallelism` lanes are computed one after another, giving the same result as the
  reference implementation.
- Memory is a WebAssembly memory grown on demand. The largest Kee Vault setting (75 MiB) is well within limits.
- The results are checked against the reference C implementation that the native apps use by
  `test/argon2_vectors.json` (see `test/argon2_web_test.dart` and `tool/gen_argon2_vectors.dart`).

## Building from source instead (preferred long-term option)

The specification (section 7.4) prefers compiling the same reference C sources that `argon2_ffi` uses, so that web and
native share one implementation. That needs a wasm32 toolchain (emscripten, or clang with `wasm-ld`), which was not
available when this was written. Recipe, to be done when a toolchain is available:

1. Take `ios/Classes/argon2src` from the pinned `kee-org/argon2_ffi` commit (it is the Argon2 reference implementation,
   CC0/Apache-2.0).
2. Add a tiny wrapper that exports one function and nothing else, for example
   `int kv_argon2(uint32_t t, uint32_t m_kib, uint32_t p, const uint8_t* pwd, uint32_t pwdlen, const uint8_t* salt,
   uint32_t saltlen, uint8_t* out, uint32_t outlen, uint32_t type, uint32_t version)` which calls `argon2_hash` with
   `ARGON2_FLAG_CLEAR_PASSWORD` semantics, using the single-threaded `ref.c` fill (define `ARGON2_NO_THREADS`).
3. Compile with `emcc -O3 -DARGON2_NO_THREADS -sSTANDALONE_WASM -sALLOW_MEMORY_GROWTH -sINITIAL_MEMORY=16MB
   -sMAXIMUM_MEMORY=512MB --no-entry -sEXPORTED_FUNCTIONS=_kv_argon2,_malloc,_free -o argon2.wasm` (or the equivalent
   `clang --target=wasm32 -nostdlib -Wl,--no-entry,--export=...`).
4. Replace the `importScripts` line of `argon2_worker.js` with code that instantiates `argon2.wasm` and calls
   `kv_argon2`, keeping the same request and reply messages. `test/argon2_vectors.json` must still pass unchanged.
5. Record the commit, toolchain version and SHA-256 of `argon2.wasm` here.
