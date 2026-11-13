import 'dart:convert';
import 'dart:typed_data';

import 'package:keevault/web/kv1_data.dart';

// Fixtures shaped like the real data of Kee Vault 1 (app/scripts/collections/file-info-collection.js and
// models/app-settings-model.js): a JSON array of file info attributes in `fileInfo<userId>` and the settings model's
// attributes, including its literal dotted `userEmailHashedIdLookup.<hash>` keys, in `appSettings`.

const kv1TestUserId = 'qWb7aZ9e0o+dSz3n/1N2c5FQ6xYp8L4tVAkE7mRjHuI=';
const kv1TestEmailHash = 'Gk2xvNc1B0yQ+OeT4sP9uYLzW3hD8aFmRnJ6iXbCtVo=';
const kv1TestFileId = '6f1c3a7e-5b0d-4c1a-9a43-0e2d8b7c9f10';

String kv1FileInfoJson({
  String id = kv1TestFileId,
  bool modified = true,
  String storage = 'vault',
  String syncDate = '2025-01-02T03:04:05.678Z',
  String openDate = '2025-01-02T03:04:05.000Z',
}) => jsonEncode([
  {
    'id': id,
    'name': 'My Kee Vault',
    'storage': storage,
    'path': 'ab12cd',
    'modified': modified,
    'editState': modified ? {'tombstones': [], 'history': {}} : null,
    'rev': 'rev-1',
    'syncDate': syncDate,
    'openDate': openDate,
    'keyFileName': null,
    'keyFileHash': null,
    'opts': null,
    'backup': null,
    'fingerprint': null,
  },
]);

String kv1AppSettingsJson({String? email = 'someone@example.com', String? userId = kv1TestUserId}) => jsonEncode({
  'theme': 'dark',
  'rememberedAccountEmail': email,
  'autoSave': true,
  'userEmailHashedIdLookup.$kv1TestEmailHash': ?userId,
});

/// localStorage as a map. Records every removal so that tests can prove that nothing was changed.
class FakeKv1LocalStorage implements Kv1LocalStorage {
  FakeKv1LocalStorage([Map<String, String>? initial]) : values = {...?initial};

  final Map<String, String> values;
  final List<String> removed = [];

  @override
  List<String> keys() => values.keys.toList();

  @override
  String? read(String key) => values[key];

  @override
  void remove(String key) {
    removed.add(key);
    values.remove(key);
  }
}

class FakeKv1FilesCache implements Kv1FilesCache {
  FakeKv1FilesCache({Map<String, Uint8List>? files, this.present = true}) : files = {...?files};

  final Map<String, Uint8List> files;
  bool present;
  bool deleted = false;
  int reads = 0;

  @override
  Future<bool> exists() async => present;

  @override
  Future<Uint8List?> read(String fileId) async {
    reads++;
    return present ? files[fileId] : null;
  }

  @override
  Future<void> deleteDatabase() async {
    deleted = true;
    present = false;
    files.clear();
  }
}
