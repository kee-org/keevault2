import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Locale;

import 'package:argon2_ffi_base/argon2_ffi_base.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/autocomplete_cubit.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/generator_profiles_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/device_approval/device_approval_payload.dart';
import 'package:keevault/extension_methods.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/kdbx_format_factory.dart';
import 'package:keevault/kdf/argon2_factory.dart';
import 'package:keevault/kdf_cache.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/locked_vault_file.dart';
import 'package:keevault/remote_vault_repository.dart';
import 'package:keevault/storage/vault_storage.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/vault_backend/user.dart';
import 'package:keevault/vault_file.dart';
import 'package:matomo_tracker/matomo_tracker.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The approver's payload and the requester's open with approved credentials, against a real KDBX file in memory. The
// fast Argon2 stand-in is the one test/vault_cubit_vault_settings_test.dart uses.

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

class _FakeRemoteRepo implements RemoteVaultRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A fast stand-in for Argon2. The result depends on every argument, as the real one does.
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

Credentials _creds() => Credentials(ProtectedValue.fromString('correct horse'));

User _user() => User()
  ..id = 'user-1'
  ..idB64url = 'user-1'
  ..emailHashed = 'email-hash-1'
  ..email = 'person@example.test'
  ..passKey = 'pass-key-1';

const _storageKey = 'user-1/current.kdbx';

void main() {
  late _MemoryStorage storage;
  late _TestVaultCubit cubit;
  late KdbxFile file;

  KdbxFormat format() => KdbxFormat(null, const _FakeArgon2());

  LocalVaultFile vaultFor(KdbxFile f) => LocalVaultFile(
    VaultFileVersions(
      current: f,
      remoteMergeTargetLocked: LockedVaultFile(Uint8List(0), DateTime.now(), f.credentials, null, null),
    ),
    DateTime.now(),
    DateTime.now(),
    f.body.rootGroup.uuid.uuid,
    null,
    null,
  );

  setUpAll(() async {
    argon2ForTesting = const _FakeArgon2();
    SharedPreferences.setMockInitialValues({});
    await MatomoTracker.instance.initialize(
      siteId: '1',
      url: 'https://matomo.invalid/js/',
      optOut: true,
      pingInterval: null,
      userAgent: 'test',
      packageInfo: PackageInfo(appName: 'test', packageName: 'test', version: '1', buildNumber: '1'),
    );
  });
  tearDownAll(() => argon2ForTesting = null);

  setUp(() async {
    await CurrentStrings.load(const Locale('en'));
    SharedPreferences.setMockInitialValues({});
    await Settings.init(cacheProvider: SharePreferenceCache());
    KeeVaultKdfCache().clear();
    storage = _MemoryStorage();
    file = format().create(_creds(), 'approval test', header: KdbxHeader.createV4());
    cubit = _TestVaultCubit(
      _FakeUserRepo(),
      QuickUnlocker(),
      _FakeRemoteRepo(),
      LocalVaultRepository(QuickUnlocker(), storage: storage),
      EntryCubit(),
      () => false,
      GeneratorProfilesCubit(),
      AccountCubit(_FakeUserRepo()),
      AutocompleteCubit(),
    );
  });

  tearDown(() async {
    KeeVaultKdfCache().clear();
    await cubit.close();
  });

  /// The approver side: the open vault's key derivation result is cached, as a successful open leaves it.
  Future<DeviceApprovalPayload?> approverPayload(User user) async {
    cubit.setState(VaultLoaded(vaultFor(file)));
    // Reading the file with the app's KdbxFormat puts its real key derivation result in the cache, as an open does.
    await createKdbxFormat().read(await file.save(), file.credentials);
    return cubit.deviceApprovalPayload(user);
  }

  group('deviceApprovalPayload (approver side)', () {
    test('is null when no vault is open', () async {
      expect(await cubit.deviceApprovalPayload(_user()), isNull);
    });

    test('is null when the account has no pass key', () async {
      cubit.setState(VaultLoaded(vaultFor(file)));
      final user = _user()..passKey = null;
      expect(await cubit.deviceApprovalPayload(user), isNull);
    });

    test('is null when the account has no id', () async {
      cubit.setState(VaultLoaded(vaultFor(file)));
      final user = _user()..id = null;
      expect(await cubit.deviceApprovalPayload(user), isNull);
    });

    test('is null when the key derivation result is not in the cache', () async {
      cubit.setState(VaultLoaded(vaultFor(file)));
      expect(await cubit.deviceApprovalPayload(_user()), isNull);
    });

    test('carries the open credentials, the cache entry and the pass key, and never shows them in toString', () async {
      final payload = await approverPayload(_user());
      expect(payload, isNotNull);
      expect(payload!.userId, 'user-1');
      expect(payload.emailHashed, 'email-hash-1');
      expect(payload.kdbxBase64Hash, base64.encode(file.credentials.getHash()));
      expect(payload.kdbxKdfCacheKey, await file.kdfCacheKey);
      expect(payload.kdbxKdfResultBase64, base64.encode(KeeVaultKdfCache().getItemByKey(payload.kdbxKdfCacheKey)!));
      expect(payload.userPassKey, 'pass-key-1');
      expect(payload.toString(), isNot(contains('pass-key-1')));
    });
  });

  group('openLocalWithApprovedCredentials (requester side)', () {
    test('opens the vault with the approved credentials', () async {
      storage.files[_storageKey] = StoredBytes(await file.save(), DateTime.now());
      final payload = (await approverPayload(_user()))!;
      KeeVaultKdfCache().clear();

      final user = _user()..passKey = null;
      final opened = await cubit.openLocalWithApprovedCredentials(user, payload);

      expect(opened, isTrue);
      expect(cubit.state, isA<VaultLoaded>());
      expect(user.passKey, 'pass-key-1');
    });

    test('wrong credentials end in VaultLocalFileCredentialsRequired, flagged as a failed attempt', () async {
      storage.files[_storageKey] = StoredBytes(await file.save(), DateTime.now());
      final payload = DeviceApprovalPayload(
        userId: 'user-1',
        emailHashed: 'email-hash-1',
        kdbxBase64Hash: base64.encode(List.filled(32, 3)),
        kdbxKdfCacheKey: 'not-the-real-key',
        kdbxKdfResultBase64: base64.encode(List.filled(32, 3)),
        userPassKey: 'pass-key-1',
      );

      final opened = await cubit.openLocalWithApprovedCredentials(_user(), payload);

      expect(opened, isFalse);
      final state = cubit.state;
      expect(state, isA<VaultLocalFileCredentialsRequired>());
      expect((state as VaultLocalFileCredentialsRequired).causedByInteraction, isTrue);
    });

    test('credentials that are not base64 open nothing and leave the state alone', () async {
      cubit.setState(const VaultLocalFileCredentialsRequired('locked', false));
      final payload = DeviceApprovalPayload(
        userId: 'user-1',
        emailHashed: 'email-hash-1',
        kdbxBase64Hash: '!!not base64!!',
        kdbxKdfCacheKey: 'key',
        kdbxKdfResultBase64: base64.encode(List.filled(32, 3)),
        userPassKey: 'pass-key-1',
      );

      expect(await cubit.openLocalWithApprovedCredentials(_user(), payload), isFalse);
      expect(cubit.state, isA<VaultLocalFileCredentialsRequired>());
    });
  });
}
