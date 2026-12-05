import 'dart:typed_data';

import 'package:keevault/storage/vault_storage_web.dart';

import 'vault_benchmark.dart';

Future<BenchStore> createAppStore() async => _AppStore(IndexedDbVaultStorage('keevault-benchmark'));

class _AppStore implements BenchStore {
  _AppStore(this._storage);
  final IndexedDbVaultStorage _storage;

  @override
  String get description => 'IndexedDB (the app\'s IndexedDbVaultStorage)';

  @override
  Future<void> write(String key, Uint8List bytes) => _storage.write(key, bytes);
}
