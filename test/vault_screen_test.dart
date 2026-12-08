// The vault screen as the app routes to it from the unlock screen:
// - its search field always shows the text that filters the entry list. The field is created again whenever the
//   screen around it changes shape, and the filter text lives in FilterCubit, above every page.
// - opening the vault replaces every page, so that the unlock screen is never left under it (going back to it would
//   show a spinner for good, with the vault open).
// - a password kept so that the unlock screen can offer it again after a typo is forgotten once the vault opens.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/config/app.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/config/router.dart';
import 'package:keevault/config/routes.dart';
import 'package:keevault/credentials/quick_unlock/quick_unlock_backends.dart';
import 'package:keevault/credentials/quick_unlock/unsupported_backend.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/app_settings_cubit.dart';
import 'package:keevault/cubit/autocomplete_cubit.dart';
import 'package:keevault/cubit/autofill_cubit.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/filter_cubit.dart';
import 'package:keevault/cubit/generator_profiles_cubit.dart';
import 'package:keevault/cubit/interaction_cubit.dart';
import 'package:keevault/cubit/kv1_recovery_cubit.dart';
import 'package:keevault/cubit/kv1_welcome_cubit.dart';
import 'package:keevault/cubit/sort_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/locked_vault_file.dart';
import 'package:keevault/remote_vault_repository.dart';
import 'package:keevault/storage/vault_storage.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/widgets/sync_credentials_banner.dart';
import 'package:keevault/vault_file.dart';
import 'package:keevault/password_mismatch_recovery_situation.dart';
import 'package:keevault/web/kv1_cleanup.dart';
import 'package:keevault/web/kv1_data.dart';
import 'package:keevault/web/kv1_recovery.dart';
import 'package:keevault/web/kv1_welcome.dart';
import 'package:keevault/widgets/in_app_messenger.dart';
import 'package:keevault/widgets/loading_spinner.dart';
import 'package:keevault/widgets/vault_loader.dart';
import 'package:keevault/widgets/vault_password_credentials.dart';
import 'package:fluro/fluro.dart';
import 'package:keevault/config/route_handlers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoStorage implements VaultStorage {
  @override
  Future<StoredBytes?> read(String key) async => null;
  @override
  Future<DateTime?> lastModified(String key) async => null;
  @override
  Future<DateTime> write(String key, Uint8List bytes) async => DateTime.now();
  @override
  Future<bool> exists(String key) async => false;
  @override
  Future<void> delete(String key) async {}
  @override
  Future<void> copy(String fromKey, String toKey) async {}
  @override
  Future<List<String>> list(String prefix) async => [];
}

class _FakeUserRepo implements UserRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRemoteRepo implements RemoteVaultRepository {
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

class _TestAutofillCubit extends AutofillCubit {
  @override
  Future<void> refresh({String? dialogHeaderText}) async {}
}

void main() {
  final original = PlatformCapabilities.current;
  late KdbxFile file;
  late _TestVaultCubit vaultCubit;
  late FilterCubit filterCubit;

  LocalVaultFile loaded() => LocalVaultFile(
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

  setUp(() async {
    // Quick unlock is not under test: the Linux backend would probe the real Secret Service
    QuickUnlockBackends.instance = UnsupportedQuickUnlockBackend();
    await CurrentStrings.load(const Locale('en'));
    SharedPreferences.setMockInitialValues({
      'currentSortOrder': 'titleAsc',
      // Not the first vault ever opened, which would report an install to Matomo
      'interactionAnyDatabaseLastOpenedAt': 1000,
      'interactionInstalledBefore': 1000,
    });
    await Settings.init(cacheProvider: SharePreferenceCache());
    await Settings.setValue<bool>('introShownVaultSummary', true);
    file = KdbxFormat(
      null,
      null,
    ).create(Credentials(ProtectedValue.fromString('pw')), 'search test', header: KdbxHeader.createV3());
    for (final title in ['Alpha', 'Beta']) {
      file.body.rootGroup.addEntry(
        KdbxEntry.create(file, file.body.rootGroup)..setString(KdbxKeyCommon.TITLE, PlainValue(title)),
      );
    }
    file.onSaved();
    vaultCubit = _TestVaultCubit(
      _FakeUserRepo(),
      QuickUnlocker(),
      _FakeRemoteRepo(),
      LocalVaultRepository(QuickUnlocker(), storage: _NoStorage()),
      EntryCubit(),
      () => false,
      GeneratorProfilesCubit(),
      AccountCubit(_FakeUserRepo()),
      AutocompleteCubit(),
    );
    filterCubit = FilterCubit();
  });

  tearDown(() {
    PlatformCapabilities.current = original;
    QuickUnlockBackends.instance = null;
  });

  /// The unlock screen (as after locking) with the vault screen one route away, as the app routes between them
  Future<void> pumpApp(WidgetTester tester, double width, {PasswordAttempt? passwordAttempt}) async {
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isLinux: true);
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final router = KeeVaultRouter();
    router.define(
      Routes.root,
      handler: Handler(
        handlerFunc: (_, _) => Scaffold(body: VaultLoaderWidget(passwordAttempt: passwordAttempt)),
      ),
    );
    router.define(Routes.vault, handler: vaultHandler);
    AppConfig.router = router;
    final navigatorKey = GlobalKey<NavigatorState>();
    AppConfig.navigatorKey = navigatorKey;
    final appSettings = AppSettingsCubit();
    final data = Kv1Data.browser();
    final records = Kv1RecoveryRecords(Kv1MemoryRecordStore());
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider(create: (_) => EntryCubit()),
          BlocProvider<VaultCubit>.value(value: vaultCubit),
          BlocProvider<FilterCubit>.value(value: filterCubit),
          BlocProvider(create: (_) => SortCubit()),
          BlocProvider<AutofillCubit>(create: (_) => _TestAutofillCubit()),
          BlocProvider(create: (_) => InteractionCubit()),
          BlocProvider(create: (_) => AutocompleteCubit()),
          BlocProvider(create: (_) => AccountCubit(_FakeUserRepo())),
          BlocProvider(create: (_) => GeneratorProfilesCubit()),
          BlocProvider.value(value: appSettings),
          BlocProvider<Kv1WelcomeCubit>(
            create: (_) => Kv1WelcomeCubit(data: data, store: Kv1MemoryWelcomeRecordStore()),
          ),
          BlocProvider<Kv1RecoveryCubit>(
            create: (_) => Kv1RecoveryCubit(
              vault: vaultCubit,
              data: data,
              records: records,
              cleanup: Kv1LegacyCleanup(data: data, records: records),
              enabled: false,
            ),
          ),
        ],
        child: InAppMessengerWidget(
          appSettingsState: appSettings.state,
          navigatorKey: navigatorKey,
          child: MaterialApp(
            navigatorKey: navigatorKey,
            localizationsDelegates: const [CurrentStrings.delegate, ...GlobalMaterialLocalizations.delegates],
            supportedLocales: S.supportedLocales,
            onGenerateRoute: router.generator,
            initialRoute: Routes.root,
            builder: (context, child) => MaterialUiCompatibilityBridge(child: child!),
          ),
        ),
      ),
    );
    vaultCubit.setState(const VaultLocalFileCredentialsRequired('locked', false));
    await tester.pumpAndSettle();
  }

  String filterText() => filterCubit.state is FilterActive ? (filterCubit.state as FilterActive).text : '';

  void expectSearch(WidgetTester tester, String text, {String? reason}) {
    expect(filterText(), text, reason: reason);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, text, reason: reason);
    expect(find.text('Beta'), text.isEmpty ? findsOneWidget : findsNothing, reason: reason);
  }

  /// Opens the vault (the unlock screen starts the filter and shows the vault screen) and searches for 'alp'
  Future<LocalVaultFile> openAndSearch(WidgetTester tester) async {
    final v = loaded();
    vaultCubit.setState(VaultLoaded(v));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'alp');
    await tester.pumpAndSettle();
    expectSearch(tester, 'alp');
    return v;
  }

  testWidgets('showing and hiding the filters pane keeps the search', (tester) async {
    await pumpApp(tester, 1400);
    await openAndSearch(tester);
    await tester.tap(find.byTooltip('Hide filters'));
    await tester.pumpAndSettle();
    expectSearch(tester, 'alp');
    await tester.tap(find.byTooltip('Show filters'));
    await tester.pumpAndSettle();
    expectSearch(tester, 'alp');
  });

  testWidgets('resizing across the layout breakpoints keeps the search', (tester) async {
    await pumpApp(tester, 1400);
    await openAndSearch(tester);
    for (final width in [900.0, 400.0, 1400.0]) {
      tester.view.physicalSize = Size(width, 900);
      await tester.pumpAndSettle();
      expectSearch(tester, 'alp', reason: 'width $width');
    }
  });

  for (final width in [400.0, 1400.0]) {
    testWidgets('a sync that asks for the password again keeps the vault and the search ($width)', (tester) async {
      await pumpApp(tester, width);
      final v = await openAndSearch(tester);
      vaultCubit.setState(
        VaultRefreshCredentialsRequired(v, 'no message', false, PasswordMismatchRecoverySituation.none),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SyncCredentialsBanner), findsWidgets);
      expect(find.text(CurrentStrings.current.syncPasswordBannerAction), findsOneWidget);
      expectSearch(tester, 'alp', reason: 'the vault is still shown while sync waits for the password');
      vaultCubit.setState(VaultUpdatingLocalFromRemote(v));
      await tester.pump();
      vaultCubit.setState(VaultLoaded(loaded()));
      await tester.pumpAndSettle();
      expectSearch(tester, 'alp');
    });

    testWidgets('locking clears the search, and a sync after unlocking leaves it clear ($width)', (tester) async {
      await pumpApp(tester, width);
      final v = await openAndSearch(tester);
      vaultCubit.setState(const VaultLocalFileCredentialsRequired('locked', false));
      await tester.pumpAndSettle();
      vaultCubit.setState(VaultLoaded(v));
      await tester.pump();
      vaultCubit.setState(VaultRefreshing(v));
      vaultCubit.setState(VaultUpdatingLocalFromRemote(v));
      await tester.pump(const Duration(milliseconds: 50));
      vaultCubit.setState(VaultLoaded(loaded()));
      await tester.pumpAndSettle();
      expectSearch(tester, '');
    });
  }

  testWidgets('a password kept for another try is forgotten once the vault opens', (tester) async {
    final attempt = PasswordAttempt();
    await pumpApp(tester, 400, passwordAttempt: attempt);
    // As if 'pasword' had just been submitted and not accepted
    attempt.remember('pasword');
    vaultCubit.setState(const VaultLocalFileCredentialsRequired('KDBX key incorrect', true));
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(find.byType(EditableText)).controller.text, 'pasword');

    vaultCubit.setState(VaultLoaded(loaded()));
    await tester.pumpAndSettle();
    expect(find.text('Alpha'), findsOneWidget, reason: 'the vault screen is showing');
    expect(attempt.retryValue(failed: true), isNull);
  });

  testWidgets('a filter reset while the vault is open empties the field', (tester) async {
    await pumpApp(tester, 400);
    await openAndSearch(tester);
    filterCubit.start(file.body.rootGroup.uuid.uuid, true);
    await tester.pumpAndSettle();
    expectSearch(tester, '');
  });

  for (final width in [400.0, 1400.0]) {
    testWidgets('a page open over the unlock screen while the vault opens is not left under the vault ($width)', (
      tester,
    ) async {
      await pumpApp(tester, width);
      // A page opened from the unlock screen's menu, or the create account page
      unawaited(
        AppConfig.navigatorKey.currentState!.push(
          MaterialPageRoute<void>(
            settings: const RouteSettings(name: '/help'),
            builder: (_) => const Scaffold(body: Text('a page over the unlock screen')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      vaultCubit.setState(const VaultOpening());
      await tester.pump();
      vaultCubit.setState(VaultLoaded(loaded()));
      await tester.pumpAndSettle();
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.byType(VaultLoaderWidget, skipOffstage: false), findsNothing);
      expect(AppConfig.navigatorKey.currentState!.canPop(), isFalse);

      // The system or browser back button
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.byType(LoadingSpinner), findsNothing);
    });
  }
}
