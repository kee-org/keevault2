@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'passkey_vectors.g.dart';

// VM only: the embedded copy must be the JSON file byte for byte. If this fails, regenerate the embedding with:
//   dart run tool/passkey_vectors/generate_embedding.dart
void main() {
  test('passkey_vectors.g.dart embeds passkey-vectors.json exactly', () {
    final json = File('test/kprpc/passkeys/passkey-vectors.json').readAsStringSync();
    expect(kPasskeyVectorsJson, json);
  });
}
