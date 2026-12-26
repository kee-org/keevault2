// The desktop record store: the file quick_unlock_v1.json in the app support directory. It is written to a temporary
// file which is then renamed over the target, so a crash never leaves a half-written record. On Linux only the user can
// read it (its contents are encrypted, but nobody else needs them). On Windows it inherits the user profile's permissions.

import 'dart:io';

import 'package:keevault/storage/app_storage_directory.dart';
import 'package:keevault/logging/logger.dart';
import 'package:keevault/ssh_agent/transport/libc_ffi.dart' show chmodPath;
import 'package:path/path.dart' as p;

import 'record_store.dart';

QuickUnlockRecordStore createQuickUnlockRecordStore() => FileQuickUnlockRecordStore();

class FileQuickUnlockRecordStore implements QuickUnlockRecordStore {
  FileQuickUnlockRecordStore({Future<Directory> Function()? directory})
    : _directory = directory ?? getAppStorageDirectory;

  static const _fileName = 'quick_unlock_v1.json';

  static const _mode0600 = 384; // 0o600
  static const _mode0700 = 448; // 0o700

  final Future<Directory> Function() _directory;

  void _restrict(String path, int mode) {
    if (!Platform.isLinux) return;
    // Some file systems have no permissions. The record is encrypted, so that is not a reason to lose quick unlock.
    if (chmodPath(path, mode) != 0) l.w('The permissions of the quick unlock record could not be restricted');
  }

  Future<File> _file() async {
    final directory = await _directory();
    return File(p.join(directory.path, _fileName));
  }

  @override
  Future<String?> load() async {
    final file = await _file();
    if (!await file.exists()) return null;
    return file.readAsString();
  }

  @override
  Future<void> save(String record) async {
    final file = await _file();
    if (!await file.parent.exists()) {
      await file.parent.create(recursive: true);
      _restrict(file.parent.path, _mode0700);
    }
    final tmp = File('${file.path}.tmp');
    // A new file, and restricted before it has any contents.
    if (await tmp.exists()) await tmp.delete();
    await tmp.create(exclusive: true);
    _restrict(tmp.path, _mode0600);
    await tmp.writeAsString(record, flush: true);
    await tmp.rename(file.path);
  }

  @override
  Future<void> delete() async {
    final file = await _file();
    if (await file.exists()) await file.delete();
  }
}
