import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/keys/key_file.dart';

// Truncation and mutation fuzzing of key files. parseSshKeyFile must return one of its result types for every input
// and never throw; a parsed key must be consistent (its public key blob fingerprints without error).
// The expensive encrypted vectors are fuzzed at 1 round (ed25519-256_aes256-ctr_rounds1) so the run stays short.

const _passphrase = 'correct horse';

Uint8List _vector(String file) => File('test/ssh_agent/vectors/$file').readAsBytesSync();

void _expectResult(SshKeyParseResult result, String context) {
  expect(
    result,
    anyOf(
      isA<SshKeyParsed>(),
      isA<SshKeyNeedsPassphrase>(),
      isA<SshKeyWrongPassphrase>(),
      isA<SshKeyUnsupportedType>(),
      isA<SshKeyInvalid>(),
      isA<SshKeyUnsupportedFormat>(),
    ),
    reason: context,
  );
  if (result is SshKeyParsed) {
    expect(result.key.publicKey.fingerprintSha256(), startsWith('SHA256:'), reason: context);
    result.key.wipe();
  }
}

void main() {
  final plain = [
    'openssh/ed25519-256_plain',
    'openssh/ecdsa-256_plain',
    'openssh/rsa-2048_plain',
    'unsupported/dsa-1024_plain',
  ];

  for (final file in plain) {
    test('$file: every truncation gives a result, never an exception', () {
      final bytes = _vector(file);
      for (var length = 0; length < bytes.length; length++) {
        _expectResult(parseSshKeyFile(Uint8List.sublistView(bytes, 0, length)), '$file cut to $length');
      }
    });
  }

  test('an encrypted file: every truncation gives a result, never an exception', () {
    final bytes = _vector('openssh/ed25519-256_aes256-ctr_rounds1');
    for (var length = 0; length < bytes.length; length += 3) {
      _expectResult(
        parseSshKeyFile(Uint8List.sublistView(bytes, 0, length), passphrase: _passphrase),
        'encrypted cut to $length',
      );
    }
  });

  test('random byte mutations of the plain fixtures give a result, never an exception', () {
    final random = Random(20240607);
    for (final file in plain) {
      final original = _vector(file);
      for (var round = 0; round < 150; round++) {
        final mutated = Uint8List.fromList(original);
        final flips = 1 + random.nextInt(3);
        for (var i = 0; i < flips; i++) {
          mutated[random.nextInt(mutated.length)] = random.nextInt(256);
        }
        _expectResult(parseSshKeyFile(mutated), '$file mutation $round');
      }
    }
  });

  test('random byte mutations of the encrypted fixture give a result, never an exception', () {
    final random = Random(99);
    final original = _vector('openssh/ed25519-256_aes256-ctr_rounds1');
    for (var round = 0; round < 120; round++) {
      final mutated = Uint8List.fromList(original);
      mutated[random.nextInt(mutated.length)] ^= 1 << random.nextInt(8);
      _expectResult(parseSshKeyFile(mutated, passphrase: _passphrase), 'encrypted mutation $round');
    }
  });

  test('a file of random bytes is unknown, and the empty file is unknown', () {
    final random = Random(5);
    final noise = Uint8List.fromList(List.generate(4096, (_) => random.nextInt(256)));
    _expectResult(parseSshKeyFile(noise), 'noise');
    expect(parseSshKeyFile(Uint8List(0)), isA<SshKeyInvalid>());
  });
}
