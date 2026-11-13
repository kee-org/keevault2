import 'package:argon2_ffi_base/argon2_ffi_base.dart';

import '../config/platform.dart';
import '../logging/logger.dart';

/// Where the macOS copy of the native Argon2 code lives if it cannot be found in the running process: the CocoaPods
/// `argon2_ffi` pod is built as a dynamic framework and embedded in `Contents/Frameworks`.
const macosFrameworkLibraryPath = 'argon2_ffi.framework/argon2_ffi';

/// Loads the native Argon2 code (spec 11.3). Must be called in the isolate that runs it: static state is per isolate.
///
/// On macOS the pod is linked into the app as a dynamic framework, which `dyld` loads at launch, so its exported symbols
/// (`hp_argon2_hash` is marked `ARGON2_PUBLIC`) are visible through `DynamicLibrary.process()`. That is what
/// `argon2_ffi_base` does on Apple platforms unless it is told to force a dynamic library, so the macOS path simply must not
/// force it: forcing makes it look for `libargon2_ffi.dylib`, a file that does not exist in a Flutter macOS app.
/// Why `process()` first: it does not depend on the framework's name or location, it keeps working if the pod is ever linked
/// statically, and it does not go through `dlopen` path rules or library validation.
/// Fallback, tried only if the symbol lookup fails: open the embedded framework by its install name
/// ([macosFrameworkLibraryPath]), which `dlopen` resolves against the already loaded image.
Argon2FfiFlutter loadNativeArgon2() {
  if (!KeeVaultPlatform.isMacOS) {
    // The native library is bundled as a dynamic library on every other platform (the flag only matters on Apple platforms)
    Argon2.resolveLibraryForceDynamic = true;
    return Argon2FfiFlutter();
  }
  Argon2.resolveLibraryForceDynamic = false;
  try {
    return Argon2FfiFlutter();
  } on Object catch (e) {
    l.w('Argon2 was not found in the process ($e); trying the embedded framework $macosFrameworkLibraryPath');
    Argon2.resolveLibraryForceDynamic = true;
    return Argon2FfiFlutter(resolveLibrary: (_) => macosFrameworkLibraryPath);
  }
}
