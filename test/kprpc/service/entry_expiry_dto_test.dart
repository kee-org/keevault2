import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart' as k;
import 'package:keevault/kprpc/service/kdbx_to_dto.dart';
import 'package:keevault/kprpc/service/vault_port.dart';

/// An entry's expiry reaches the Kee extension as KeePassRPC writes it: `yyyy-MM-ddTHH:mm:ssZ` in UTC, and nothing at
/// all when the entry does not expire (`EntryExpiry.ToDtoValue`).
void main() {
  final file = k.KdbxFormat().create(k.Credentials(k.ProtectedValue.fromString('test')), 'test');
  var counter = 0;
  final mapper = KprpcVaultMapper(
    file: file,
    identity: const KprpcDatabaseIdentity(fileName: 'keevault:test', name: 'test'),
    standardIconsBase64: const [],
    iconCache: KprpcIconCache(),
    uuidGenerator: () => 'uuid-${counter++}',
    onEntryProblem: (entry, problem) {},
  );
  const options = KprpcDtoOptions(iconReferences: true, entryClientMatchers: false, iconSet1: true);

  k.KdbxEntry entryWith({required bool expires, DateTime? expiryTime}) {
    final entry = k.KdbxEntry.create(file, file.body.rootGroup);
    entry.setString(k.KdbxKeyCommon.URL, k.PlainValue('https://bank.example/login'));
    entry.times.expires.set(expires);
    if (expiryTime != null) entry.times.expiryTime.set(expiryTime);
    return entry;
  }

  test('an entry that does not expire has no expiry on the wire, even if an expiry instant is stored', () {
    final entry = entryWith(expires: false, expiryTime: DateTime.utc(2030, 1, 2, 3, 4, 5));
    expect(mapper.lightEntry(entry, options: options).expiryTime, isNull);
    expect(mapper.fullEntry(entry, matchAccuracy: 0, options: options, abortIfHidden: false)?.expiryTime, isNull);
  });

  test('an expiring entry sends its stored instant in UTC, to the second', () {
    final entry = entryWith(expires: true, expiryTime: DateTime.utc(2030, 1, 2, 3, 4, 5));
    expect(mapper.lightEntry(entry, options: options).expiryTime, '2030-01-02T03:04:05Z');
    expect(
      mapper.fullEntry(entry, matchAccuracy: 0, options: options, abortIfHidden: false)?.expiryTime,
      '2030-01-02T03:04:05Z',
    );
  });
}
