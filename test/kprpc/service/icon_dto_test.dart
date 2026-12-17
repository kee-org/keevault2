import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart' as k;
import 'package:keevault/kprpc/service/kdbx_to_dto.dart';
import 'package:keevault/kprpc/service/vault_port.dart';

/// With icon references, the Kee extension can only show a `refId` that names a custom icon in the database. Anything
/// else in an entry's or group's `CustomIconUUID` must be sent as the standard icon's index, as KeePassRPC does.
void main() {
  late k.KdbxFile file;
  late k.KdbxEntry entry;
  late k.KdbxGroup group;
  late KprpcVaultMapper mapper;
  const options = KprpcDtoOptions(iconReferences: true, entryClientMatchers: false, iconSet1: true);

  setUp(() {
    file = k.KdbxFormat().create(k.Credentials(k.ProtectedValue.fromString('test')), 'test');
    group = file.createGroup(parent: file.body.rootGroup, name: 'group');
    group.icon.set(k.KdbxIcon.Money);
    entry = k.KdbxEntry.create(file, group);
    group.addEntry(entry);
    entry.icon.set(k.KdbxIcon.Money);
    entry.setString(k.KdbxKeyCommon.URL, k.PlainValue('https://bank.example/login'));
    mapper = KprpcVaultMapper(
      file: file,
      identity: const KprpcDatabaseIdentity(fileName: 'keevault:test', name: 'test'),
      standardIconsBase64: const [],
      iconCache: KprpcIconCache(),
      uuidGenerator: () => 'uuid',
      onEntryProblem: (entry, problem) {},
    );
  });

  void expectIcons(Map<String, dynamic> expected) {
    expect(mapper.lightEntry(entry, options: options).icon?.toJson(), expected);
    final full = mapper.fullEntry(entry, matchAccuracy: 0, options: options, abortIfHidden: false);
    expect(full?.icon?.toJson(), expected);
    expect(full?.parent?.icon?.toJson(), expected);
  }

  const standard = {'index': '66'};

  test('never had a custom icon', () => expectIcons(standard));

  test('has a custom icon', () {
    final icon = k.KdbxCustomIcon(uuid: k.KdbxUuid.random(), data: Uint8List.fromList([1, 2, 3]));
    entry.customIcon = icon;
    group.customIcon = icon;
    final hex = icon.uuid.toBytes().map((b) => b.toRadixString(16).padLeft(2, '0')).join().toUpperCase();
    expectIcons({'refId': hex});
  });

  test('had a custom icon and was changed to a standard icon', () {
    final icon = k.KdbxCustomIcon(uuid: k.KdbxUuid.random(), data: Uint8List.fromList([1, 2, 3]));
    entry.customIcon = icon;
    group.customIcon = icon;
    entry.customIcon = null;
    group.customIcon = null;
    expectIcons(standard);
  });

  for (final (name, uuid) in [
    ('an empty UUID', const k.KdbxUuid('')),
    ('the nil UUID', k.KdbxUuid.NIL),
    ('the UUID of an icon that is not in the database', k.KdbxUuid.random()),
  ]) {
    test(name, () {
      entry.customIconUuid.set(uuid);
      group.customIconUuid.set(uuid);
      expectIcons(standard);
    });
  }
}
