// The desktop record store: the file quick_unlock_v1.json in the app support directory. It is written to a temporary
// file which is then renamed over the target, so a crash never leaves a half-written record.

import 'dart:io';

import 'package:keevault/storage/app_storage_directory.dart';
import 'package:path/path.dart' as p;

import 'record_store.dart';

QuickUnlockRecordStore createQuickUnlockRecordStore() => FileQuickUnlockRecordStore();

class FileQuickUnlockRecordStore implements QuickUnlockRecordStore {
  FileQuickUnlockRecordStore({Future<Directory> Function()? directory})
    : _directory = directory ?? getAppStorageDirectory;

  static const _fileName = 'quick_unlock_v1.json';

  final Future<Directory> Function() _directory;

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
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(record, flush: true);
    await tmp.rename(file.path);
  }

  @override
  Future<void> delete() async {
    final file = await _file();
    if (await file.exists()) await file.delete();
  }
}
