import 'dart:io';
import 'dart:typed_data';

import 'package:argon2_ffi_base/argon2_ffi_base.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kdf/argon2_self_test.dart';

class _Fake extends Argon2 {
  _Fake(this.result);
  final Future<Uint8List> Function() result;
  @override
  Future<Uint8List> argon2Async(Argon2Arguments args) => result();
  @override
  Uint8List argon2(Argon2Arguments args) => throw UnimplementedError();
  @override
  bool get isFfi => true;
  @override
  bool get isImplemented => true;
}

Uint8List _hex(String hex) =>
    Uint8List.fromList([for (var i = 0; i < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)]);

void main() {
  test('passes when the implementation gives the known answer', () async {
    await verifyArgon2(_Fake(() async => _hex('6fb452ede095042f0657e3e10776460a7df381f345d2fb23a9215306b121828c')));
  });

  test('fails with a clear message on a wrong answer', () async {
    await expectLater(
      verifyArgon2(_Fake(() async => Uint8List(32))),
      throwsA(isA<Argon2SelfTestFailure>().having((e) => e.message, 'message', contains('wrong result'))),
    );
  });

  test('fails when the library cannot be used at all', () async {
    await expectLater(
      verifyArgon2(_Fake(() async => throw ArgumentError('Failed to lookup symbol hp_argon2_hash'))),
      throwsA(isA<Argon2SelfTestFailure>().having((e) => e.message, 'message', contains('could not be used'))),
    );
  });

  test(
    'the real native library passes (Linux, when it has been built)',
    () async {
      final lib = File('build/linux/x64/release/bundle/lib/libargon2_ffi_plugin.so');
      final argon2 = Argon2FfiFlutter(resolveLibrary: (_) => lib.absolute.path);
      // argon2Async of the plugin class would use an isolate; the synchronous call is the same code
      final hash = argon2.argon2(
        Argon2Arguments(
          _hex('01080f161d242b323940474e555c636a71787f868d949ba2a9b0b7bec5ccd3da'),
          _hex('646b727980878e959ca3aab1b8bfc6cdd4dbe2e9f0f7fe050c131a21282f363d'),
          32,
          3,
          32,
          4,
          0,
          19,
        ),
      );
      await verifyArgon2(_Fake(() async => hash));
    },
    skip: !Platform.isLinux || !File('build/linux/x64/release/bundle/lib/libargon2_ffi_plugin.so').existsSync()
        ? 'native library not built'
        : false,
  );
}
