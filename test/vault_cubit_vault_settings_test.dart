import 'dart:typed_data';
import 'dart:ui' show Locale;

import 'package:argon2_ffi_base/argon2_ffi_base.dart';
import 'package:clock/clock.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/argon2_params.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/autocomplete_cubit.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/generator_profiles_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/extension_methods.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/kdf/argon2_factory.dart';
import 'package:keevault/kdf_cache.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/locked_vault_file.dart';
import 'package:keevault/password_mismatch_recovery_situation.dart';
import 'package:keevault/remote_vault_repository.dart';
import 'package:keevault/storage/vault_storage.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/vault_file.dart';
import 'package:keevault/vault_settings/vault_settings.dart';
import 'package:matomo_tracker/matomo_tracker.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

// VaultCubit.applyVaultSettings: what the vault settings screen's Save does. The cubit is built as in
// test/vault_cubit_external_change_test.dart.

class _MemoryStorage implements VaultStorage {
  final Map<String, StoredBytes> files = {};
  bool failWrites = false;

  @override
  Future<StoredBytes?> read(String key) async => files[key];
  @override
  Future<DateTime?> lastModified(String key) async => files[key]?.lastModified;
  @override
  Future<DateTime> write(String key, Uint8List bytes) async {
    if (failWrites) throw Exception('disk full');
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

/// Records what the cubit asks quick unlock to store
class _RecordingQuickUnlocker extends QuickUnlocker {
  final refreshes = <({Credentials creds, Argon2Arguments kdfArguments})>[];

  @override
  Future<bool> refreshKdfResult(Credentials creds, Argon2Arguments kdfArguments) async {
    refreshes.add((creds: creds, kdfArguments: kdfArguments));
    return true;
  }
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
    super.autocomplete, {
    super.onVaultSaved,
  });
  void setState(VaultState s) => emit(s);
}

const PasswordMismatchRecoverySituation _recovery = PasswordMismatchRecoverySituation.none;

Credentials _creds() => Credentials(ProtectedValue.fromString('pw'));

void main() {
  late _MemoryStorage storage;
  late _RecordingQuickUnlocker qu;
  late _TestVaultCubit cubit;
  late KdbxFile file;
  var savedCallbacks = 0;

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

  Future<KdbxFile> savedFile() async => await format().read(storage.files['local_user/current.kdbx']!.bytes, _creds());

  setUpAll(() async {
    argon2ForTesting = const _FakeArgon2();
    // The cubit reports which settings were saved. Opted out so that nothing is ever sent.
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
    storage = _MemoryStorage();
    qu = _RecordingQuickUnlocker();
    savedCallbacks = 0;
    file = format().create(_creds(), 'settings test', header: KdbxHeader.createV4());
    // Within the range the screen can show, so that the first apply does not also write a normalised value
    file.body.meta.historyMaxSize.set(1024 * 1024);
    cubit = _TestVaultCubit(
      _FakeUserRepo(),
      qu,
      _FakeRemoteRepo(),
      LocalVaultRepository(qu, storage: storage),
      EntryCubit(),
      () => false,
      GeneratorProfilesCubit(),
      AccountCubit(_FakeUserRepo()),
      AutocompleteCubit(),
      onVaultSaved: () => savedCallbacks++,
    );
    file.onSaved();
  });

  tearDown(() async => await cubit.close());

  test('no vault loaded refuses without changing anything', () async {
    cubit.setState(const VaultLocalFileCredentialsRequired('locked', false));
    final next = VaultSettings.read(file).copyWith(name: 'new name');
    await expectLater(
      cubit.applyVaultSettings(next),
      throwsA(isA<VaultSettingsRefused>().having((e) => e.busy, 'busy', isFalse)),
    );
    expect(file.displayName, 'settings test');
    expect(storage.files, isEmpty);
  });

  for (final busy in <String, VaultState Function(LocalVaultFile v)>{
    'saving': (v) => VaultSaving(v, true, false),
    'uploading after a save': (v) => VaultReconcilingUpload(v, true, true),
    'refreshing': (v) => VaultRefreshing(v),
    'merging from the remote vault': (v) => VaultUpdatingLocalFromRemote(v),
    'changing the password': (v) => VaultChangingPassword(v, null),
  }.entries) {
    test('a busy vault (${busy.key}) refuses without changing or saving anything', () async {
      cubit.setState(busy.value(vaultFor(file)));
      final next = VaultSettings.read(file).copyWith(name: 'new name', recycleBinEnabled: false);
      await expectLater(
        cubit.applyVaultSettings(next),
        throwsA(isA<VaultSettingsRefused>().having((e) => e.busy, 'busy', isTrue)),
      );
      expect(file.displayName, 'settings test');
      expect(file.body.meta.recycleBinEnabled.get(), isNot(false));
      expect(file.isDirty, isFalse);
      expect(storage.files, isEmpty);
    });
  }

  test('a vault whose sync waits for the password takes the change and saves it here', () async {
    cubit.setState(VaultRefreshCredentialsRequired(vaultFor(file), 'why', false, _recovery));
    await cubit.applyVaultSettings(VaultSettings.read(file).copyWith(recycleBinEnabled: false));
    expect((await savedFile()).body.meta.recycleBinEnabled.get(), isFalse);
  });

  test('unsaved entry edits do not block it (the editor keeps its own draft)', () async {
    final entry = KdbxEntry.create(file, file.body.rootGroup)..setString(KdbxKeyCommon.TITLE, PlainValue('e'));
    file.body.rootGroup.addEntry(entry);
    expect(file.isDirty, isTrue);
    cubit.setState(VaultLoaded(vaultFor(file)));
    final changes = await cubit.applyVaultSettings(VaultSettings.read(file).copyWith(recycleBinEnabled: false));
    expect(changes.fields, {VaultSettingsField.recycleBinEnabled});
    expect((await savedFile()).body.meta.recycleBinEnabled.get(), isFalse);
  });

  test('no change: nothing is saved, no quick unlock refresh, no idle timer restart', () async {
    cubit.setState(VaultLoaded(vaultFor(file)));
    final before = cubit.state;
    final changes = await cubit.applyVaultSettings(VaultSettings.read(file));
    expect(changes.isEmpty, isTrue);
    expect(storage.files, isEmpty);
    expect(savedCallbacks, 0);
    expect(qu.refreshes, isEmpty);
    expect(identical(cubit.state, before), isTrue);
  });

  test('a change is applied, saved locally and the vault is loaded (not saving) afterwards', () async {
    cubit.setState(VaultLoaded(vaultFor(file)));
    final next = VaultSettings.read(file).copyWith(name: '  Renamed ', defaultUserName: 'me@example.com');
    final changes = await cubit.applyVaultSettings(next);

    expect(changes.fields, {VaultSettingsField.name, VaultSettingsField.defaultUserName});
    expect(cubit.state, isA<VaultLoaded>());
    expect(cubit.state, isNot(isA<VaultSaving>()));
    expect(savedCallbacks, 1);
    final saved = await savedFile();
    expect(saved.displayName, 'Renamed');
    expect(saved.body.rootGroup.name.get(), 'Renamed');
    expect(saved.body.meta.defaultUserName.get(), 'me@example.com');
    expect(file.isDirty, isFalse);
    // The state the screens listen to carries the renamed vault
    expect((cubit.state as VaultLoaded).vault.files.current.displayName, 'Renamed');
  });

  test('with the starting settings, only the fields the user edited are written', () async {
    cubit.setState(VaultLoaded(vaultFor(file)));
    final initial = VaultSettings.read(file);
    // A merge with another device changes the name while the screen is open
    file.body.meta.databaseName.set('Renamed elsewhere');
    file.body.rootGroup.name.set('Renamed elsewhere');
    final draft = initial.copyWith(recycleBinEnabled: false);

    final changes = await cubit.applyVaultSettings(draft, initial: initial);

    expect(changes.fields, {VaultSettingsField.recycleBinEnabled});
    final saved = await savedFile();
    expect(saved.displayName, 'Renamed elsewhere');
    expect(saved.body.meta.recycleBinEnabled.get(), isFalse);
  });

  test('an invalid draft is refused before anything is written', () async {
    cubit.setState(VaultLoaded(vaultFor(file)));
    final next = VaultSettings.read(file).copyWith(name: ' ', recycleBinEnabled: false);
    await expectLater(cubit.applyVaultSettings(next), throwsArgumentError);
    expect(file.body.meta.recycleBinEnabled.get(), isNot(false));
    expect(storage.files, isEmpty);
  });

  test('a failed save leaves the vault loaded, passes the error on, and saving again keeps the change', () async {
    cubit.setState(VaultLoaded(vaultFor(file)));
    final next = VaultSettings.read(file).copyWith(recycleBinEnabled: false);
    storage.failWrites = true;
    await expectLater(cubit.applyVaultSettings(next), throwsA(isA<Exception>()));
    expect(cubit.state, isA<VaultLoaded>());
    expect(cubit.state, isNot(isA<VaultSaving>()));

    // The change is in memory already, so the same draft finds nothing to write but must still save it
    storage.failWrites = false;
    final changes = await cubit.applyVaultSettings(next);
    expect(changes.isEmpty, isTrue);
    expect((await savedFile()).body.meta.recycleBinEnabled.get(), isFalse);
  });

  group('key derivation (password security boost)', () {
    test('is saved with a new salt, derived into the cache, and refreshes quick unlock with that result', () async {
      cubit.setState(VaultLoaded(vaultFor(file)));
      final oldKey = await file.kdfCacheKey;
      final oldSalt = KdfField.salt.read(file.header.readKdfParameters)!;
      final next = VaultSettings.read(file).copyWith(kdf: VaultKdfSettings.preset(Argon2BoostLevel.low));

      final changes = await cubit.applyVaultSettings(next);

      expect(changes.kdfChanged, isTrue);
      final saved = await savedFile();
      final params = saved.header.readKdfParameters;
      expect(KdfField.iterations.read(params), 1);
      expect(KdfField.memory.read(params), 10 * 1024 * 1024);
      expect(KdfField.parallelism.read(params), 4);
      expect(KdfField.salt.read(params), isNot(oldSalt));

      // Save derived the key for the new parameters and cached it under the key that quick unlock stores
      final newKey = await file.kdfCacheKey;
      expect(newKey, isNot(oldKey));
      expect(KeeVaultKdfCache().getItemByKey(newKey), isNotNull);
      expect(qu.refreshes, hasLength(1));
      expect(await KeeVaultKdfCache().argon2ArgumentsKey(qu.refreshes.single.kdfArguments), newKey);
      expect(qu.refreshes.single.creds.getHash(), _creds().getHash());
    });

    test('bumps MasterKeyChanged so other devices adopt it, and nothing else changes the credentials', () async {
      cubit.setState(VaultLoaded(vaultFor(file)));
      final before = file.body.meta.masterKeyChanged.get();
      final later = DateTime.utc(2030, 1, 2, 3, 4, 5);
      await withClock(
        Clock.fixed(later),
        () => cubit.applyVaultSettings(
          VaultSettings.read(file).copyWith(kdf: VaultKdfSettings.preset(Argon2BoostLevel.veryLow)),
        ),
      );
      final saved = await savedFile();
      expect(before, isNot(later));
      expect(saved.body.meta.masterKeyChanged.get(), later);
      expect(saved.credentials.getHash(), _creds().getHash());
    });

    test('quick unlock is also refreshed after a save of other settings, which is a no-op for it', () async {
      cubit.setState(VaultLoaded(vaultFor(file)));
      await cubit.applyVaultSettings(VaultSettings.read(file).copyWith(recycleBinEnabled: false));
      expect(qu.refreshes, hasLength(1));
      expect(await KeeVaultKdfCache().argon2ArgumentsKey(qu.refreshes.single.kdfArguments), await file.kdfCacheKey);
    });
  });
}
