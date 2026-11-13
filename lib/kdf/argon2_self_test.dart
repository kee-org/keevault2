import 'dart:typed_data';

import 'package:argon2_ffi_base/argon2_ffi_base.dart';

import '../logging/logger.dart';

/// A known-answer test of the Argon2 implementation in use (vector "argon2d tiny" from test/argon2_vectors.json, which the
/// native code produced and the web code is checked against). Run at startup on desktop so that a missing or wrongly loaded
/// native library is reported on launch with a clear message instead of as a failure to open the vault later.
class Argon2SelfTestFailure implements Exception {
  Argon2SelfTestFailure(this.message);
  final String message;

  @override
  String toString() => 'Argon2SelfTestFailure: $message';
}

const _passwordHex = '01080f161d242b323940474e555c636a71787f868d949ba2a9b0b7bec5ccd3da';
const _saltHex = '646b727980878e959ca3aab1b8bfc6cdd4dbe2e9f0f7fe050c131a21282f363d';
const _expectedHashHex = '6fb452ede095042f0657e3e10776460a7df381f345d2fb23a9215306b121828c';

Uint8List _bytes(String hex) =>
    Uint8List.fromList([for (var i = 0; i < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)]);

String _hex(List<int> bytes) => bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// Throws [Argon2SelfTestFailure] unless [argon2] reproduces the known answer.
Future<void> verifyArgon2(Argon2 argon2) async {
  final Uint8List hash;
  try {
    hash = await argon2.argon2Async(Argon2Arguments(_bytes(_passwordHex), _bytes(_saltHex), 32, 3, 32, 4, 0, 19));
  } catch (e, st) {
    l.e('Argon2 self-test could not run', error: e, stackTrace: st);
    throw Argon2SelfTestFailure('The Argon2 library could not be used: $e');
  }
  if (_hex(hash) != _expectedHashHex) {
    l.e('Argon2 self-test produced ${_hex(hash)}');
    throw Argon2SelfTestFailure(
      'The Argon2 library produced a wrong result. Kee Vault cannot open vaults on this system.',
    );
  }
  l.d('Argon2 self-test passed');
}
