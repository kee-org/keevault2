import 'dart:io';
import 'dart:typed_data';

import 'package:keevault/storage/vault_storage_io.dart';

import 'vault_benchmark.dart';

Future<BenchStore> createAppStore() async {
  final directory = await Directory.systemTemp.createTemp('keevault-benchmark-');
  return _AppStore(IoVaultStorage(() async => directory));
}

class _AppStore implements BenchStore {
  _AppStore(this._storage);
  final IoVaultStorage _storage;

  @override
  String get description => 'files (the app\'s IoVaultStorage)';

  @override
  Future<void> write(String key, Uint8List bytes) => _storage.write(key, bytes);
}
