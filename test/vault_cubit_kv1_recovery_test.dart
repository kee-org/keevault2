import 'dart:typed_data';
import 'dart:ui' show Locale;

import 'package:argon2_ffi_base/argon2_ffi_base.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/autocomplete_cubit.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/generator_profiles_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/kdf/argon2_factory.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/locked_vault_file.dart';
import 'package:keevault/remote_vault_repository.dart';
import 'package:keevault/storage/vault_storage.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/vault_backend/user.dart';
import 'package:keevault/vault_file.dart';
import 'package:keevault/web/kv1_recovery.dart';
import 'package:shared_preferences/shared_preferences.dart';

// VaultCubit.mergeRecoveredFile: the merge of a Kee Vault 1 file with unsynced changes into the open vault, with real
// KDBX files and the real merge, saving and upload code. Only the network is replaced.

class _MemoryStorage implements VaultStorage {
  final Map<String, StoredBytes> files = {};

  @override
  Future<StoredBytes?> read(String key) async => files[key];
  @override
  Future<DateTime?> lastModified(String key) async => files[key]?.lastModified;
  @override
  Future<DateTime> write(String key, Uint8List bytes) async {
    final modified = DateTime.now();
    files[key] = StoredBytes(Uint8List.fromList(bytes), modified);
    return modified;
  }

  @override
  Future<bool> exists(String key) async => files.containsKey(key);
  @override
  Future<void> delete(String key) async => files.remove(key);
  @override
  Future<void> copy(String fromKey, String toKey) async => files[toKey] = files[fromKey]!;
  @override
  Future<List<String>> list(String prefix) async => files.keys.where((k) => k.startsWith(prefix)).toList();
}

class _FakeUserRepo implements UserRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The network: the server's etag is always the one we last saw, and uploads are kept.
class _FakeRemoteRepo implements RemoteVaultRepository {
  final List<LockedVaultFile> uploads = [];
  String etag = 'etag-1';

  @override
  Future<String> latestEtag(User user) async => etag;

  @override
  Future<LockedVaultFile> upload(User user, LockedVaultFile vault) async {
    uploads.add(vault);
    etag = 'etag-${uploads.length + 1}';
    return LockedVaultFile(vault.kdbxBytes, DateTime.now(), vault.credentials, etag, 'version-${uploads.length + 1}');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestVaultCubit extends VaultCubit {
  _TestVaultCubit(
    super.userRepo,
    super.qu,
    super.remote,
    super.local,
    super.entry,
    super.isAutofilling,
    super.gen,
    super.account,
    super.autocomplete,
  );
  void setState(VaultState s) => emit(s);
}

/// A fast stand-in for Argon2 so that the files, which the app upgrades to KDBX 4.1 when it opens them, can be opened
/// and saved on the VM. The result depends on every argument, as the real one does.
class _FakeArgon2 extends Argon2 {
  const _FakeArgon2();

  @override
  bool get isFfi => false;
  @override
  bool get isImplemented => true;

  @override
  Uint8List argon2(Argon2Arguments args) {
    final result = Uint8List(args.length);
    for (var i = 0; i < result.length; i++) {
      result[i] = (args.key[i % args.key.length] * 31 + args.salt[i % args.salt.length] + args.iterations + i) & 0xff;
    }
    return result;
  }

  @override
  Future<Uint8List> argon2Async(Argon2Arguments args) async => argon2(args);
}

Credentials _creds(String password) => Credentials(ProtectedValue.fromString(password));

Set<String> _titles(KdbxFile file) =>
    file.body.rootGroup.getAllEntries().values.map((e) => e.getString(KdbxKeyCommon.TITLE)!.getText()).toSet();

void main() {
  late _MemoryStorage storage;
  late _FakeRemoteRepo remote;
  late EntryCubit entryCubit;
  late _TestVaultCubit cubit;
  late User user;

  // The state of the world at the cut-over: the server's copy (what KV2 has open) and, from before it, KV1's browser
  // copy of the same vault with an edit that was never uploaded.
  late Uint8List serverBytes;
  late Uint8List kv1Bytes;
  late KdbxFile current;

  KdbxFormat format() => KdbxFormat(null, const _FakeArgon2());

  Future<Uint8List> baseVaultBytes(String password) async {
    final file = format().create(_creds(password), 'merge test', header: KdbxHeader.createV4());
    file.body.rootGroup.addEntry(
      KdbxEntry.create(file, file.body.rootGroup)..setString(KdbxKeyCommon.TITLE, PlainValue('shared entry')),
    );
    return await file.save();
  }

  LocalVaultFile vaultFor(KdbxFile f, Uint8List lastServerBytes) => LocalVaultFile(
    VaultFileVersions(
      current: f,
      remoteMergeTargetLocked: LockedVaultFile(lastServerBytes, DateTime.now(), f.credentials, 'etag-1', 'version-1'),
    ),
    DateTime.now(),
    DateTime.now(),
    f.body.rootGroup.uuid.uuid,
    'etag-1',
    'version-1',
  );

  Future<void> openVault({required String serverPassword, required String kv1Password}) async {
    // Both start as the same vault, encrypted with the password it had at the time
    final base = await baseVaultBytes(kv1Password);
    // KV1's copy has an entry that never reached the server
    final kv1File = await format().read(base, _creds(kv1Password));
    kv1File.body.rootGroup.addEntry(
      KdbxEntry.create(kv1File, kv1File.body.rootGroup)..setString(KdbxKeyCommon.TITLE, PlainValue('written in KV1')),
    );
    kv1Bytes = await kv1File.save();
    // The server's copy moved on: another device added an entry (and perhaps changed the password)
    current = await format().read(base, _creds(kv1Password));
    current.body.rootGroup.addEntry(
      KdbxEntry.create(current, current.body.rootGroup)
        ..setString(KdbxKeyCommon.TITLE, PlainValue('written elsewhere')),
    );
    if (serverPassword != kv1Password) current.changeCredentials(_creds(serverPassword));
    serverBytes = await current.save();
    current = await format().read(serverBytes, _creds(serverPassword));
    current.upgrade(4, 1);
    cubit.setState(VaultLoaded(vaultFor(current, serverBytes)));
  }

  setUpAll(() => argon2ForTesting = const _FakeArgon2());
  tearDownAll(() => argon2ForTesting = null);

  setUp(() async {
    await CurrentStrings.load(const Locale('en'));
    SharedPreferences.setMockInitialValues({'user.someone@example.com.lastRemoteEtag': 'etag-1'});
    await Settings.init(cacheProvider: SharePreferenceCache());
    storage = _MemoryStorage();
    remote = _FakeRemoteRepo();
    entryCubit = EntryCubit();
    user = User()
      ..email = 'someone@example.com'
      ..idB64url = 'u1';
    cubit = _TestVaultCubit(
      _FakeUserRepo(),
      QuickUnlocker(),
      remote,
      LocalVaultRepository(QuickUnlocker(), storage: storage),
      entryCubit,
      () => false,
      GeneratorProfilesCubit(),
      AccountCubit(_FakeUserRepo()),
      AutocompleteCubit(),
    );
  });

  tearDown(() async => await cubit.close());

  test('merges the unsynced entry into the open vault, saves it locally and uploads it', () async {
    await openVault(serverPassword: 'pw', kv1Password: 'pw');
    final result = await cubit.mergeRecoveredFile(user, kv1Bytes, _creds('pw'), credentialsDiffer: false);

    expect(result, Kv1MergeResult.merged);
    expect(cubit.state, isA<VaultLoaded>());
    expect(_titles(cubit.currentVaultFile!.files.current), {'shared entry', 'written elsewhere', 'written in KV1'});

    // Stored locally
    final saved = await format().read(storage.files['u1/current.kdbx']!.bytes, _creds('pw'));
    expect(_titles(saved), {'shared entry', 'written elsewhere', 'written in KV1'});

    // And uploaded, with the vault's own password
    expect(remote.uploads, hasLength(1));
    final uploaded = await format().read(remote.uploads.single.kdbxBytes, _creds('pw'));
    expect(_titles(uploaded), {'shared entry', 'written elsewhere', 'written in KV1'});
  });

  test('a changed password: the old password merges the entry, but the vault keeps its current password', () async {
    await openVault(serverPassword: 'new password', kv1Password: 'old password');

    final wrong = await cubit.mergeRecoveredFile(user, kv1Bytes, _creds('new password'), credentialsDiffer: false);
    expect(wrong, Kv1MergeResult.wrongPassword);
    expect(remote.uploads, isEmpty);
    expect(_titles(cubit.currentVaultFile!.files.current), {'shared entry', 'written elsewhere'});

    final result = await cubit.mergeRecoveredFile(user, kv1Bytes, _creds('old password'), credentialsDiffer: true);
    expect(result, Kv1MergeResult.merged);
    expect(_titles(cubit.currentVaultFile!.files.current), {'shared entry', 'written elsewhere', 'written in KV1'});

    final uploaded = await format().read(remote.uploads.single.kdbxBytes, _creds('new password'));
    expect(_titles(uploaded), {'shared entry', 'written elsewhere', 'written in KV1'});
    await expectLater(
      format().read(remote.uploads.single.kdbxBytes, _creds('old password')),
      throwsA(isA<KdbxInvalidKeyException>()),
    );
  });

  test(
    'a file that is not a copy of this vault is refused and nothing changes (it must not replace the vault)',
    () async {
      await openVault(serverPassword: 'pw', kv1Password: 'pw');
      final other = format().create(_creds('pw'), 'a different vault', header: KdbxHeader.createV4());
      other.body.rootGroup.addEntry(
        KdbxEntry.create(other, other.body.rootGroup)..setString(KdbxKeyCommon.TITLE, PlainValue('from another vault')),
      );
      final otherBytes = await other.save();

      final result = await cubit.mergeRecoveredFile(user, otherBytes, _creds('pw'), credentialsDiffer: false);

      expect(result, Kv1MergeResult.incompatible);
      expect(_titles(cubit.currentVaultFile!.files.current), {'shared entry', 'written elsewhere'});
      expect(storage.files, isEmpty);
      expect(remote.uploads, isEmpty);
    },
  );

  test('a damaged file is incompatible, not an error', () async {
    await openVault(serverPassword: 'pw', kv1Password: 'pw');
    final result = await cubit.mergeRecoveredFile(
      user,
      Uint8List.fromList([1, 2, 3, 4]),
      _creds('pw'),
      credentialsDiffer: false,
    );
    expect(result, Kv1MergeResult.incompatible);
    expect(remote.uploads, isEmpty);
  });

  test('an old file with a newer master key than the vault is refused when opened with a different password', () async {
    await openVault(serverPassword: 'new password', kv1Password: 'old password');
    // KV1's copy claims to have changed its master key after the server's copy did
    final kv1File = await format().read(kv1Bytes, _creds('old password'));
    kv1File.changeCredentials(_creds('old password'));
    kv1File.body.meta.masterKeyChanged.set(DateTime.now().toUtc().add(const Duration(days: 1)));
    final newerKeyBytes = await kv1File.save();

    final result = await cubit.mergeRecoveredFile(user, newerKeyBytes, _creds('old password'), credentialsDiffer: true);
    expect(result, Kv1MergeResult.incompatible);
    expect(remote.uploads, isEmpty);
    expect(_titles(cubit.currentVaultFile!.files.current), {'shared entry', 'written elsewhere'});
  });

  test('busy while the vault has unsaved changes, is locked, or is being refreshed', () async {
    await openVault(serverPassword: 'pw', kv1Password: 'pw');
    current.body.rootGroup.entries.values.first.setString(KdbxKeyCommon.TITLE, PlainValue('unsaved'));
    expect(cubit.canAcceptRecoveredFile, isFalse);
    expect(await cubit.mergeRecoveredFile(user, kv1Bytes, _creds('pw'), credentialsDiffer: false), Kv1MergeResult.busy);

    cubit.setState(const VaultLocalFileCredentialsRequired('locked', false));
    expect(cubit.canAcceptRecoveredFile, isFalse);
    expect(await cubit.mergeRecoveredFile(user, kv1Bytes, _creds('pw'), credentialsDiffer: false), Kv1MergeResult.busy);

    cubit.setState(
      VaultRefreshing(cubit.state is VaultLoaded ? (cubit.state as VaultLoaded).vault : vaultFor(current, serverBytes)),
    );
    expect(cubit.canAcceptRecoveredFile, isFalse);
    expect(remote.uploads, isEmpty);
    expect(storage.files, isEmpty);
  });

  test('merging the same file twice changes nothing more', () async {
    await openVault(serverPassword: 'pw', kv1Password: 'pw');
    await cubit.mergeRecoveredFile(user, kv1Bytes, _creds('pw'), credentialsDiffer: false);
    final again = await cubit.mergeRecoveredFile(user, kv1Bytes, _creds('pw'), credentialsDiffer: false);
    expect(again, Kv1MergeResult.merged);
    expect(_titles(cubit.currentVaultFile!.files.current), {'shared entry', 'written elsewhere', 'written in KV1'});
    expect(cubit.currentVaultFile!.files.current.body.rootGroup.getAllEntries(), hasLength(3));
  });
}
