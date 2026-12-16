import 'dart:typed_data';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/autocomplete_cubit.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/generator_profiles_cubit.dart';
import 'package:keevault/cubit/kv1_recovery_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/files/file_exporter.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/locked_vault_file.dart';
import 'package:keevault/remote_vault_repository.dart';
import 'package:keevault/storage/vault_storage.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/vault_backend/user.dart';
import 'package:keevault/vault_file.dart';
import 'package:keevault/web/kv1_cleanup.dart';
import 'package:keevault/web/kv1_data.dart';
import 'package:keevault/web/kv1_recovery.dart';
import 'package:keevault/widgets/kv1_recovery.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'kv1_test_support.dart';

class _FakeUserRepo implements UserRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRemoteRepo implements RemoteVaultRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoStorage implements VaultStorage {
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

class _TestAccountCubit extends AccountCubit {
  _TestAccountCubit() : super(_FakeUserRepo());
  void setState(AccountState s) => emit(s);
}

class _FakeVault implements Kv1RecoveryVault {
  final credentials = Credentials(ProtectedValue.fromString('current'));
  final List<Kv1MergeResult> results = [];
  final List<bool> differ = [];
  bool ready = true;

  @override
  Credentials? get currentCredentials => credentials;

  @override
  bool get canAcceptRecoveredFile => ready;

  @override
  Future<Kv1MergeResult> mergeRecoveredFile(
    User user,
    Uint8List bytes,
    Credentials credentials, {
    required bool credentialsDiffer,
  }) async {
    differ.add(credentialsDiffer);
    return results.removeAt(0);
  }
}

class _FakeExporter implements FileExporter {
  final List<String> saved = [];

  @override
  bool get isDownload => true;

  @override
  Future<String?> saveFile({
    required String fileName,
    required Uint8List data,
    String mimeType = 'application/octet-stream',
  }) async {
    saved.add(fileName);
    return fileName;
  }
}

void main() {
  final original = PlatformCapabilities.current;
  late _FakeVault fakeVault;
  late _FakeExporter exporter;
  late Kv1RecoveryCubit recovery;
  late _TestVaultCubit vaultCubit;
  late _TestAccountCubit accountCubit;
  late User user;

  setUp(() async {
    await CurrentStrings.load(const Locale('en'));
    SharedPreferences.setMockInitialValues({});
    await Settings.init(cacheProvider: SharePreferenceCache());
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isWeb: true);
    fakeVault = _FakeVault();
    exporter = _FakeExporter();
    final storage = FakeKv1LocalStorage({kv1FileInfoStorageKey(kv1TestUserId): kv1FileInfoJson()});
    final data = Kv1Data(
      localStorage: storage,
      filesCache: FakeKv1FilesCache(
        files: {
          kv1TestFileId: Uint8List.fromList([1, 2, 3]),
        },
      ),
    );
    final records = Kv1RecoveryRecords(Kv1MemoryRecordStore());
    recovery = Kv1RecoveryCubit(
      vault: fakeVault,
      data: data,
      records: records,
      cleanup: Kv1LegacyCleanup(data: data, records: records),
      enabled: true,
      exporter: exporter,
    );
    accountCubit = _TestAccountCubit();
    vaultCubit = _TestVaultCubit(
      _FakeUserRepo(),
      QuickUnlocker(),
      _FakeRemoteRepo(),
      LocalVaultRepository(QuickUnlocker(), storage: _NoStorage()),
      EntryCubit(),
      () => false,
      GeneratorProfilesCubit(),
      accountCubit,
      AutocompleteCubit(),
    );
    user = User()
      ..id = kv1TestUserId
      ..emailHashed = kv1TestEmailHash;
  });

  tearDown(() async {
    PlatformCapabilities.current = original;
    await recovery.close();
    await vaultCubit.close();
    await accountCubit.close();
  });

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<VaultCubit>.value(value: vaultCubit),
          BlocProvider<AccountCubit>.value(value: accountCubit),
          BlocProvider<Kv1RecoveryCubit>.value(value: recovery),
        ],
        child: MaterialApp(
          localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: S.supportedLocales,
          home: const Kv1RecoveryListener(
            child: Scaffold(body: Column(children: [Kv1RecoveryBanner()])),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('nothing is shown when there is nothing to recover', (tester) async {
    await pump(tester);
    expect(find.byType(MaterialBanner), findsNothing);
  });

  testWidgets('asks for the old password, tries it, and tells the user when the changes were recovered', (
    tester,
  ) async {
    await pump(tester);
    fakeVault.results.add(Kv1MergeResult.wrongPassword);
    await tester.runAsync(() => recovery.check(user));
    await tester.pump();
    expect(find.text(CurrentStrings.current.kv1RecoveryPasswordRequired), findsOneWidget);

    await tester.tap(find.text(CurrentStrings.current.kv1RecoveryEnterOldPassword));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'the old one');
    fakeVault.results.add(Kv1MergeResult.merged);
    await tester.tap(find.text(CurrentStrings.current.kv1RecoveryRecover));
    await tester.pumpAndSettle();

    expect(fakeVault.differ, [false, true]);
    expect(find.byType(MaterialBanner), findsNothing);
    expect(find.text(CurrentStrings.current.kv1RecoveredChanges), findsOneWidget);
    expect(recovery.state, isA<Kv1RecoveryIdle>());
  });

  testWidgets('a wrong old password says so and asks again', (tester) async {
    await pump(tester);
    fakeVault.results.addAll([Kv1MergeResult.wrongPassword, Kv1MergeResult.wrongPassword]);
    await tester.runAsync(() => recovery.check(user));
    await tester.pump();
    await tester.tap(find.text(CurrentStrings.current.kv1RecoveryEnterOldPassword));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'nope');
    await tester.tap(find.text(CurrentStrings.current.kv1RecoveryRecover));
    await tester.pumpAndSettle();

    await tester.tap(find.text(CurrentStrings.current.kv1RecoveryEnterOldPassword));
    await tester.pumpAndSettle();
    expect(find.text(CurrentStrings.current.kv1RecoveryWrongPassword), findsOneWidget);
    TextEditingValue value() => tester.widget<EditableText>(find.byType(EditableText)).controller.value;
    expect(value().text, 'nope');
    expect(value().selection, const TextSelection(baseOffset: 0, extentOffset: 4));
    await tester.enterText(find.byType(TextField), 'n');
    await tester.pump();
    expect(find.text(CurrentStrings.current.kv1RecoveryWrongPassword), findsNothing);

    // Cancelling forgets it
    await tester.tap(find.text(CurrentStrings.current.alertCancel));
    await tester.pumpAndSettle();
    expect(recovery.failedPassword, isNull);
    await tester.tap(find.text(CurrentStrings.current.kv1RecoveryEnterOldPassword));
    await tester.pumpAndSettle();
    expect(value().text, isEmpty);
  });

  testWidgets('a file that cannot be merged can be downloaded as the last resort', (tester) async {
    await pump(tester);
    fakeVault.results.add(Kv1MergeResult.incompatible);
    await tester.runAsync(() => recovery.check(user));
    await tester.pump();
    expect(find.text(CurrentStrings.current.kv1RecoveryUnmergeable), findsOneWidget);

    await tester.tap(find.text(CurrentStrings.current.kv1RecoveryDownloadFile));
    await tester.pumpAndSettle();
    expect(exporter.saved.single, endsWith('.kdbx'));
    expect(find.byType(MaterialBanner), findsNothing);
  });

  testWidgets('the vault being open and idle for a signed in account starts the recovery', (tester) async {
    await pump(tester);
    fakeVault.results.add(Kv1MergeResult.merged);
    accountCubit.setState(AccountAuthenticated(user));
    final file = KdbxFormat(
      null,
      null,
    ).create(Credentials(ProtectedValue.fromString('pw')), 'x', header: KdbxHeader.createV3());
    final vault = LocalVaultFile(
      VaultFileVersions(
        current: file,
        remoteMergeTargetLocked: LockedVaultFile(Uint8List(0), DateTime.now(), file.credentials, null, null),
      ),
      DateTime.now(),
      DateTime.now(),
      file.body.rootGroup.uuid.uuid,
      null,
      null,
    );
    vaultCubit.setState(VaultLoaded(vault));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(fakeVault.differ, [false]);
    expect(find.text(CurrentStrings.current.kv1RecoveredChanges), findsOneWidget);
  });

  testWidgets('without a full sign in nothing is started (the merged vault could not be uploaded)', (tester) async {
    await pump(tester);
    accountCubit.setState(AccountAuthenticationBypassed(user));
    final file = KdbxFormat(
      null,
      null,
    ).create(Credentials(ProtectedValue.fromString('pw')), 'x', header: KdbxHeader.createV3());
    vaultCubit.setState(
      VaultLoaded(
        LocalVaultFile(
          VaultFileVersions(
            current: file,
            remoteMergeTargetLocked: LockedVaultFile(Uint8List(0), DateTime.now(), file.credentials, null, null),
          ),
          DateTime.now(),
          DateTime.now(),
          file.body.rootGroup.uuid.uuid,
          null,
          null,
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(fakeVault.differ, isEmpty);
  });

  testWidgets('not on platforms that never had Kee Vault 1', (tester) async {
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isAndroid: true);
    await pump(tester);
    expect(find.byType(MaterialBanner), findsNothing);
    expect(find.byType(Kv1RecoveryBanner), findsOneWidget);
  });
}
