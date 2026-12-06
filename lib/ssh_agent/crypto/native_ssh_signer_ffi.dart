// Stage 4D: dart:ffi binding for native/kv_ssh_crypto (libkv_ssh_crypto.so / .dylib / kv_ssh_crypto.dll).
//
// Library search, in order:
//   1. The `libraryPath` argument, or the environment variable KV_SSH_CRYPTO_LIB when it is set. Only that file is tried,
//      and a missing file is an error (tests use this to simulate an absent library).
//   2. macOS only: a copy already linked into the process (its symbol `kv_ssh_version` is visible).
//   3. Linux: <app dir>/lib/libkv_ssh_crypto.so (where linux/CMakeLists.txt installs it, next to the plugin libraries).
//      Windows: <app dir>/kv_ssh_crypto.dll (next to the runner exe, see windows/CMakeLists.txt).
//      macOS: <app dir>/../Frameworks/libkv_ssh_crypto.dylib (Contents/Frameworks, see reports/ssh_agent_manual_checks.md).
//
// Memory: every buffer that can hold key text is allocated with calloc in native memory, filled, passed to the call and
// zeroed before it is freed. The Dart Uint8List that the caller passed is zeroed by the caller (NativeSshSigner.load).
// Web-unsafe on purpose (dart:ffi, dart:io): only reached through the conditional import in native_ssh_signer.dart.

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:keevault/ssh_agent/crypto/native_ssh_signer_backend.dart';

/// True: this platform can have the native library.
const bool nativeSshSignerSupported = true;

const String _libraryEnvironmentVariable = 'KV_SSH_CRYPTO_LIB';
const int _statusBufferTooSmall = 7;
const int _initialOutputCapacity = 16 * 1024;

String get _libraryFileName {
  if (Platform.isWindows) return 'kv_ssh_crypto.dll';
  if (Platform.isMacOS) return 'libkv_ssh_crypto.dylib';
  return 'libkv_ssh_crypto.so';
}

/// Opens the native library. Throws [NativeSshLoadException] when no library is found or it cannot be opened or does not
/// have the expected symbols.
NativeSshBackend openNativeSshBackend({String? libraryPath}) {
  final fromEnvironment = Platform.environment[_libraryEnvironmentVariable];
  final explicit = libraryPath ?? (fromEnvironment != null && fromEnvironment.isNotEmpty ? fromEnvironment : null);
  if (explicit != null) {
    if (!File(explicit).existsSync()) {
      throw const NativeSshLoadException('the configured native library file does not exist');
    }
    return _FfiBackend.open(explicit);
  }

  if (Platform.isMacOS) {
    final linked = _processHasLibrary();
    if (linked != null) return _FfiBackend.fromLibrary(linked);
  }

  final candidates = _bundledCandidates();
  for (final path in candidates) {
    if (File(path).existsSync()) return _FfiBackend.open(path);
  }
  throw NativeSshLoadException(
    '$_libraryFileName was not found next to the app (looked in ${candidates.length} place(s))',
  );
}

/// The paths where the build puts the library, relative to the running executable.
List<String> _bundledCandidates() {
  final exeDir = File(Platform.resolvedExecutable).parent.path;
  if (Platform.isWindows) return ['$exeDir\\$_libraryFileName'];
  if (Platform.isMacOS) return ['$exeDir/../Frameworks/$_libraryFileName'];
  return ['$exeDir/lib/$_libraryFileName'];
}

DynamicLibrary? _processHasLibrary() {
  try {
    final lib = DynamicLibrary.process();
    return lib.providesSymbol('kv_ssh_version') ? lib : null;
  } on Object {
    return null;
  }
}

// ---------------------------------------------------------------------------------------------------------------------
// Native buffers come from the library's own allocator (kv_ssh_buffer_alloc / kv_ssh_buffer_free), which zeroes on
// free. That needs no C runtime lookup on any platform. Set by [_FfiBackend.fromLibrary] before any call.

late Pointer<Uint8> Function(int) _bufferAlloc;
late void Function(Pointer<Uint8>, int) _bufferFree;

/// Zeroes [length] bytes at [p] and frees it (the library zeroes again on free).
void _zeroAndFree(Pointer<Uint8> p, int length) {
  if (length > 0) p.asTypedList(length).fillRange(0, length, 0);
  _bufferFree(p, length);
}

/// Allocates [length] bytes (at least one) of zeroed native memory.
Pointer<Uint8> _allocate(int length) {
  final p = _bufferAlloc(length);
  if (p == nullptr) throw const NativeSshCallException('buffer_alloc', -1);
  return p;
}

// ---------------------------------------------------------------------------------------------------------------------
// C signatures (native/kv_ssh_crypto/src/lib.rs).

typedef _VersionC = Pointer<Int8> Function();
typedef _VersionDart = Pointer<Int8> Function();
typedef _LoadC = Int32 Function(Pointer<Uint8>, IntPtr, Pointer<Uint64>);
typedef _LoadDart = int Function(Pointer<Uint8>, int, Pointer<Uint64>);
typedef _PublicBlobC = Int32 Function(Uint64, Pointer<Uint8>, IntPtr, Pointer<IntPtr>);
typedef _PublicBlobDart = int Function(int, Pointer<Uint8>, int, Pointer<IntPtr>);
typedef _SignC = Int32 Function(Uint64, Pointer<Uint8>, IntPtr, Uint32, Pointer<Uint8>, IntPtr, Pointer<IntPtr>);
typedef _SignDart = int Function(int, Pointer<Uint8>, int, int, Pointer<Uint8>, int, Pointer<IntPtr>);
typedef _FreeC = Int32 Function(Uint64);
typedef _FreeDart = int Function(int);
typedef _FreeAllC = Int32 Function();
typedef _FreeAllDart = int Function();

final class _FfiBackend implements NativeSshBackend {
  _FfiBackend._(this._load, this._publicBlob, this._sign, this._free, this._freeAll, this.version);

  factory _FfiBackend.open(String path) {
    final DynamicLibrary lib;
    try {
      lib = DynamicLibrary.open(path);
    } on Object catch (e) {
      throw NativeSshLoadException('the native library could not be opened: $e');
    }
    return _FfiBackend.fromLibrary(lib);
  }

  factory _FfiBackend.fromLibrary(DynamicLibrary lib) {
    try {
      final version = _readCString(lib.lookupFunction<_VersionC, _VersionDart>('kv_ssh_version')());
      if (!version.startsWith('kv_ssh_crypto ')) {
        throw const NativeSshLoadException('the library is not kv_ssh_crypto');
      }
      _bufferAlloc = lib.lookupFunction<Pointer<Uint8> Function(IntPtr), Pointer<Uint8> Function(int)>(
        'kv_ssh_buffer_alloc',
      );
      _bufferFree = lib.lookupFunction<Void Function(Pointer<Uint8>, IntPtr), void Function(Pointer<Uint8>, int)>(
        'kv_ssh_buffer_free',
      );
      return _FfiBackend._(
        lib.lookupFunction<_LoadC, _LoadDart>('kv_ssh_load_openssh'),
        lib.lookupFunction<_PublicBlobC, _PublicBlobDart>('kv_ssh_public_blob'),
        lib.lookupFunction<_SignC, _SignDart>('kv_ssh_sign'),
        lib.lookupFunction<_FreeC, _FreeDart>('kv_ssh_free'),
        lib.lookupFunction<_FreeAllC, _FreeAllDart>('kv_ssh_free_all'),
        version,
      );
    } on NativeSshLoadException {
      rethrow;
    } on Object catch (e) {
      throw NativeSshLoadException('the native library is missing a symbol: $e');
    }
  }

  final _LoadDart _load;
  final _PublicBlobDart _publicBlob;
  final _SignDart _sign;
  final _FreeDart _free;
  final _FreeAllDart _freeAll;

  @override
  final String version;

  @override
  int load(Uint8List openSshText) {
    final n = openSshText.length;
    final input = _allocate(n);
    final handleOut = _allocate(8).cast<Uint64>();
    try {
      if (n > 0) input.asTypedList(n).setAll(0, openSshText);
      final rc = _load(input, n, handleOut);
      if (rc != 0) throw NativeSshCallException('kv_ssh_load_openssh', rc);
      return handleOut.value;
    } finally {
      _zeroAndFree(input, n);
      _bufferFree(handleOut.cast(), 8);
    }
  }

  @override
  Uint8List publicBlob(int handle) =>
      _withOutput('kv_ssh_public_blob', (out, cap, lenOut) => _publicBlob(handle, out, cap, lenOut));

  @override
  Uint8List sign(int handle, Uint8List data, int flags) {
    final n = data.length;
    final input = _allocate(n);
    try {
      if (n > 0) input.asTypedList(n).setAll(0, data);
      return _withOutput('kv_ssh_sign', (out, cap, lenOut) => _sign(handle, input, n, flags, out, cap, lenOut));
    } finally {
      _zeroAndFree(input, n);
    }
  }

  @override
  void free(int handle) {
    _free(handle);
  }

  @override
  void freeAll() {
    _freeAll();
  }

  /// Calls [call] with a native output buffer. On KV_ERR_BUFFER_TOO_SMALL the library has written the needed size, and
  /// the call is retried once with a buffer of that size. Each buffer is zeroed before it is freed.
  static Uint8List _withOutput(String operation, int Function(Pointer<Uint8>, int, Pointer<IntPtr>) call) {
    var capacity = _initialOutputCapacity;
    for (var attempt = 0; attempt < 2; attempt++) {
      final size = capacity;
      final out = _allocate(size);
      final lenOut = _allocate(8).cast<IntPtr>();
      try {
        final rc = call(out, size, lenOut);
        final len = lenOut.value;
        if (rc == _statusBufferTooSmall && attempt == 0 && len > 0) {
          capacity = len;
          continue;
        }
        if (rc != 0) throw NativeSshCallException(operation, rc);
        return Uint8List.fromList(out.asTypedList(len));
      } finally {
        _zeroAndFree(out, size);
        _bufferFree(lenOut.cast(), 8);
      }
    }
    throw NativeSshCallException(operation, _statusBufferTooSmall);
  }

  static String _readCString(Pointer<Int8> p) {
    final bytes = p.cast<Uint8>();
    var n = 0;
    while (bytes[n] != 0) {
      n++;
    }
    return utf8.decode(bytes.asTypedList(n));
  }
}
