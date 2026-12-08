import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart' as k;
import 'package:keevault/kprpc/service/kdbx_to_dto.dart';
import 'package:keevault/kprpc/service/vault_port.dart';
import 'package:keevault/vault_repair/vault_repairs.dart';

import 'repair_fixtures.dart';

/// What the Kee addon gets for an entry (KeePassRPC's light entry) after a repair. Before the repair the username
/// field is missing from the configuration, so the addon has no username to fill.
KprpcVaultMapper _mapper(k.KdbxFile file) {
  var counter = 0;
  return KprpcVaultMapper(
    file: file,
    identity: const KprpcDatabaseIdentity(fileName: 'keevault:test', name: 'test'),
    standardIconsBase64: const [],
    iconCache: KprpcIconCache(),
    uuidGenerator: () => 'uuid-${counter++}',
    onEntryProblem: (entry, problem) {},
  );
}

void main() {
  test('after repair the light entry carries the username the addon fills with', () async {
    final file = newVault();
    final entry = addEntry(file, json: brokenJson, userName: 'alice', password: 'secret');
    const options = KprpcDtoOptions(iconReferences: true, entryClientMatchers: false, iconSet1: true);

    // The mapper caches each entry's configuration, so it is made after the repair, as it is after a vault is read.
    expect(_mapper(file).lightEntry(entry, options: options).usernameValue, '');

    (await VaultRepairs.run(file));

    final light = _mapper(file).lightEntry(entry, options: options);
    expect(light.usernameValue, 'alice');
    expect(light.usernameName, 'username');
  });
}
