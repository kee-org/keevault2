import 'package:argon2_ffi_base/argon2_ffi_base.dart';
import 'package:meta/meta.dart';

import 'argon2_ffi.dart' if (dart.library.js_interop) 'argon2_web.dart' as impl;

/// The Argon2 implementation for this platform: native code through FFI (on its own isolate) or, on web, a Web Worker.
Argon2 createArgon2() => _override ?? _instance;

// One shared instance because the web implementation owns a worker that should not be duplicated.
final Argon2 _instance = impl.createArgon2();

Argon2? _override;

/// Lets a test of code that opens and saves vaults run without the native library or a browser worker, with a fast
/// stand-in. Pass null afterwards.
@visibleForTesting
set argon2ForTesting(Argon2? value) => _override = value;
