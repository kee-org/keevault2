// Web-safe contract between NativeSshSigner (native_ssh_signer.dart) and the platform binding. The binding is
// native_ssh_signer_ffi.dart on desktop and native_ssh_signer_stub.dart elsewhere, chosen by a conditional import.

import 'dart:typed_data';

/// The native library could not be found, opened or checked. The message says what was tried; it never holds key
/// material.
class NativeSshLoadException implements Exception {
  const NativeSshLoadException(this.message);

  final String message;

  @override
  String toString() => 'NativeSshLoadException: $message';
}

/// A call into the native library returned a non-zero status. [operation] names the C function and [code] is the
/// status from `kv_ssh_crypto.h` (see native/kv_ssh_crypto/src/lib.rs).
class NativeSshCallException implements Exception {
  const NativeSshCallException(this.operation, this.code);

  final String operation;
  final int code;

  @override
  String toString() => 'NativeSshCallException: $operation returned $code';
}

/// The C ABI of native/kv_ssh_crypto, one method per exported function. Handles are the native `uint64_t` values.
abstract interface class NativeSshBackend {
  /// The library's version string, for logs.
  String get version;

  /// Loads an unencrypted OpenSSH private key (the armoured text) and returns its native handle. The caller wipes
  /// [openSshText] after the call; the binding copies it into native memory and wipes that copy before it returns.
  int load(Uint8List openSshText);

  /// The SSH public key blob of [handle].
  Uint8List publicBlob(int handle);

  /// The SSH signature blob for [data] with [handle] and the raw sign [flags].
  Uint8List sign(int handle, Uint8List data, int flags);

  /// Drops one key.
  void free(int handle);

  /// Drops every key in the native store (lock).
  void freeAll();
}
