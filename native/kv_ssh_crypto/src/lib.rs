//! Native private-key signer for the Kee Vault SSH agent (stage 4D, plan D6).
//!
//! # What this crate does, and what it does not
//!
//! Dart owns the agent protocol and every decision about whether to sign. This crate only:
//! - parses an UNENCRYPTED OpenSSH private key (`openssh-key-v1`, armoured text) into a handle that stays in Rust memory,
//! - returns the public key blob for a handle,
//! - signs a byte string with a handle and returns an SSH signature blob,
//! - frees one handle or all of them.
//!
//! Key types: Ed25519, ECDSA P-256/P-384/P-521 (RFC 6979 nonces) and RSA (PKCS#1 v1.5 with blinding).
//!
//! # C ABI (all functions are `extern "C"`; integers are `int32_t` unless stated)
//!
//! ```c
//! // Status codes. Every function returns one of these (never panics across the boundary).
//! #define KV_OK                     0
//! #define KV_ERR_NULL_ARG           1   // a required pointer is NULL
//! #define KV_ERR_PARSE              2   // not an OpenSSH private key
//! #define KV_ERR_ENCRYPTED          3   // the key is encrypted (Dart passes unencrypted keys only)
//! #define KV_ERR_UNSUPPORTED_KEY_TYPE 4 // DSA or another type this crate does not sign with
//! #define KV_ERR_UNSUPPORTED_FLAGS  5   // a flag bit other than 2 and 4 is set
//! #define KV_ERR_INVALID_HANDLE     6   // unknown, freed or wiped handle
//! #define KV_ERR_BUFFER_TOO_SMALL   7   // *out_len holds the size needed; nothing was written
//! #define KV_ERR_SIGN_FAILED        8
//! #define KV_ERR_ENCODE             9
//! #define KV_ERR_PANIC             10   // an internal panic was caught
//!
//! // Sign flags (uint32_t). Only these two bits are defined; any other bit is refused for every key type.
//! #define KV_FLAG_RSA_SHA2_256      2   // rsa-sha2-256
//! #define KV_FLAG_RSA_SHA2_512      4   // rsa-sha2-512
//! // RSA with flags 0 is ssh-rsa (SHA-1, RFC 9987 section 3.1 requires it to be supported). If both bits are set,
//! // SHA-256 is used, as OpenSSH's ssh-agent does. Flags are ignored for Ed25519 and ECDSA (after the unknown-bit check).
//!
//! const char* kv_ssh_version(void);             // static NUL-terminated string
//!
//! // Parses the unencrypted OpenSSH private key text in key[0..key_len] (the bytes of an
//! // "-----BEGIN OPENSSH PRIVATE KEY-----" file). On KV_OK, *out_handle is a non-zero handle.
//! int32_t kv_ssh_load_openssh(const uint8_t* key, size_t key_len, uint64_t* out_handle);
//!
//! // Writes the SSH public key blob (string algorithm, then the key fields) into out[0..out_cap].
//! int32_t kv_ssh_public_blob(uint64_t handle, uint8_t* out, size_t out_cap, size_t* out_len);
//!
//! // Signs data[0..data_len] and writes the SSH signature blob (string algorithm, string signature) into out.
//! int32_t kv_ssh_sign(uint64_t handle, const uint8_t* data, size_t data_len, uint32_t flags,
//!                     uint8_t* out, size_t out_cap, size_t* out_len);
//!
//! int32_t kv_ssh_free(uint64_t handle);         // drops one key; KV_ERR_INVALID_HANDLE if unknown
//! uint8_t* kv_ssh_buffer_alloc(size_t len);     // zeroed caller buffer (at least 1 byte); NULL on failure
//! void     kv_ssh_buffer_free(uint8_t* p, size_t len); // zeroes, then frees a kv_ssh_buffer_alloc buffer
//! int32_t kv_ssh_free_all(void);                // drops every key (vault lock)
//! uint64_t kv_ssh_key_count(void);              // number of loaded keys (diagnostics)
//! ```
//!
//! Output buffers are caller-provided. `out_len` is always set when it is not NULL, so a caller can retry with a larger
//! buffer after KV_ERR_BUFFER_TOO_SMALL.
//!
//! # Memory
//!
//! Keys are stored as `ssh_key::PrivateKey` values in a process-global table. Their `Drop` impls zeroize the secret
//! fields (the Ed25519 seed, the ECDSA scalar, and RSA d, p, q and iqmp). `free` and `free_all` drop the entries, and a
//! key that a signing call still holds is dropped when that call returns. The temporary RSA key that is built for each
//! signature is also dropped at the end of the call. The output signature blob is zeroized after it is copied out.
//! Not covered: the caller's input buffer (the caller wipes it), and any copies `ssh-key` makes while it decodes the
//! PEM text, which this crate cannot reach. See reports/ssh_agent_manual_checks.md (4D).

#![allow(clippy::missing_safety_doc)]

use std::collections::HashMap;
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::slice;
use std::sync::{Arc, Mutex, OnceLock};

use getrandom::SysRng;
use rsa::pkcs1v15::SigningKey as RsaSigningKey;
use rsa::signature::{RandomizedSigner, SignatureEncoding, Signer};
use sha1::Sha1;
use ssh_key::{private::KeypairData, sha2::Sha256, sha2::Sha512, Algorithm, PrivateKey, Signature};
use zeroize::Zeroize;

pub const KV_OK: i32 = 0;
pub const KV_ERR_NULL_ARG: i32 = 1;
pub const KV_ERR_PARSE: i32 = 2;
pub const KV_ERR_ENCRYPTED: i32 = 3;
pub const KV_ERR_UNSUPPORTED_KEY_TYPE: i32 = 4;
pub const KV_ERR_UNSUPPORTED_FLAGS: i32 = 5;
pub const KV_ERR_INVALID_HANDLE: i32 = 6;
pub const KV_ERR_BUFFER_TOO_SMALL: i32 = 7;
pub const KV_ERR_SIGN_FAILED: i32 = 8;
pub const KV_ERR_ENCODE: i32 = 9;
pub const KV_ERR_PANIC: i32 = 10;

/// RFC 8332 agent flags.
pub const KV_FLAG_RSA_SHA2_256: u32 = 2;
pub const KV_FLAG_RSA_SHA2_512: u32 = 4;
/// Every flag bit this crate understands. Any other bit is refused.
pub const KV_KNOWN_FLAGS: u32 = KV_FLAG_RSA_SHA2_256 | KV_FLAG_RSA_SHA2_512;

struct Store {
    next_handle: u64,
    keys: HashMap<u64, Arc<PrivateKey>>,
}

fn store() -> &'static Mutex<Store> {
    static STORE: OnceLock<Mutex<Store>> = OnceLock::new();
    STORE.get_or_init(|| {
        Mutex::new(Store {
            next_handle: 1,
            keys: HashMap::new(),
        })
    })
}

fn lock_store() -> std::sync::MutexGuard<'static, Store> {
    // A poisoned lock still holds valid data here (no operation leaves the map half-updated), so keep going.
    store().lock().unwrap_or_else(|p| p.into_inner())
}

fn get_key(handle: u64) -> Result<Arc<PrivateKey>, i32> {
    lock_store().keys.get(&handle).cloned().ok_or(KV_ERR_INVALID_HANDLE)
}

/// Runs `f`, turning a panic into `KV_ERR_PANIC`. Every exported function that can fail runs through here.
fn guard<F: FnOnce() -> i32>(f: F) -> i32 {
    catch_unwind(AssertUnwindSafe(f)).unwrap_or(KV_ERR_PANIC)
}

unsafe fn input<'a>(ptr: *const u8, len: usize) -> Result<&'a [u8], i32> {
    if len == 0 {
        return Ok(&[]);
    }
    if ptr.is_null() {
        return Err(KV_ERR_NULL_ARG);
    }
    Ok(slice::from_raw_parts(ptr, len))
}

/// Copies `bytes` into the caller's buffer, or reports the needed size.
unsafe fn output(bytes: &[u8], out: *mut u8, out_cap: usize, out_len: *mut usize) -> i32 {
    if out_len.is_null() {
        return KV_ERR_NULL_ARG;
    }
    *out_len = bytes.len();
    if bytes.len() > out_cap {
        return KV_ERR_BUFFER_TOO_SMALL;
    }
    if bytes.is_empty() {
        return KV_OK;
    }
    if out.is_null() {
        return KV_ERR_NULL_ARG;
    }
    std::ptr::copy_nonoverlapping(bytes.as_ptr(), out, bytes.len());
    KV_OK
}

/// SSH `string` encoding: uint32 big-endian length, then the bytes.
fn put_string(out: &mut Vec<u8>, bytes: &[u8]) {
    out.extend_from_slice(&(bytes.len() as u32).to_be_bytes());
    out.extend_from_slice(bytes);
}

/// Signs `data`. RSA always goes through the `rsa` crate with blinding (ssh-key's own RSA `Signer` is SHA-512 only and
/// unblinded). Ed25519 and ECDSA use ssh-key's signer (ECDSA nonces are RFC 6979).
fn sign_with_flags(key: &PrivateKey, data: &[u8], flags: u32) -> Result<Signature, i32> {
    if flags & !KV_KNOWN_FLAGS != 0 {
        return Err(KV_ERR_UNSUPPORTED_FLAGS);
    }
    match key.key_data() {
        KeypairData::Rsa(pair) => {
            // Same choice as OpenSSH's agent: rsa-sha2-256 wins when both bits are set; flags 0 is ssh-rsa (SHA-1).
            if flags & KV_FLAG_RSA_SHA2_256 != 0 {
                let sk = RsaSigningKey::<Sha256>::try_from(pair).map_err(|_| KV_ERR_SIGN_FAILED)?;
                let s = sk.try_sign_with_rng(&mut SysRng, data).map_err(|_| KV_ERR_SIGN_FAILED)?;
                sig_from(Algorithm::Rsa { hash: Some(ssh_key::HashAlg::Sha256) }, s.to_bytes().to_vec())
            } else if flags & KV_FLAG_RSA_SHA2_512 != 0 {
                let sk = RsaSigningKey::<Sha512>::try_from(pair).map_err(|_| KV_ERR_SIGN_FAILED)?;
                let s = sk.try_sign_with_rng(&mut SysRng, data).map_err(|_| KV_ERR_SIGN_FAILED)?;
                sig_from(Algorithm::Rsa { hash: Some(ssh_key::HashAlg::Sha512) }, s.to_bytes().to_vec())
            } else {
                let sk = RsaSigningKey::<Sha1>::try_from(pair).map_err(|_| KV_ERR_SIGN_FAILED)?;
                let s = sk.try_sign_with_rng(&mut SysRng, data).map_err(|_| KV_ERR_SIGN_FAILED)?;
                sig_from(Algorithm::Rsa { hash: None }, s.to_bytes().to_vec())
            }
        }
        KeypairData::Ed25519(_) | KeypairData::Ecdsa(_) => {
            // Flags are ignored for these key types (the bits were checked above).
            key.try_sign(data).map_err(|_| KV_ERR_SIGN_FAILED)
        }
        _ => Err(KV_ERR_UNSUPPORTED_KEY_TYPE),
    }
}

fn sig_from(alg: Algorithm, bytes: Vec<u8>) -> Result<Signature, i32> {
    Signature::new(alg, bytes).map_err(|_| KV_ERR_SIGN_FAILED)
}

/// Returns a static NUL-terminated version string.
#[no_mangle]
pub extern "C" fn kv_ssh_version() -> *const std::os::raw::c_char {
    concat!("kv_ssh_crypto ", env!("CARGO_PKG_VERSION"), "\0").as_ptr() as *const std::os::raw::c_char
}

/// Parses an unencrypted OpenSSH private key and stores it. On success `*out_handle` is a non-zero handle. The caller
/// must wipe its own copy of `key` after this call; this crate does not copy the input beyond what `ssh-key` does.
#[no_mangle]
pub unsafe extern "C" fn kv_ssh_load_openssh(key: *const u8, key_len: usize, out_handle: *mut u64) -> i32 {
    guard(|| {
        if out_handle.is_null() {
            return KV_ERR_NULL_ARG;
        }
        let bytes = match input(key, key_len) {
            Ok(b) => b,
            Err(e) => return e,
        };
        let parsed = match PrivateKey::from_openssh(bytes) {
            Ok(k) => k,
            Err(_) => return KV_ERR_PARSE,
        };
        if parsed.is_encrypted() {
            return KV_ERR_ENCRYPTED;
        }
        match parsed.key_data() {
            KeypairData::Rsa(_) | KeypairData::Ed25519(_) | KeypairData::Ecdsa(_) => {}
            _ => return KV_ERR_UNSUPPORTED_KEY_TYPE,
        }
        let mut st = lock_store();
        let handle = st.next_handle;
        st.next_handle = st.next_handle.checked_add(1).unwrap_or(1);
        st.keys.insert(handle, Arc::new(parsed));
        *out_handle = handle;
        KV_OK
    })
}

/// Writes the SSH public key blob (`string algorithm`, then key fields) for `handle` into `out`.
#[no_mangle]
pub unsafe extern "C" fn kv_ssh_public_blob(handle: u64, out: *mut u8, out_cap: usize, out_len: *mut usize) -> i32 {
    guard(|| {
        let key = match get_key(handle) {
            Ok(k) => k,
            Err(e) => return e,
        };
        match key.public_key().to_bytes() {
            Ok(blob) => output(&blob, out, out_cap, out_len),
            Err(_) => KV_ERR_ENCODE,
        }
    })
}

/// Signs `data` with `handle` and writes the SSH signature blob (`string algorithm`, `string signature`) into `out`.
/// See the header for the flags.
#[no_mangle]
pub unsafe extern "C" fn kv_ssh_sign(
    handle: u64,
    data: *const u8,
    data_len: usize,
    flags: u32,
    out: *mut u8,
    out_cap: usize,
    out_len: *mut usize,
) -> i32 {
    guard(|| {
        // The flags are checked before the handle is looked up, as the Dart signer does.
        if flags & !KV_KNOWN_FLAGS != 0 {
            return KV_ERR_UNSUPPORTED_FLAGS;
        }
        let key = match get_key(handle) {
            Ok(k) => k,
            Err(e) => return e,
        };
        let msg = match input(data, data_len) {
            Ok(b) => b,
            Err(e) => return e,
        };
        let sig = match sign_with_flags(&key, msg, flags) {
            Ok(s) => s,
            Err(e) => return e,
        };
        let mut blob = Vec::new();
        put_string(&mut blob, sig.algorithm().as_str().as_bytes());
        put_string(&mut blob, sig.as_bytes());
        let status = output(&blob, out, out_cap, out_len);
        blob.zeroize();
        status
    })
}

/// Drops one key. Unknown handles return `KV_ERR_INVALID_HANDLE`.
#[no_mangle]
pub extern "C" fn kv_ssh_free(handle: u64) -> i32 {
    guard(|| match lock_store().keys.remove(&handle) {
        Some(_) => KV_OK,
        None => KV_ERR_INVALID_HANDLE,
    })
}

/// Drops every key (used on vault lock).
#[no_mangle]
pub extern "C" fn kv_ssh_free_all() -> i32 {
    guard(|| {
        lock_store().keys.clear();
        KV_OK
    })
}

/// Allocates `len` zeroed bytes (at least one) for the caller to pass key text in or receive output into. Returns NULL
/// if the allocation fails. Release it with `kv_ssh_buffer_free` and the same length, never with another allocator.
/// The library provides its own allocator so that callers need no C runtime of their own (Dart's FFI on Windows has
/// no portable `calloc`) and so that every buffer is wiped on release.
#[no_mangle]
pub extern "C" fn kv_ssh_buffer_alloc(len: usize) -> *mut u8 {
    catch_unwind(AssertUnwindSafe(|| {
        let buffer = vec![0u8; len.max(1)].into_boxed_slice();
        Box::into_raw(buffer) as *mut u8
    }))
    .unwrap_or(std::ptr::null_mut())
}

/// Zeroes and frees a buffer from `kv_ssh_buffer_alloc`. `len` must be the length it was allocated with (a length of
/// 0 means the one-byte buffer that `kv_ssh_buffer_alloc(0)` returns). NULL is ignored.
///
/// # Safety
/// `ptr` must come from `kv_ssh_buffer_alloc(len)` and must not be used afterwards.
#[no_mangle]
pub unsafe extern "C" fn kv_ssh_buffer_free(ptr: *mut u8, len: usize) {
    if ptr.is_null() {
        return;
    }
    let _ = catch_unwind(AssertUnwindSafe(|| {
        let mut buffer = Box::from_raw(slice::from_raw_parts_mut(ptr, len.max(1)) as *mut [u8]);
        buffer.zeroize();
        drop(buffer);
    }));
}

/// Number of loaded keys, for tests and diagnostics.
#[no_mangle]
pub extern "C" fn kv_ssh_key_count() -> u64 {
    // The guard cannot report a panic through a u64 return; a panic here would be a bug in the lock code.
    catch_unwind(AssertUnwindSafe(|| lock_store().keys.len() as u64)).unwrap_or(0)
}
