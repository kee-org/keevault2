import 'dart:typed_data';

import 'package:argon2_ffi_base/argon2_ffi_base.dart';

import '../logging/logger.dart';

/// A known-answer test of the Argon2 implementation in use: Argon2d and Argon2id (KeePassXC's default) with the same
/// small inputs, version 0x13 (vectors "argon2d tiny" and "argon2id tiny" in test/argon2_vectors.json, both checked
/// against independent argon2-cffi output). Run at startup on desktop so that a missing or wrongly loaded native
/// library, or one that does not implement Argon2id, is reported on launch with a clear message instead of as a
/// failure to open a vault later.
class Argon2SelfTestFailure implements Exception {
  Argon2SelfTestFailure(this.message);
  final String message;

  @override
  String toString() => 'Argon2SelfTestFailure: $message';
}

const _passwordHex = '01080f161d242b323940474e555c636a71787f868d949ba2a9b0b7bec5ccd3da';
const _saltHex = '646b727980878e959ca3aab1b8bfc6cdd4dbe2e9f0f7fe050c131a21282f363d';
const _argon2dExpectedHashHex = '6fb452ede095042f0657e3e10776460a7df381f345d2fb23a9215306b121828c';
const _argon2idExpectedHashHex = '991f650cca088363ea696394d3a5a65ef27384c248f083b323d96a2647c3f368';

/// Argon2d (type 0) and Argon2id (type 2) with the same inputs, memory 32 KiB, 3 iterations, parallelism 4, length 32,
/// version 0x13
const _knownAnswers = [(type: 0, expected: _argon2dExpectedHashHex), (type: 2, expected: _argon2idExpectedHashHex)];

Uint8List _bytes(String hex) =>
    Uint8List.fromList([for (var i = 0; i < hex.length; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)]);

String _hex(List<int> bytes) => bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// Throws [Argon2SelfTestFailure] unless [argon2] reproduces both known answers (Argon2d and Argon2id).
Future<void> verifyArgon2(Argon2 argon2) async {
  for (final known in _knownAnswers) {
    final Uint8List hash;
    try {
      hash = await argon2.argon2Async(
        Argon2Arguments(_bytes(_passwordHex), _bytes(_saltHex), 32, 3, 32, 4, known.type, 19),
      );
    } catch (e, st) {
      l.e('Argon2 self-test (type ${known.type}) could not run', error: e, stackTrace: st);
      throw Argon2SelfTestFailure('The Argon2 library could not be used: $e');
    }
    if (_hex(hash) != known.expected) {
      l.e('Argon2 self-test (type ${known.type}) produced ${_hex(hash)}');
      throw Argon2SelfTestFailure(
        'The Argon2 library produced a wrong result. Kee Vault cannot open vaults on this system.',
      );
    }
  }
  l.d('Argon2 self-test passed');
}
