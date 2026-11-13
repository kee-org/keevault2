import 'dart:typed_data';

import 'kv1_data.dart';

/// Where there is no browser, there is no Kee Vault 1 data.
Kv1Data createKv1Data() => const Kv1Data(localStorage: _NoLocalStorage(), filesCache: _NoFilesCache());

class _NoLocalStorage implements Kv1LocalStorage {
  const _NoLocalStorage();

  @override
  List<String> keys() => const [];

  @override
  String? read(String key) => null;

  @override
  void remove(String key) {}
}

class _NoFilesCache implements Kv1FilesCache {
  const _NoFilesCache();

  @override
  Future<bool> exists() async => false;

  @override
  Future<Uint8List?> read(String fileId) async => null;

  @override
  Future<void> deleteDatabase() async {}
}

/// Where Kee Vault 2 records what it has done with Kee Vault 1's data. Without a browser, nothing is kept.
Kv1RecoveryRecordStore createKv1RecoveryRecordStore() => Kv1MemoryRecordStore();
