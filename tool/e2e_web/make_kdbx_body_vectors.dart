// Writes fixtures/kdbx_body_vectors.json: KDBX 4 bodies encoded by kdbx.dart's own code (DartKdbxBodyTransformer),
// which kdbx_body_worker_test.js checks web/kdbx_body/kdbx_body_worker.js against.
//
//   dart run tool/e2e_web/make_kdbx_body_vectors.dart     (from the repository root)
//
// Deterministic: the same vectors every time. Content is made by a formula that the test repeats ([content]), so only
// the keys and the encoded results are stored, and of large results only their SHA-256.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:kdbx/kdbx.dart';

/// Printable bytes in a pattern: content(n)[i] = 32 + (i * 7919 + seed) % 95
Uint8List content(int length, int seed) => Uint8List.fromList(List.generate(length, (i) => 32 + (i * 7919 + seed) % 95));

Future<void> main() async {
  final vectors = <Map<String, Object>>[];
  var seed = 1;
  for (final (name, length) in [
    ('empty', 0),
    ('small', 2000),
    // More than two 1 MiB HMAC blocks, and not a multiple of the AES block size
    ('several blocks', 2 * 1024 * 1024 + 12345),
  ]) {
    for (final compressed in [false, true]) {
      seed++;
      final key = content(32 + 16 + 64, seed * 31);
      final params = KdbxBodyParams(
        cipher: Cipher.aes,
        cipherKey: key.sublist(0, 32),
        iv: key.sublist(32, 48),
        hmacKey: key.sublist(48),
        compressed: compressed,
      );
      final encoded = await const DartKdbxBodyTransformer().encode(content(length, seed), params);
      vectors.add({
        'name': '$name${compressed ? ', compressed' : ''}',
        'length': length,
        'seed': seed,
        'keySeed': seed * 31,
        'compressed': compressed,
        if (encoded.length < 300000) 'encoded': base64.encode(encoded),
        'encodedSha256': sha256.convert(encoded).toString(),
      });
    }
  }
  final out = File('${File.fromUri(Platform.script).parent.path}/fixtures/kdbx_body_vectors.json');
  await out.writeAsString(const JsonEncoder.withIndent(' ').convert(vectors));
  stdout.writeln('Wrote ${vectors.length} vectors to ${out.path}');
}
