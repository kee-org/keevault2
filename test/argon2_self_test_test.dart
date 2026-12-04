import 'dart:io';
import 'dart:typed_data';

import 'package:argon2_ffi_base/argon2_ffi_base.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kdf/argon2_self_test.dart';

const _argon2dAnswer = '6fb452ede095042f0657e3e10776460a7df381f345d2fb23a9215306b121828c';
const _argon2idAnswer = '991f650cca088363ea696394d3a5a65ef27384c248f083b323d96a2647c3f368';

class _Fake extends Argon2 {
  _Fake(this.result);
  final Future<Uint8List> Function(Argon2Arguments args) result;
  @override
  Future<Uint8List> argon2Async(Argon2Arguments args) => result(args);
  @override
  Uint8List argon2(Argon2Arguments args) => throw UnimplementedError();
  @override
  bool get isFfi => true;
  @override
  bool get isImplemented => true;
}

/// An implementation that answers each type with the given hex, by type
_Fake _answering({required String argon2d, required String argon2id}) => _Fake((args) async {
  return _hex(args.type == 2 ? argon2id : argon2d);
});

Uint8List _hex(String hex) =>
    Uint8List.fromList([for (var i = 0; i < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)]);

void main() {
  test('passes when the implementation gives both known answers', () async {
    await verifyArgon2(_answering(argon2d: _argon2dAnswer, argon2id: _argon2idAnswer));
  });

  test('checks the Argon2id answer with type 2 and the Argon2d answer with type 0', () async {
    final types = <int>[];
    await verifyArgon2(
      _Fake((args) async {
        types.add(args.type);
        expect(args.version, 19);
        expect(args.memory, 32);
        expect(args.iterations, 3);
        expect(args.parallelism, 4);
        expect(args.length, 32);
        return _hex(args.type == 2 ? _argon2idAnswer : _argon2dAnswer);
      }),
    );
    expect(types, [0, 2]);
  });

  test('fails with a clear message on a wrong answer', () async {
    await expectLater(
      verifyArgon2(_Fake((args) async => Uint8List(32))),
      throwsA(isA<Argon2SelfTestFailure>().having((e) => e.message, 'message', contains('wrong result'))),
    );
  });

  test('fails when the Argon2d answer is right but the Argon2id answer is wrong', () async {
    await expectLater(
      verifyArgon2(_answering(argon2d: _argon2dAnswer, argon2id: _argon2dAnswer)),
      throwsA(isA<Argon2SelfTestFailure>().having((e) => e.message, 'message', contains('wrong result'))),
    );
  });

  test('fails when the library cannot be used at all', () async {
    await expectLater(
      verifyArgon2(_Fake((args) async => throw ArgumentError('Failed to lookup symbol hp_argon2_hash'))),
      throwsA(isA<Argon2SelfTestFailure>().having((e) => e.message, 'message', contains('could not be used'))),
    );
  });

  test(
    'the real native library passes (Linux, when it has been built)',
    () async {
      // Set ARGON2_FFI_LIB to test a library other than the built bundle (e.g. one built from argon2_ffi on its own)
      final fromEnv = Platform.environment['ARGON2_FFI_LIB'];
      final lib = fromEnv != null && File(fromEnv).existsSync()
          ? File(fromEnv)
          : File('build/linux/x64/release/bundle/lib/libargon2_ffi_plugin.so');
      // argon2Async of the plugin class would use an isolate; the synchronous call is the same code
      await verifyArgon2(Argon2FfiFlutter(resolveLibrary: (_) => lib.absolute.path));
    },
    skip:
        !Platform.isLinux ||
            !(File(Platform.environment['ARGON2_FFI_LIB'] ?? '').existsSync() ||
                File('build/linux/x64/release/bundle/lib/libargon2_ffi_plugin.so').existsSync())
        ? 'native library not built (set ARGON2_FFI_LIB or build the Linux bundle)'
        : false,
  );
}
