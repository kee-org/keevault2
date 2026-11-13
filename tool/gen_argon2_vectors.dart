// Generates test/argon2_vectors.json with the native (FFI) Argon2 implementation that the mobile and desktop apps use,
// so that the web implementation can be checked against it.
//
// Build the native library from the sources used by argon2_ffi (ios/Classes/argon2src) for example with
//   gcc -O2 -shared -fPIC -o libargon2_ffi_plugin.so argon2_ffi.c argon2src/{argon2,core,encoding,genkat,ref,thread}.c \
//       argon2src/blake2/blake2b.c -Iargon2src -lpthread
// then run
//   ARGON2_FFI_LIB=/path/to/libargon2_ffi_plugin.so dart run tool/gen_argon2_vectors.dart
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:argon2_ffi_base/argon2_ffi_base.dart';

class _Case {
  final String name;
  final int type; // KDBX numbering: 0 = Argon2d, 2 = Argon2id (not supported by the argon2_ffi wrapper)
  final int memKiB;
  final int iterations;
  final int parallelism;
  final int passwordLength;
  _Case(this.name, this.type, this.memKiB, this.iterations, this.parallelism, [this.passwordLength = 32]);
}

// The mobile apps' Argon2Params.forStrength (lib/argon2_params.dart), memory in KiB
final _cases = [
  _Case('veryLow', 0, 75 * 1024, 2, 4),
  _Case('low', 0, 50 * 1024, 1, 4),
  _Case('medium', 0, 25 * 1024, 1, 4),
  _Case('high', 0, 10 * 1024, 1, 4),
  _Case('veryHigh', 0, 3 * 1024, 1, 4),
  _Case('argon2d single lane', 0, 64, 1, 1),
  _Case('argon2d tiny', 0, 32, 3, 4),
  _Case('argon2d memory not a multiple of 4 lanes', 0, 1000, 2, 3),
  _Case('argon2d short password', 0, 256, 2, 2, 5),
  _Case('argon2d long password', 0, 256, 2, 2, 1000),
];

Uint8List _pattern(int length, int seed) =>
    Uint8List.fromList([for (var i = 0; i < length; i++) (i * 7 + seed) & 0xff]);

String _hex(List<int> b) => b.map((e) => e.toRadixString(16).padLeft(2, '0')).join();

void main() {
  final lib = Platform.environment['ARGON2_FFI_LIB'];
  if (lib == null) {
    stderr.writeln('Set ARGON2_FFI_LIB to the native argon2 library');
    exit(1);
  }
  final argon2 = Argon2FfiFlutter(resolveLibrary: (_) => lib);
  final vectors = <Map<String, Object>>[];
  for (final c in _cases) {
    final password = _pattern(c.passwordLength, 1);
    final salt = _pattern(32, 100);
    final hash = argon2.argon2(
      Argon2Arguments(password, salt, c.memKiB, c.iterations, 32, c.parallelism, c.type, 0x13),
    );
    vectors.add({
      'name': c.name,
      'type': c.type,
      'version': 0x13,
      'memKiB': c.memKiB,
      'iterations': c.iterations,
      'parallelism': c.parallelism,
      'passwordHex': _hex(password),
      'saltHex': _hex(salt),
      'hashHex': _hex(hash),
      'slow': c.memKiB >= 1024 * 10,
    });
  }
  File('test/argon2_vectors.json').writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(vectors)}\n');
  stdout.writeln('Wrote ${vectors.length} vectors');
}
