// Shared types for the legacy key file parsers (PEM, PKCS#8, PPK). Each parser either finishes synchronously with a key,
// or returns a [KeyFileDeferred] when the rest of the work is asynchronous (Argon2 for PPK v3, Ed25519 public key
// derivation for PKCS#8 and PPK). key_file.dart turns these into the public results.

import 'dart:typed_data';

import 'package:cryptography/dart.dart' show DartEd25519;
import 'package:keevault/kprpc/session/constant_time.dart';
import 'package:keevault/ssh_agent/keys/private_key.dart';

/// Why a legacy key file could not be read. Mirrors the three failure results in key_file.dart.
enum KeyFileFailure { invalid, needsPassphrase, wrongPassphrase }

/// Thrown by the legacy parsers. The message never contains key material or passphrases.
class KeyFileException implements Exception {
  const KeyFileException(this.failure, this.message);

  final KeyFileFailure failure;
  final String message;

  @override
  String toString() => 'KeyFileException(${failure.name}): $message';
}

/// The outcome of a legacy parse step.
sealed class KeyFileStep {
  const KeyFileStep();
}

/// The key was read synchronously.
final class KeyFileReady extends KeyFileStep {
  const KeyFileReady(this.key, {required this.encrypted});

  final SshPrivateKey key;
  final bool encrypted;
}

/// The key needs asynchronous work before it can be returned. [run] does that work and returns the key, or throws a
/// [KeyFileException] or a typed key exception.
final class KeyFileDeferred extends KeyFileStep {
  const KeyFileDeferred({required this.encrypted, required this.run});

  final bool encrypted;
  final Future<SshPrivateKey> Function() run;
}

/// Ed25519 keys from PKCS#8 and PPK files. The public key is derived from the 32-byte seed with the pure-Dart
/// implementation (async, so it is always deferred), and when the file carries a public key it must match. Throws
/// [KeyFileException] (invalid) on a mismatch. The seed is copied by the key and the local copy is zeroed.
Future<SshPrivateKey> finishEd25519(Uint8List seed, Uint8List? filePublicKey, String comment) async {
  final local = Uint8List.fromList(seed);
  try {
    final keyPair = await DartEd25519().newKeyPairFromSeed(local);
    final derived = Uint8List.fromList((await keyPair.extractPublicKey()).bytes);
    if (filePublicKey != null && !constantTimeEquals(derived, filePublicKey)) {
      throw const KeyFileException(KeyFileFailure.invalid, 'ed25519 public key does not match the seed');
    }
    return SshEd25519PrivateKey(seed: local, publicKey: derived, comment: comment);
  } finally {
    wipeBytes(local);
  }
}

/// Zeroes [bytes] and returns it, for chaining.
Uint8List wipeBytes(Uint8List bytes) {
  bytes.fillRange(0, bytes.length, 0);
  return bytes;
}
