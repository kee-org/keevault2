import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:argon2_ffi_base/argon2_ffi_base.dart';
import 'package:flutter_test/flutter_test.dart';

// Checks the vectors that the web implementation is tested against with the native implementation that generated them.
// Needs the native library: set ARGON2_FFI_LIB to its path (see tool/gen_argon2_vectors.dart for how to build it) or
// run `flutter build linux` first.
String? _findLibrary() {
  final fromEnv = Platform.environment['ARGON2_FFI_LIB'];
  if (fromEnv != null && File(fromEnv).existsSync()) return fromEnv;
  final bundle = Directory('build/linux/x64');
  if (bundle.existsSync()) {
    for (final mode in ['release', 'debug', 'profile']) {
      final f = File('${bundle.path}/$mode/bundle/lib/libargon2_ffi_plugin.so');
      if (f.existsSync()) return f.absolute.path;
    }
  }
  return null;
}

Uint8List _bytes(String hex) =>
    Uint8List.fromList([for (var i = 0; i < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)]);

void main() {
  final lib = _findLibrary();
  test(
    'native argon2 reproduces the stored vectors',
    () {
      final argon2 = Argon2FfiFlutter(resolveLibrary: (_) => lib!);
      final vectors = (jsonDecode(File('test/argon2_vectors.json').readAsStringSync()) as List)
          .cast<Map<String, dynamic>>();
      expect(vectors, isNotEmpty);
      for (final v in vectors) {
        final hash = argon2.argon2(
          Argon2Arguments(
            _bytes(v['passwordHex']),
            _bytes(v['saltHex']),
            v['memKiB'],
            v['iterations'],
            32,
            v['parallelism'],
            v['type'],
            v['version'],
          ),
        );
        expect(hash.map((e) => e.toRadixString(16).padLeft(2, '0')).join(), v['hashHex'], reason: v['name']);
      }
    },
    skip: lib == null && Platform.isLinux ? 'native argon2 library not found (set ARGON2_FFI_LIB)' : false,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
