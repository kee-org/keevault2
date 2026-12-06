// Stage 4D (plan D6): the native private-key signer, as a web-safe facade. On platforms with dart:io the binding is
// native_ssh_signer_ffi.dart (dart:ffi, loads libkv_ssh_crypto); elsewhere it is native_ssh_signer_stub.dart, which
// reports that the signer is not supported. Use createSshSigner (ssh_signer_factory.dart) to get a signer that falls
// back to DartSshSigner when this one is unavailable.

import 'dart:typed_data';

import 'package:keevault/ssh_agent/crypto/native_ssh_signer_backend.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signer.dart';
import 'package:keevault/ssh_agent/keys/openssh_key.dart' show writeOpenSshPrivateKey;
import 'package:keevault/ssh_agent/keys/private_key.dart';

import 'native_ssh_signer_stub.dart' if (dart.library.io) 'native_ssh_signer_ffi.dart' as platform;

export 'native_ssh_signer_backend.dart' show NativeSshBackend, NativeSshCallException, NativeSshLoadException;

/// The raw binding to the library (the C ABI, one method per function). Used by the tests; the app uses [NativeSshSigner].
/// Throws [NativeSshLoadException].
NativeSshBackend openNativeSshBackend({String? libraryPath}) => platform.openNativeSshBackend(libraryPath: libraryPath);

/// Status codes from native/kv_ssh_crypto (the values the binding can see).
const int _kvErrUnsupportedFlags = 5;
const int _kvErrInvalidHandle = 6;

/// [SshSigner] over the Rust library. Keys are parsed and held in native memory; this object keeps only the handles it
/// created. Only unencrypted OpenSSH text ever crosses the boundary, produced by [writeOpenSshPrivateKey] and wiped
/// right after the call.
///
/// The native store is process-wide. [releaseAll] calls `kv_ssh_free_all`, which drops every key in it; the app has one
/// signer, so that is this signer's keys.
final class NativeSshSigner implements SshSigner {
  NativeSshSigner(this._backend);

  /// Whether this platform has a native library binding at all (false on web).
  static bool get supported => platform.nativeSshSignerSupported;

  /// Opens the library. [libraryPath] overrides the search (used by tests); otherwise the environment variable
  /// `KV_SSH_CRYPTO_LIB` is used if set, else the library next to the app (see native_ssh_signer_ffi.dart).
  /// Throws [NativeSshLoadException].
  static NativeSshSigner open({String? libraryPath}) =>
      NativeSshSigner(platform.openNativeSshBackend(libraryPath: libraryPath));

  /// The library's version string.
  String get version => _backend.version;

  final NativeSshBackend _backend;
  final Set<int> _owned = {};

  @override
  Future<SshKeyHandle> load(SshPrivateKey key) async {
    if (key.isWiped) throw const SshSignException('key has been wiped');
    final Uint8List text;
    try {
      text = writeOpenSshPrivateKey(key);
    } on Object {
      throw const SshSignException('key could not be encoded for the native signer');
    }
    try {
      final handle = _backend.load(text);
      _owned.add(handle);
      return SshKeyHandle(handle);
    } on NativeSshCallException catch (e) {
      throw SshSignException('the native signer rejected the key (status ${e.code})');
    } finally {
      text.fillRange(0, text.length, 0);
    }
  }

  @override
  Future<Uint8List> sign(SshKeyHandle handle, Uint8List data, {int flags = 0}) async {
    checkSshSignFlags(flags);
    if (!_owned.contains(handle.id)) throw const SshSignException('key handle is not loaded');
    try {
      return _backend.sign(handle.id, data, flags);
    } on NativeSshCallException catch (e) {
      if (e.code == _kvErrUnsupportedFlags) throw SshSignFlagsException(flags);
      if (e.code == _kvErrInvalidHandle) throw const SshSignException('key handle is not loaded');
      throw SshSignException('native signing failed (status ${e.code})');
    }
  }

  @override
  void release(SshKeyHandle handle) {
    if (_owned.remove(handle.id)) _backend.free(handle.id);
  }

  @override
  void releaseAll() {
    _owned.clear();
    _backend.freeAll();
  }
}
