// The heading of the locked vault's unlock screen names the account in wide windows only.
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/autocomplete_cubit.dart';
import 'package:keevault/cubit/autofill_cubit.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/filter_cubit.dart';
import 'package:keevault/cubit/generator_profiles_cubit.dart';
import 'package:keevault/cubit/interaction_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/remote_vault_repository.dart';
import 'package:keevault/storage/vault_storage.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/vault_backend/user.dart';
import 'package:keevault/widgets/vault_loader.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

class _TestAccountCubit extends AccountCubit {
  _TestAccountCubit() : super(_FakeUserRepo());
  void setState(AccountState s) => emit(s);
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

void main() {
  final original = PlatformCapabilities.current;
  late _TestAccountCubit account;
  late _TestVaultCubit vault;

  setUp(() async {
    await CurrentStrings.load(const Locale('en'));
    SharedPreferences.setMockInitialValues({});
    await Settings.init(cacheProvider: SharePreferenceCache());
    account = _TestAccountCubit();
    vault = _TestVaultCubit(
      _FakeUserRepo(),
      QuickUnlocker(),
      _FakeRemoteRepo(),
      LocalVaultRepository(QuickUnlocker(), storage: _NoStorage()),
      EntryCubit(),
      () => false,
      GeneratorProfilesCubit(),
      account,
      AutocompleteCubit(),
    );
  });

  tearDown(() async {
    PlatformCapabilities.current = original;
    await vault.close();
    await account.close();
  });

  Future<void> pump(WidgetTester tester, PlatformCapabilities caps, double width) async {
    PlatformCapabilities.current = caps;
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<AccountCubit>.value(value: account),
          BlocProvider<VaultCubit>.value(value: vault),
          BlocProvider(create: (_) => AutofillCubit()),
          BlocProvider(create: (_) => FilterCubit()),
          BlocProvider(create: (_) => InteractionCubit()),
        ],
        child: MaterialApp(
          localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: S.supportedLocales,
          home: const Scaffold(body: VaultLoaderWidget()),
        ),
      ),
    );
    await tester.pump();
  }

  // Each of these states shows the same heading
  final states = <String, VaultState Function()>{
    'download': () => const VaultDownloadCredentialsRequired('', false),
    'local file': () => const VaultLocalFileCredentialsRequired('', false, quStatus: QUStatus.unavailable),
  };

  for (final entry in states.entries) {
    group('${entry.key} unlock screen', () {
      testWidgets('names the account in wide web and desktop windows', (tester) async {
        account.setState(AccountAuthenticated(User()..email = 'someone@example.com'));
        vault.setState(entry.value());
        for (final caps in [
          PlatformCapabilities.forPlatform(isWeb: true),
          PlatformCapabilities.forPlatform(isLinux: true),
        ]) {
          for (final width in [600.0, 900.0, 1400.0]) {
            await pump(tester, caps, width);
            expect(find.text('Unlock your Vault (someone@example.com)'), findsOneWidget, reason: 'width $width');
            expect(find.text('Unlock your Vault'), findsNothing);
          }
        }
      });

      testWidgets('does not in compact layouts: phones, and narrow web or desktop windows', (tester) async {
        account.setState(AccountAuthenticated(User()..email = 'someone@example.com'));
        vault.setState(entry.value());
        await pump(tester, PlatformCapabilities.forPlatform(isWeb: true), 400);
        expect(find.text('Unlock your Vault'), findsOneWidget);
        await pump(tester, PlatformCapabilities.forPlatform(isLinux: true), 500);
        expect(find.text('Unlock your Vault'), findsOneWidget);
        for (final caps in [
          PlatformCapabilities.forPlatform(isAndroid: true, iapGooglePlay: true),
          PlatformCapabilities.forPlatform(isIOS: true, iapAppleAppStore: true),
        ]) {
          for (final width in [400.0, 900.0, 1400.0]) {
            await pump(tester, caps, width);
            expect(find.text('Unlock your Vault'), findsOneWidget, reason: 'width $width');
            expect(find.textContaining('someone'), findsNothing);
          }
        }
      });

      testWidgets('does not for a free user, who has no account, even in a wide window', (tester) async {
        account.setState(AccountLocalOnly());
        vault.setState(entry.value());
        await pump(tester, PlatformCapabilities.forPlatform(isWeb: true), 1400);
        expect(find.text('Unlock your Vault'), findsOneWidget);
      });

      testWidgets('does not for a user without an email address', (tester) async {
        account.setState(AccountAuthenticated(User()));
        vault.setState(entry.value());
        await pump(tester, PlatformCapabilities.forPlatform(isWeb: true), 1400);
        expect(find.text('Unlock your Vault'), findsOneWidget);
      });
    });
  }
}
