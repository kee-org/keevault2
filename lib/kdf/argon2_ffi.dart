import 'package:argon2_ffi_base/argon2_ffi_base.dart';
import 'package:flutter/foundation.dart';
import 'package:keevault/config/platform.dart';
import 'package:keevault/logging/logger.dart';

import 'argon2_native_loader.dart';

Argon2 createArgon2() {
  // The native library is bundled as a dynamic library on every platform other than the Apple ones, where the flag only
  // changes how it is found. macOS must not force it: see loadNativeArgon2.
  if (!KeeVaultPlatform.isMacOS) Argon2.resolveLibraryForceDynamic = true;
  return FlutterArgon2();
}

class FlutterArgon2 extends Argon2 {
  // Loaded in whichever isolate runs the hash (static state is per isolate), see loadNativeArgon2
  static final singleton = loadNativeArgon2();

  @override
  Uint8List argon2(Argon2Arguments args) {
    throw StateError('Use [argon2Async]');
  }

  @override
  Future<Uint8List> argon2Async(Argon2Arguments args) async {
    final started = Stopwatch()..start();
    try {
      l.t('Starting argon2');
      // As of 20250619 and dev environment present at that time (e.g. Flutter 3.29)
      // All of the below implementations take 7-10 seconds to execute, with essentially all of the time taken by Dart internals and none by the actual computation such as _runArgon2. When the same code is executed from a debug session in Android studio, it works instantly.
      //return await Isolate.run(() => _runArgon2(args), debugName: 'argon2');
      final result = await compute(FlutterArgon2._runArgon2, args);
      if (result.length != args.length) {
        throw StateError('Native Argon2 returned ${result.length} bytes instead of ${args.length}');
      }
      return result;
      //return await compute((args) async => Uint8List.fromList([...args.salt]), args);
      //return await compute((args) async => Uint8List.fromList([...args]), [1, 2]);
    } catch (e, st) {
      // The native library returns NULL (an UnsupportedError here) for an unsupported type or version, or on failure
      l.e('Native Argon2 failed (type ${args.type}, version ${args.version})', error: e, stackTrace: st);
      throw StateError('Native Argon2 computation failed (type ${args.type}, version ${args.version}): $e');
    } finally {
      l.d('Finished argon2 in ${started.elapsedMilliseconds}ms');
    }
  }

  static Uint8List _runArgon2(Argon2Arguments args) {
    return singleton.argon2(args);
  }

  @override
  bool get isFfi => true;

  @override
  bool get isImplemented => true;
}
