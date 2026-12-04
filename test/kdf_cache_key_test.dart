import 'package:argon2_ffi_base/argon2_ffi_base.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/extension_methods.dart';
import 'package:keevault/kdf_cache.dart';

// The cache key is what quick unlock stores derived keys under, so Argon2d must keep the key it had before Argon2id
// support (type 0), and an Argon2id file must get its own key (type 2).

final _credentials = Credentials(ProtectedValue.fromString('test'));

/// The key the cache must use for [file], built from the header's own parameters with the type given
Future<String> _expectedKey(KdbxFile file, int type) {
  final params = file.header.readKdfParameters;
  return KeeVaultKdfCache().argon2ArgumentsKey(
    Argon2Arguments(
      file.credentials.getHash(),
      KdfField.salt.read(params)!,
      KdfField.memory.read(params)! ~/ 1024,
      KdfField.iterations.read(params)!,
      32,
      KdfField.parallelism.read(params)!,
      type,
      KdfField.version.read(params)!,
    ),
  );
}

void main() {
  test('an Argon2id file is keyed with type 2', () async {
    final file = KdbxFormat().create(_credentials, 'test', header: KdbxHeader.createV4Argon2id());
    expect(KeyEncrypterKdf.kdfTypeFor(file.header.readKdfParameters), KdfType.Argon2id);

    final key = await file.kdfCacheKey;
    expect(key, await _expectedKey(file, 2));
    expect(key, isNot(await _expectedKey(file, 0)));
  });

  test('a default Argon2d file keeps the type 0 key', () async {
    final file = KdbxFormat().create(_credentials, 'test');
    expect(KeyEncrypterKdf.kdfTypeFor(file.header.readKdfParameters), KdfType.Argon2d);

    final key = await file.kdfCacheKey;
    expect(key, await _expectedKey(file, 0));
    expect(key, isNot(await _expectedKey(file, 2)));
  });
}
