import 'dart:typed_data';

import 'package:argon2_ffi_base/argon2_ffi_base.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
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
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/generated_password_backups.dart';
import 'package:keevault/kdf/argon2_factory.dart';
import 'package:keevault/kee_clipboard.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/locked_vault_file.dart';
import 'package:keevault/remote_vault_repository.dart';
import 'package:keevault/storage/vault_storage.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/vault_file.dart';
import 'package:keevault/widgets/password_generator.dart';
import 'package:matomo_tracker/matomo_tracker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Backups of passwords from the app's own password generator: VaultCubit.backupGeneratedPassword (with a real cubit,
// built as in test/vault_cubit_vault_settings_test.dart) and the generator screen, which backs up a copied password
// but not one applied to an entry. Run with: flutter test test/generated_password_backup_flow_test.dart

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

/// A fast stand-in for Argon2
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

/// Records what the generator screen asks the cubit to back up, without a vault
class _RecordingVaultCubit extends _TestVaultCubit {
  _RecordingVaultCubit(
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

  final backups = <String>[];
  Object? failWith;

  @override
  Future<bool> backupGeneratedPassword(String password, {Duration busyTimeout = const Duration(seconds: 120)}) async {
    backups.add(password);
    final failure = failWith;
    if (failure != null) throw failure;
    return true;
  }
}

class _FakeClipboard implements ClipboardBackend {
  final sensitive = <String>[];

  @override
  Future<void> clear() async {}
  @override
  Future<String?> readText() async => sensitive.isEmpty ? null : sensitive.last;
  @override
  Future<void> writeText(String text) async {}
  @override
  bool get expiresNatively => false;

  @override
  Future<bool?> clearIfUnchanged() async => null;

  @override
  Future<bool> writeSensitive(String text, {Duration? expireAfter}) async {
    sensitive.add(text);
    return false;
  }
}

Credentials _creds() => Credentials(ProtectedValue.fromString('pw'));

void main() {
  late _MemoryStorage storage;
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

  Future<KdbxFile?> savedFile() async {
    final stored = storage.files['local_user/current.kdbx'];
    return stored == null ? null : await format().read(stored.bytes, _creds());
  }

  List<String> backupsIn(KdbxFile f) => [
    for (final e in GeneratedPasswordBackups.findGroup(f)?.entries.values ?? const <KdbxEntry>[])
      e.getString(KdbxKeyCommon.PASSWORD)!.getText(),
  ];

  T makeCubit<T extends VaultCubit>(
    T Function(
      UserRepository,
      QuickUnlocker,
      RemoteVaultRepository,
      LocalVaultRepository,
      EntryCubit,
      bool Function(),
      GeneratorProfilesCubit,
      AccountCubit,
      AutocompleteCubit,
    )
    create,
  ) {
    final qu = QuickUnlocker();
    return create(
      _FakeUserRepo(),
      qu,
      _FakeRemoteRepo(),
      LocalVaultRepository(qu, storage: storage),
      EntryCubit(),
      () => false,
      GeneratorProfilesCubit(),
      AccountCubit(_FakeUserRepo()),
      AutocompleteCubit(),
    );
  }

  setUpAll(() async {
    argon2ForTesting = const _FakeArgon2();
    // The generator screen reports page views. Opted out so that nothing is ever sent.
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
    file = format().create(_creds(), 'backup test', header: KdbxHeader.createV4());
    file.onSaved();
  });

  group('VaultCubit.backupGeneratedPassword', () {
    late _TestVaultCubit cubit;

    setUp(() => cubit = makeCubit(_TestVaultCubit.new));
    tearDown(() async => await cubit.close());

    test('with the setting off nothing is stored or saved', () async {
      cubit.setState(VaultLoaded(vaultFor(file)));
      expect(await cubit.backupGeneratedPassword('unused'), isFalse);
      expect(backupsIn(file), isEmpty);
      expect(storage.files, isEmpty);
      expect(file.isDirty, isFalse);
    });

    test('with the setting on the backup is stored and saved, and the vault is loaded afterwards', () async {
      GeneratedPasswordBackups.setEnabled(file, true);
      cubit.setState(VaultLoaded(vaultFor(file)));
      expect(await cubit.backupGeneratedPassword('copied-pw'), isTrue);
      expect(cubit.state, isA<VaultLoaded>());
      expect(cubit.state, isNot(isA<VaultSaving>()));
      final saved = (await savedFile())!;
      expect(backupsIn(saved), ['copied-pw']);
      final entry = GeneratedPasswordBackups.findGroup(saved)!.entries.values.single;
      expect(
        entry.getString(KdbxKeyCommon.NOTES)!.getText(),
        GeneratedPasswordBackups.notesFor(GeneratedPasswordSource.generator),
      );
      expect(entry.getString(KdbxKeyCommon.URL)?.getText() ?? '', '');
    });

    test('an empty password or no open vault stores nothing', () async {
      GeneratedPasswordBackups.setEnabled(file, true);
      cubit.setState(VaultLoaded(vaultFor(file)));
      expect(await cubit.backupGeneratedPassword(''), isFalse);
      cubit.setState(const VaultLocalFileCredentialsRequired('locked', false));
      expect(await cubit.backupGeneratedPassword('pw'), isFalse);
      expect(backupsIn(file), isEmpty);
      expect(storage.files, isEmpty);
    });

    test('a busy vault is waited for', () async {
      GeneratedPasswordBackups.setEnabled(file, true);
      final vault = vaultFor(file);
      cubit.setState(VaultRefreshing(vault));
      final result = cubit.backupGeneratedPassword('waited-pw');
      await pumpEventQueue();
      expect(backupsIn(file), isEmpty, reason: 'nothing is changed while the vault is busy');
      cubit.setState(VaultLoaded(vault));
      expect(await result, isTrue);
      expect(backupsIn((await savedFile())!), ['waited-pw']);
    });

    test('a vault that is locked while it is waited for stores nothing', () async {
      GeneratedPasswordBackups.setEnabled(file, true);
      cubit.setState(VaultRefreshing(vaultFor(file)));
      final result = cubit.backupGeneratedPassword('pw');
      await pumpEventQueue();
      cubit.setState(const VaultLocalFileCredentialsRequired('locked', false));
      expect(await result, isFalse);
      expect(backupsIn(file), isEmpty);
    });

    test('a vault that stays busy gives up with VaultExternalChangeRefused', () async {
      GeneratedPasswordBackups.setEnabled(file, true);
      cubit.setState(VaultRefreshing(vaultFor(file)));
      await expectLater(
        cubit.backupGeneratedPassword('pw', busyTimeout: const Duration(milliseconds: 20)),
        throwsA(isA<VaultExternalChangeRefused>().having((e) => e.busy, 'busy', isTrue)),
      );
      expect(backupsIn(file), isEmpty);
    });

    test('a failed save is passed on and the backup stays in the open vault for the next save', () async {
      GeneratedPasswordBackups.setEnabled(file, true);
      cubit.setState(VaultLoaded(vaultFor(file)));
      storage.failWrites = true;
      await expectLater(cubit.backupGeneratedPassword('kept-pw'), throwsException);
      expect(cubit.state, isNot(isA<VaultSaving>()));
      expect(backupsIn(file), ['kept-pw']);
    });
  });

  group('the password generator screen', () {
    late _RecordingVaultCubit vaultCubit;
    late GeneratorProfilesCubit generatorCubit;
    late _FakeClipboard clipboard;
    late ClipboardBackend originalBackend;
    late int Function() originalClearDelay;

    setUp(() {
      vaultCubit = makeCubit(_RecordingVaultCubit.new);
      generatorCubit = GeneratorProfilesCubit();
      clipboard = _FakeClipboard();
      originalBackend = KeeClipboard.backend;
      KeeClipboard.backend = clipboard;
      // No clearing timer is left behind by the copy
      originalClearDelay = KeeClipboard.clearDelaySeconds;
      KeeClipboard.clearDelaySeconds = () => 0;
    });
    tearDown(() async {
      KeeClipboard.backend = originalBackend;
      KeeClipboard.clearDelaySeconds = originalClearDelay;
      await KeeClipboard.clearIfOurs();
      await vaultCubit.close();
      await generatorCubit.close();
    });

    Future<void> open(WidgetTester tester, PasswordGeneratorWidget generator) async {
      tester.view.physicalSize = const Size(600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider<VaultCubit>.value(value: vaultCubit),
            BlocProvider<GeneratorProfilesCubit>.value(value: generatorCubit),
          ],
          child: MaterialApp(
            localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
            supportedLocales: S.supportedLocales,
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => generator)),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(PasswordGeneratorWidget), findsOneWidget);
    }

    testWidgets('Copy copies the password, backs up exactly that password and closes', (tester) async {
      await open(tester, const PasswordGeneratorWidget());
      await tester.tap(find.text('COPY'));
      await tester.pumpAndSettle();
      expect(clipboard.sensitive, hasLength(1));
      expect(clipboard.sensitive.single, isNotEmpty);
      expect(vaultCubit.backups, clipboard.sensitive);
      expect(find.byType(PasswordGeneratorWidget), findsNothing);
      expect(find.text(CurrentStrings.current.generatedPasswordBackupFailed), findsNothing);
    });

    testWidgets('Apply hands the password to the entry editor and backs up nothing', (tester) async {
      String? applied;
      await open(tester, PasswordGeneratorWidget(apply: (String password) => applied = password));
      await tester.tap(find.text('APPLY'));
      await tester.pumpAndSettle();
      expect(applied, isNotNull);
      expect(vaultCubit.backups, isEmpty);
      expect(clipboard.sensitive, isEmpty);
    });

    testWidgets('a backup that fails is reported after the generator has closed', (tester) async {
      vaultCubit.failWith = const VaultExternalChangeRefused(busy: true);
      await open(tester, const PasswordGeneratorWidget());
      await tester.tap(find.text('COPY'));
      await tester.pumpAndSettle();
      expect(vaultCubit.backups, hasLength(1));
      expect(find.byType(PasswordGeneratorWidget), findsNothing);
      expect(find.text(CurrentStrings.current.generatedPasswordBackupFailed), findsOneWidget);
      // The snack bar goes away by itself
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
    });
  });
}
