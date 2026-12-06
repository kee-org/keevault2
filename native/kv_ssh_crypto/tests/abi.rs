//! Exercises the C ABI from Rust: round-trip sign/verify with `ssh-key`'s own verifier, error codes and handle lifecycle.
//! The Dart script checks the same output with OpenSSH (`ssh-keygen -Y check-novalidate` and the agent's own signatures).

use kv_ssh_crypto::*;
use ssh_key::{public::KeyData, Algorithm, EcdsaCurve, LineEnding, PrivateKey, PublicKey, Signature};
use rsa::signature::Verifier;
use getrandom::SysRng;
use rsa::rand_core::UnwrapErr;

fn rng() -> UnwrapErr<SysRng> {
    UnwrapErr(SysRng)
}
use std::sync::Mutex;

// The key store is process-global and `kv_ssh_free_all` clears it, so tests take this lock.
static SERIAL: Mutex<()> = Mutex::new(());
fn serial() -> std::sync::MutexGuard<'static, ()> {
    SERIAL.lock().unwrap_or_else(|p| p.into_inner())
}

fn load(bytes: &[u8]) -> Result<u64, i32> {
    let mut h = 0u64;
    let rc = unsafe { kv_ssh_load_openssh(bytes.as_ptr(), bytes.len(), &mut h) };
    if rc == KV_OK { Ok(h) } else { Err(rc) }
}

fn sign(handle: u64, data: &[u8], flags: u32) -> Result<Vec<u8>, i32> {
    let mut out = vec![0u8; 16 * 1024];
    let mut len = 0usize;
    let rc = unsafe {
        kv_ssh_sign(handle, data.as_ptr(), data.len(), flags, out.as_mut_ptr(), out.len(), &mut len)
    };
    if rc == KV_OK {
        out.truncate(len);
        Ok(out)
    } else {
        Err(rc)
    }
}

/// Parses an SSH string at `pos`, returns (bytes, next position).
fn string_at(buf: &[u8], pos: usize) -> (&[u8], usize) {
    let n = u32::from_be_bytes(buf[pos..pos + 4].try_into().unwrap()) as usize;
    (&buf[pos + 4..pos + 4 + n], pos + 4 + n)
}

/// Splits an agent signature blob into (algorithm name, raw signature bytes) and rebuilds a `Signature`.
fn to_signature(blob: &[u8]) -> Signature {
    let (alg, next) = string_at(blob, 0);
    let (data, end) = string_at(blob, next);
    assert_eq!(end, blob.len(), "trailing bytes in signature blob");
    let alg = Algorithm::new(std::str::from_utf8(alg).unwrap()).unwrap();
    Signature::new(alg, data.to_vec()).unwrap()
}

fn public_blob(handle: u64) -> Vec<u8> {
    let mut out = vec![0u8; 4096];
    let mut len = 0usize;
    let rc = unsafe { kv_ssh_public_blob(handle, out.as_mut_ptr(), out.len(), &mut len) };
    assert_eq!(rc, KV_OK);
    out.truncate(len);
    out
}

/// ssh-key refuses to verify `ssh-rsa` (SHA-1) on purpose, so SHA-1 signatures are checked with the `rsa` crate.
fn verify_ssh_rsa_sha1(public: &PublicKey, msg: &[u8], sig: &Signature) {
    use rsa::pkcs1v15::{Signature as RsaSig, VerifyingKey};
    let KeyData::Rsa(k) = public.key_data() else { panic!("not an RSA key") };
    let rsa_pub = rsa::PublicKey::try_from(k).expect("rsa public key");
    let verifier = VerifyingKey::<sha1::Sha1>::new(rsa_pub);
    let sig = RsaSig::try_from(sig.as_bytes()).expect("signature bytes");
    verifier.verify(msg, &sig).expect("rsa crate verifies the SHA-1 signature");
    assert!(verifier.verify(b"tampered", &sig).is_err());
}

fn roundtrip(key: PrivateKey, flags: u32, expect_alg: &str) {
    // Callers hold `serial()`; the lock is not re-entrant.
    let pem = key.to_openssh(LineEnding::LF).unwrap();
    let public = PublicKey::from(&key);
    let h = load(pem.as_bytes()).expect("load");
    assert_eq!(public_blob(h), public.to_bytes().unwrap());
    let msg = b"the quick brown fox";
    let blob = sign(h, msg, flags).expect("sign");
    let sig = to_signature(&blob);
    assert_eq!(sig.algorithm().as_str(), expect_alg);
    if expect_alg == "ssh-rsa" {
        verify_ssh_rsa_sha1(&public, msg, &sig);
    } else {
        Verifier::verify(&public, msg, &sig).expect("ssh-key verifies the signature");
        assert!(Verifier::verify(&public, b"tampered", &sig).is_err());
    }
    assert_eq!(kv_ssh_free(h), KV_OK);
    assert_eq!(kv_ssh_free(h), KV_ERR_INVALID_HANDLE);
}

#[test]
fn ed25519_roundtrip_and_deterministic() {
    let _guard = serial();
    let key = PrivateKey::random(&mut rng(), Algorithm::Ed25519).unwrap();
    roundtrip(key.clone(), 0, "ssh-ed25519");
    let h = load(key.to_openssh(LineEnding::LF).unwrap().as_bytes()).unwrap();
    assert_eq!(sign(h, b"x", 0).unwrap(), sign(h, b"x", 0).unwrap());
    kv_ssh_free(h);
}

#[test]
fn ecdsa_roundtrip_all_curves() {
    let _guard = serial();
    for curve in [EcdsaCurve::NistP256, EcdsaCurve::NistP384, EcdsaCurve::NistP521] {
        let key = PrivateKey::random(&mut rng(), Algorithm::Ecdsa { curve }).unwrap();
        let alg = Algorithm::Ecdsa { curve }.as_str().to_string();
        roundtrip(key, 0, &alg);
    }
}

#[test]
fn rsa_roundtrip_sha1_sha256_and_sha512() {
    let _guard = serial();
    let key = PrivateKey::random(&mut rng(), Algorithm::Rsa { hash: None }).unwrap();
    roundtrip(key.clone(), 0, "ssh-rsa");
    roundtrip(key.clone(), KV_FLAG_RSA_SHA2_256, "rsa-sha2-256");
    roundtrip(key, KV_FLAG_RSA_SHA2_512, "rsa-sha2-512");
}

#[test]
fn rsa_sha1_flags_zero_is_ssh_rsa() {
    let _guard = serial();
    let key = PrivateKey::random(&mut rng(), Algorithm::Rsa { hash: None }).unwrap();
    let public = PublicKey::from(&key);
    let h = load(key.to_openssh(LineEnding::LF).unwrap().as_bytes()).unwrap();
    let msg = b"sha-1 ssh-rsa";
    let sig = to_signature(&sign(h, msg, 0).expect("flags 0 signs ssh-rsa"));
    assert_eq!(sig.algorithm().as_str(), "ssh-rsa");
    verify_ssh_rsa_sha1(&public, msg, &sig);
    kv_ssh_free(h);
}

#[test]
fn rsa_both_hash_flags_select_sha256_like_openssh() {
    let _guard = serial();
    let key = PrivateKey::random(&mut rng(), Algorithm::Rsa { hash: None }).unwrap();
    let h = load(key.to_openssh(LineEnding::LF).unwrap().as_bytes()).unwrap();
    let sig = to_signature(&sign(h, b"m", KV_FLAG_RSA_SHA2_256 | KV_FLAG_RSA_SHA2_512).unwrap());
    assert_eq!(sig.algorithm().as_str(), "rsa-sha2-256");
    kv_ssh_free(h);
}

#[test]
fn unknown_flag_bits_are_refused_for_every_key_type() {
    let _guard = serial();
    let keys = [
        PrivateKey::random(&mut rng(), Algorithm::Rsa { hash: None }).unwrap(),
        PrivateKey::random(&mut rng(), Algorithm::Ed25519).unwrap(),
        PrivateKey::random(&mut rng(), Algorithm::Ecdsa { curve: EcdsaCurve::NistP256 }).unwrap(),
    ];
    for key in keys {
        let h = load(key.to_openssh(LineEnding::LF).unwrap().as_bytes()).unwrap();
        for bad in [0x1u32, 0x8, 0x10, 0x8000_0000, 2 | 0x8] {
            assert_eq!(sign(h, b"m", bad), Err(KV_ERR_UNSUPPORTED_FLAGS), "flags {bad:#x}");
        }
        // The known bits are accepted for non-RSA keys (ignored there).
        assert!(sign(h, b"m", 2).is_ok());
        kv_ssh_free(h);
    }
}

#[test]
fn ecdsa_nonces_are_deterministic_rfc6979() {
    let _guard = serial();
    for curve in [EcdsaCurve::NistP256, EcdsaCurve::NistP384, EcdsaCurve::NistP521] {
        let key = PrivateKey::random(&mut rng(), Algorithm::Ecdsa { curve }).unwrap();
        let h = load(key.to_openssh(LineEnding::LF).unwrap().as_bytes()).unwrap();
        assert_eq!(sign(h, b"same", 0).unwrap(), sign(h, b"same", 0).unwrap(), "{curve:?}");
        kv_ssh_free(h);
    }
}

#[test]
fn free_updates_key_count() {
    let _guard = serial();
    assert_eq!(kv_ssh_free_all(), KV_OK);
    assert_eq!(kv_ssh_key_count(), 0);
    let h = load(PrivateKey::random(&mut rng(), Algorithm::Ed25519).unwrap().to_openssh(LineEnding::LF).unwrap().as_bytes()).unwrap();
    assert_eq!(kv_ssh_key_count(), 1);
    assert_eq!(kv_ssh_free(h), KV_OK);
    assert_eq!(kv_ssh_key_count(), 0);
}

#[test]
fn garbage_input() {
    let _guard = serial();
    assert_eq!(load(b"not a key"), Err(KV_ERR_PARSE));
    assert_eq!(load(&[]), Err(KV_ERR_PARSE));
    let mut h = 0u64;
    assert_eq!(unsafe { kv_ssh_load_openssh(std::ptr::null(), 10, &mut h) }, KV_ERR_NULL_ARG);
}

#[test]
fn unknown_handle_and_small_buffer() {
    let _guard = serial();
    assert_eq!(sign(999_999, b"m", 0), Err(KV_ERR_INVALID_HANDLE));
    let key = PrivateKey::random(&mut rng(), Algorithm::Ed25519).unwrap();
    let h = load(key.to_openssh(LineEnding::LF).unwrap().as_bytes()).unwrap();
    let mut out = [0u8; 4];
    let mut len = 0usize;
    let rc = unsafe { kv_ssh_public_blob(h, out.as_mut_ptr(), out.len(), &mut len) };
    assert_eq!(rc, KV_ERR_BUFFER_TOO_SMALL);
    assert_eq!(len, public_blob(h).len());
    kv_ssh_free(h);
}

#[test]
fn free_all_invalidates_every_handle() {
    let _guard = serial();
    let a = load(PrivateKey::random(&mut rng(), Algorithm::Ed25519).unwrap().to_openssh(LineEnding::LF).unwrap().as_bytes()).unwrap();
    let b = load(PrivateKey::random(&mut rng(), Algorithm::Ed25519).unwrap().to_openssh(LineEnding::LF).unwrap().as_bytes()).unwrap();
    assert!(kv_ssh_key_count() >= 2);
    assert_eq!(kv_ssh_free_all(), KV_OK);
    assert_eq!(sign(a, b"m", 0), Err(KV_ERR_INVALID_HANDLE));
    assert_eq!(sign(b, b"m", 0), Err(KV_ERR_INVALID_HANDLE));
}

#[test]
fn version_string_is_nul_terminated() {
    let s = unsafe { std::ffi::CStr::from_ptr(kv_ssh_version()) };
    assert!(s.to_str().unwrap().starts_with("kv_ssh_crypto "));
}


#[test]
fn buffer_alloc_is_zeroed_and_free_accepts_it() {
    for len in [0usize, 1, 8, 4096] {
        let p = kv_ssh_buffer_alloc(len);
        assert!(!p.is_null());
        let slice = unsafe { std::slice::from_raw_parts_mut(p, len.max(1)) };
        assert!(slice.iter().all(|b| *b == 0));
        slice.fill(0xAB);
        unsafe { kv_ssh_buffer_free(p, len) };
    }
    unsafe { kv_ssh_buffer_free(std::ptr::null_mut(), 16) };
}
