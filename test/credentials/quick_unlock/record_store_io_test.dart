import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/credentials/quick_unlock/record_store_io.dart';

void main() {
  late Directory dir;
  late FileQuickUnlockRecordStore store;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('quick_unlock_store_test');
    store = FileQuickUnlockRecordStore(directory: () async => dir);
  });

  tearDown(() {
    dir.deleteSync(recursive: true);
  });

  test('load returns null when nothing is stored', () async {
    expect(await store.load(), isNull);
  });

  test('save then load returns the record', () async {
    await store.save('{"v":1}');
    expect(await store.load(), '{"v":1}');
  });

  test('saving twice keeps the latest and leaves no temporary file', () async {
    await store.save('first');
    await store.save('second');
    expect(await store.load(), 'second');
    expect(File('${dir.path}/quick_unlock_v1.json.tmp').existsSync(), isFalse);
    expect(File('${dir.path}/quick_unlock_v1.json').existsSync(), isTrue);
  });

  test('only the user can read the record and a directory we create', () async {
    final parent = Directory('${dir.path}/new');
    store = FileQuickUnlockRecordStore(directory: () async => parent);
    // A leftover from a crash must not pass its permissions on.
    await store.save('first');
    File('${parent.path}/quick_unlock_v1.json.tmp').writeAsStringSync('left over');
    await store.save('second');
    expect(await store.load(), 'second');
    expect(File('${parent.path}/quick_unlock_v1.json').statSync().modeString(), 'rw-------');
    expect(parent.statSync().modeString(), 'rwx------');
  }, skip: Platform.isLinux ? false : 'Linux only');

  test('delete removes the record, and deleting again is not an error', () async {
    await store.save('record');
    await store.delete();
    expect(await store.load(), isNull);
    await store.delete();
    expect(await store.load(), isNull);
  });
}
