import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/storage/vault_storage_io.dart';

import 'vault_storage_contract.dart';

void main() {
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('vault_storage_test');
  });
  tearDown(() async {
    await root.delete(recursive: true);
  });

  group('IoVaultStorage', () {
    runVaultStorageContract(() async => IoVaultStorage(() async => root));

    test('stores files at the same paths as before the storage abstraction', () async {
      final storage = IoVaultStorage(() async => root);
      await storage.write('abc_-/current.kdbx', Uint8List.fromList([1, 2, 3]));
      expect(await File('${root.path}/abc_-/current.kdbx').readAsBytes(), [1, 2, 3]);
    });

    test('leaves no temporary file behind and ignores stray temporary files when listing', () async {
      final storage = IoVaultStorage(() async => root);
      await storage.write('u1/current.kdbx', Uint8List.fromList([1]));
      await File('${root.path}/u1/current.kdbx.tmp').writeAsBytes([9]);
      expect(await storage.list('u1/'), ['u1/current.kdbx']);
      expect(await File('${root.path}/u1/current.kdbx').readAsBytes(), [1]);
    });

    test('a failed write keeps the previous content', () async {
      final storage = IoVaultStorage(() async => root, renameRetryDelay: Duration.zero);
      await storage.write('u1/current.kdbx', Uint8List.fromList([1, 2]));
      // A directory in the way of the temporary file makes the write fail before the rename
      await Directory('${root.path}/u1/current.kdbx.tmp').create();
      await expectLater(storage.write('u1/current.kdbx', Uint8List.fromList([3])), throwsA(isA<FileSystemException>()));
      expect(await File('${root.path}/u1/current.kdbx').readAsBytes(), [1, 2]);
    });

    test('reads data written by something else (for example the iOS extension)', () async {
      await Directory('${root.path}/u1').create();
      await File('${root.path}/u1/autofill.kdbx').writeAsBytes([5, 6]);
      final storage = IoVaultStorage(() async => root);
      expect((await storage.read('u1/autofill.kdbx'))!.bytes, [5, 6]);
    });
  });
}
