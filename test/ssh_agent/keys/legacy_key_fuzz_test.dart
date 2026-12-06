import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/keys/key_file.dart';

// Truncation and mutation fuzzing of the PEM, PKCS#8 and PPK fixtures. Every input must give one of the result types
// and never throw. Argon2 is not run here: encrypted PPK v3 files stop at SshKeyNeedsAsync in the synchronous parser.

final List<Map<String, dynamic>> _entries =
    (jsonDecode(File('test/ssh_agent/vectors/manifest.json').readAsStringSync())['files'] as List)
        .cast<Map<String, dynamic>>();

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
      isA<SshKeyNeedsAsync>(),
    ),
    reason: context,
  );
  if (result is SshKeyParsed) {
    expect(result.key.publicKey.fingerprintSha256(), startsWith('SHA256:'), reason: context);
    result.key.wipe();
  }
}

void main() {
  final entries = _entries
      .where((e) => (e['format'] == 'pem' || e['format'] == 'pkcs8' || e['format'] == 'ppk') && e['expect'] == 'parse')
      .toList();

  for (final entry in entries) {
    final file = entry['file'] as String;
    final passphrase = entry['passphrase'] as String?;
    final bytes = File('test/ssh_agent/vectors/$file').readAsBytesSync();

    test('$file: every truncation gives a result, never an exception', () {
      for (var length = 0; length < bytes.length; length += bytes.length > 800 ? 7 : 1) {
        _expectResult(
          parseSshKeyFile(Uint8List.sublistView(bytes, 0, length), passphrase: passphrase),
          '$file cut $length',
        );
      }
    });

    test('$file: random single-byte mutations give a result, never an exception', () {
      final random = Random(entries.indexOf(entry) + 1);
      for (var i = 0; i < 60; i++) {
        final mutated = Uint8List.fromList(bytes);
        final index = random.nextInt(mutated.length);
        mutated[index] ^= 1 + random.nextInt(255);
        _expectResult(parseSshKeyFile(mutated, passphrase: passphrase), '$file mutated at $index');
      }
    });
  }

  test('an unencrypted Ed25519 PKCS#8 key mutated in its seed gives a result on the async path', () async {
    final bytes = File('test/ssh_agent/vectors/pkcs8/ed25519-256_plain.pem').readAsBytesSync();
    final random = Random(7);
    for (var i = 0; i < 25; i++) {
      final mutated = Uint8List.fromList(bytes);
      final index = random.nextInt(mutated.length);
      mutated[index] ^= 1 + random.nextInt(255);
      _expectResult(await parseSshKeyFileAsync(mutated), 'ed25519 pkcs8 mutated at $index');
    }
  });
}
