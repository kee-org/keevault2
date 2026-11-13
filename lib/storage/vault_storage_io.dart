import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../logging/logger.dart';
import 'app_storage_directory.dart';
import 'vault_storage.dart';

VaultStorage createVaultStorage() => IoVaultStorage(getAppStorageDirectory);

/// Files below a root directory. Writes go to a temporary file in the same directory that is then renamed over the
/// destination so that a crash can never leave a half-written vault.
class IoVaultStorage implements VaultStorage {
  IoVaultStorage(this._rootProvider, {this.renameRetryDelay = const Duration(milliseconds: 50)});

  final Future<Directory> Function() _rootProvider;

  /// Antivirus software and indexers can briefly hold a freshly written file open on Windows, which makes the rename
  /// fail.
  final Duration renameRetryDelay;
  static const _renameAttempts = 5;
  static const _tmpSuffix = '.tmp';

  Future<File> _file(String key) async {
    checkVaultStorageKey(key);
    final root = await _rootProvider();
    return File(p.joinAll([root.path, ...key.split('/')]));
  }

  @override
  Future<StoredBytes?> read(String key) async {
    try {
      final file = await _file(key);
      final modified = await file.lastModified();
      final bytes = await file.readAsBytes();
      return StoredBytes(bytes, modified);
    } on ArgumentError {
      rethrow;
    } catch (e) {
      return null;
    }
  }

  @override
  Future<DateTime?> lastModified(String key) async {
    try {
      return await (await _file(key)).lastModified();
    } on ArgumentError {
      rethrow;
    } catch (e) {
      return null;
    }
  }

  @override
  Future<DateTime> write(String key, Uint8List bytes) async {
    final file = await _file(key);
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}$_tmpSuffix');
    try {
      await tmp.writeAsBytes(bytes, flush: true);
      await _renameWithRetry(tmp, file);
    } catch (e) {
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {
        // best effort only
      }
      rethrow;
    }
    return await file.lastModified();
  }

  Future<void> _renameWithRetry(File from, File to) async {
    for (var attempt = 1; ; attempt++) {
      try {
        await from.rename(to.path);
        return;
      } on FileSystemException catch (e) {
        if (attempt >= _renameAttempts) rethrow;
        l.d('Retrying file rename after: ${e.message}');
        await Future<void>.delayed(renameRetryDelay);
      }
    }
  }

  @override
  Future<bool> exists(String key) async => (await _file(key)).exists();

  @override
  Future<void> delete(String key) async {
    final file = await _file(key);
    try {
      await file.delete();
    } on PathNotFoundException {
      // already gone
    }
  }

  @override
  Future<void> copy(String fromKey, String toKey) async {
    final source = await _file(fromKey);
    final target = await _file(toKey);
    await target.parent.create(recursive: true);
    final tmp = File('${target.path}$_tmpSuffix');
    try {
      await source.copy(tmp.path);
      await _renameWithRetry(tmp, target);
    } catch (e) {
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {
        // best effort only
      }
      rethrow;
    }
  }

  @override
  Future<List<String>> list(String prefix) async {
    final slash = prefix.lastIndexOf('/');
    final dirKey = slash < 0 ? '' : prefix.substring(0, slash);
    final namePrefix = prefix.substring(slash + 1);
    if (dirKey.isNotEmpty) checkVaultStorageKey(dirKey);
    final root = await _rootProvider();
    final dir = Directory(dirKey.isEmpty ? root.path : p.joinAll([root.path, ...dirKey.split('/')]));
    if (!await dir.exists()) return [];
    final keys = <String>[];
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File) continue;
      final name = p.basename(entity.path);
      if (name.endsWith(_tmpSuffix) || !name.startsWith(namePrefix)) continue;
      keys.add(dirKey.isEmpty ? name : '$dirKey/$name');
    }
    keys.sort();
    return keys;
  }
}
