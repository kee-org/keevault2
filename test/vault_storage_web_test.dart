@TestOn('browser')
library;

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/storage/vault_storage_web.dart';

import 'vault_storage_contract.dart';

// Runs under both dart2js and dart2wasm: `flutter test --platform chrome [--wasm] test/vault_storage_web_test.dart`
void main() {
  var counter = 0;
  group('IndexedDbVaultStorage', () {
    // Each test gets its own database so tests cannot affect each other
    runVaultStorageContract(
      () async => IndexedDbVaultStorage('keevault-test-${counter++}-${DateTime.now().microsecondsSinceEpoch}'),
    );

    test('data survives opening a new connection to the same database', () async {
      final name = 'keevault-test-reopen-${DateTime.now().microsecondsSinceEpoch}';
      await IndexedDbVaultStorage(name).write('u1/current.kdbx', Uint8List.fromList([4, 5, 6]));
      final stored = await IndexedDbVaultStorage(name).read('u1/current.kdbx');
      expect(stored!.bytes, [4, 5, 6]);
    });

    test('large values are stored intact', () async {
      final storage = IndexedDbVaultStorage('keevault-test-large-${DateTime.now().microsecondsSinceEpoch}');
      final data = Uint8List.fromList(List.generate(5 * 1024 * 1024, (i) => (i * 31) % 256));
      await storage.write('u1/current.kdbx', data);
      expect((await storage.read('u1/current.kdbx'))!.bytes, data);
    });
  });
}
