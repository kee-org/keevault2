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
import 'package:keevault/vault_file.dart';
import 'package:keevault/model/password_generator_profile.dart';
import 'package:keevault/vault_settings/vault_generator_presets.dart';
import 'package:matomo_tracker/matomo_tracker.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The password generator presets and the vault: edits reach the open vault and are saved with it, and the device's copy
// follows the vault whenever it is loaded. The cubit is built as in test/vault_cubit_vault_settings_test.dart.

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

Credentials _creds() => Credentials(ProtectedValue.fromString('pw'));

void main() {
  late _MemoryStorage storage;
  late _TestVaultCubit cubit;
  late GeneratorProfilesCubit generator;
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

  Future<KdbxFile> savedFile() async => await format().read(storage.files['local_user/current.kdbx']!.bytes, _creds());

  PasswordGeneratorProfileSettings cached() => PasswordGeneratorProfileSettings.fromStorage();
  int pendingEdit() => Settings.getValue<int>(GeneratorProfilesCubit.localEditKey) ?? 0;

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
    storage = _MemoryStorage();
    file = format().create(_creds(), 'presets test', header: KdbxHeader.createV4());
    file.body.meta.historyMaxSize.set(1024 * 1024);
    generator = GeneratorProfilesCubit();
    cubit = _TestVaultCubit(
      _FakeUserRepo(),
      QuickUnlocker(),
      _FakeRemoteRepo(),
      LocalVaultRepository(QuickUnlocker(), storage: storage),
      EntryCubit(),
      () => false,
      generator,
      AccountCubit(_FakeUserRepo()),
      AutocompleteCubit(),
    );
    generator.vaultWriter = cubit.storeGeneratorPresets;
    file.onSaved();
  });

  tearDown(() async => await cubit.close());

  test('an edit with a vault loaded is stored in both places of the vault and saved with it', () async {
    cubit.setState(VaultLoaded(vaultFor(file)));
    await generator.changeDefaultProfile('Med');

    final saved = await savedFile();
    expect(VaultGeneratorPresets.setting.read(saved)?.defaultProfileName, 'Med');
    expect(saved.body.meta.keeVaultSettings.vault?['prefs']['generatorPresets']['default'], 'Med');
    expect(VaultGeneratorPresets.effective(saved)?.settings.defaultProfileName, 'Med');
    expect(cubit.state, isA<VaultLoaded>());
    expect(cubit.state, isNot(isA<VaultSaving>()));
    // The device's copy is a cache of it, and nothing is waiting to be stored
    expect(cached().defaultProfileName, 'Med');
    expect(pendingEdit(), 0);
  });

  test('a second edit of something else is stored too, in order', () async {
    cubit.setState(VaultLoaded(vaultFor(file)));
    await generator.changeDefaultProfile('Med');
    await generator.setEnabledProfile('Hex', false);
    final saved = await savedFile();
    expect(VaultGeneratorPresets.effective(saved)?.settings.defaultProfileName, 'Med');
    expect(VaultGeneratorPresets.effective(saved)?.settings.disabled, ['Hex']);
  });

  test('an edit with no vault open stays on the device and is stored in the next vault that is opened', () async {
    cubit.setState(const VaultLocalFileCredentialsRequired('locked', false));
    await generator.changeDefaultProfile('Med');
    expect(storage.files, isEmpty);
    expect(cached().defaultProfileName, 'Med');
    expect(pendingEdit(), greaterThan(0));

    // A vault whose presets are older than the edit
    await cubit.emitVaultLoaded(vaultFor(file), null, safe: false);
    expect(VaultGeneratorPresets.effective(file)?.settings.defaultProfileName, 'Med');
    expect(pendingEdit(), greaterThan(0), reason: 'kept until the vault is known to hold it');

    await cubit.save(null);
    expect((await savedFile()).body.meta.customData.containsKey(VaultGeneratorPresets.key), isTrue);
    await cubit.emitVaultLoaded(vaultFor(await savedFile()), null, safe: false);
    expect(pendingEdit(), 0);
    expect(cached().defaultProfileName, 'Med');
  });

  test('presets that the device has and the vault has not are stored in it once, on opening', () async {
    await Settings.setValue('generatorPresets', PasswordGeneratorProfileSettings([], ['Hex'], 'High').toJson());
    await cubit.emitVaultLoaded(vaultFor(file), null, safe: false);
    expect(VaultGeneratorPresets.effective(file)?.settings.disabled, ['Hex']);
  });

  test('a device with the default presets does not write them into a vault', () async {
    await cubit.emitVaultLoaded(vaultFor(file), null, safe: false);
    expect(VaultGeneratorPresets.effective(file), isNull);
    expect(file.body.meta.customData.containsKey(VaultGeneratorPresets.key), isFalse);
  });

  test(
    'the vault wins over the device\'s copy when it is opened, and after each later load of changed content',
    () async {
      await Settings.setValue('generatorPresets', PasswordGeneratorProfileSettings([], ['Hex'], 'High').toJson());
      VaultGeneratorPresets.write(file, PasswordGeneratorProfileSettings([], ['Pin4'], 'Med'));
      file.onSaved();
      await cubit.emitVaultLoaded(vaultFor(file), null, safe: false);
      var state = generator.state as GeneratorProfilesEnabled;
      expect(state.profileSettings.disabled, ['Pin4']);
      expect(state.profileSettings.defaultProfileName, 'Med');
      expect(cached().disabled, ['Pin4']);

      // The vault is merged with a change that another device made, and loaded again
      final merged = format().create(_creds(), 'presets test', header: KdbxHeader.createV4());
      VaultGeneratorPresets.write(merged, PasswordGeneratorProfileSettings([], ['Mac'], 'VeryHigh'));
      merged.onSaved();
      await cubit.emitVaultLoaded(vaultFor(merged), null, safe: false);
      state = generator.state as GeneratorProfilesEnabled;
      expect(state.profileSettings.disabled, ['Mac']);
      expect(cached().defaultProfileName, 'VeryHigh');
    },
  );

  test('a default that the vault has disabled is repaired when it is adopted', () async {
    VaultGeneratorPresets.write(file, PasswordGeneratorProfileSettings([], ['High'], 'High'));
    file.onSaved();
    await cubit.emitVaultLoaded(vaultFor(file), null, safe: false);
    expect(cached().defaultProfileName, isNot('High'));
  });

  test('saving the vault does not write the device\'s presets into it', () async {
    await Settings.setValue('generatorPresets', PasswordGeneratorProfileSettings([], ['Hex'], 'High').toJson());
    cubit.setState(VaultLoaded(vaultFor(file)));
    await cubit.save(null);
    final saved = await savedFile();
    expect(saved.body.meta.customData.containsKey(VaultGeneratorPresets.key), isFalse);
    expect(saved.body.meta.customData.containsKey('KeeVault.Config'), isFalse);
  });
}
