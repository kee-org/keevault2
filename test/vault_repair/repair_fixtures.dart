import 'package:kdbx/kdbx.dart';

/// The configuration older Kee Vault versions stored: no fields at all, so the Kee addon cannot fill the entry.
const brokenJson = '{"version":2,"authenticationMethods":[],"matcherConfigs":[{"matcherType":"Url"}],"fields":[]}';

/// A configuration with both default fields, as KeePassRPC writes it.
const healthyJson =
    '{"version":2,"authenticationMethods":["password"],"matcherConfigs":[{"matcherType":"Url"}],"fields":['
    '{"uuid":"AAAAAAAAAAAAAAAAAAAAAA==","valuePath":"UserName","type":"Text",'
    '"matcherConfigs":[{"matcherType":"UsernameDefaultHeuristic"}]},'
    '{"uuid":"AAAAAAAAAAAAAAAAAAAAAQ==","valuePath":"Password","type":"Password",'
    '"matcherConfigs":[{"matcherType":"PasswordDefaultHeuristic"}]}]}';

/// Creates a new in-memory vault. Credentials are not used for anything but saving.
///
/// [header] is for the app-path tests (see [aesHeader]).
KdbxFile newVault({KdbxHeader? header}) =>
    KdbxFormat(null, null).create(Credentials(ProtectedValue.fromString('test password')), 'test', header: header);

/// A KDBX 4.1 header with the AES key derivation. Reading and saving it needs no native Argon2, which the test host does
/// not have, so the app's own read path can be run on it.
KdbxHeader aesHeader() => KdbxHeader.createV4_1()
  ..writeKdfParameters(
    VarDictionary([
      KdfField.uuid.item(KeyEncrypterKdf.kdfUuidForType(KdfType.Aes).toBytes()),
      KdfField.salt.item(ByteUtils.randomBytes(32)),
      KdfField.rounds.item(100),
    ]),
  );

/// Adds an entry to [file]'s root group. Null [json] means no `KPRPC JSON` custom data at all.
KdbxEntry addEntry(KdbxFile file, {String? json, String? userName, String? password, String title = 'Test entry'}) {
  final root = file.body.rootGroup;
  final entry = KdbxEntry.create(file, root)..setString(KdbxKeyCommon.TITLE, PlainValue(title));
  if (userName != null) entry.setString(KdbxKeyCommon.USER_NAME, PlainValue(userName));
  if (password != null) entry.setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString(password));
  if (json != null) entry.setCustomData('KPRPC JSON', json);
  root.addEntry(entry);
  return entry;
}
