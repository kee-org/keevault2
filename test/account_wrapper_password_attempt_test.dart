// The account page keeps the password last submitted on its password screen, or on the vault loader's (which it
// shares), so that a password the server did not accept is offered again. It is forgotten when a different sign in
// starts. Its holder is private, so these tests look only at what the password field shows.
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
import 'package:keevault/cubit/kv1_welcome_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/remote_vault_repository.dart';
import 'package:keevault/storage/vault_storage.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/vault_backend/user.dart';
import 'package:keevault/web/kv1_data.dart';
import 'package:keevault/web/kv1_welcome.dart';
import 'package:keevault/widgets/account_wrapper.dart';
import 'package:keevault/widgets/vault_password_credentials.dart';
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

/// The server accepts no password: each sign in ends back on the account's password screen, marked as failed
class _TestAccountCubit extends AccountCubit {
  _TestAccountCubit() : super(_FakeUserRepo());
  void setState(AccountState s) => emit(s);
  int finishSignins = 0;

  Future<User> _reject() async {
    emit(AccountAuthenticating(currentUser));
    await Future<void>.delayed(const Duration(milliseconds: 1));
    emit(AccountIdentified(currentUser, true));
    return currentUser;
  }

  @override
  Future<User> finishSignin(String password) {
    finishSignins++;
    return _reject();
  }

  @override
  Future<User> fullSignin(String password) => _reject();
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
  final someone = User()..email = 'someone@example.com';

  setUp(() async {
    await CurrentStrings.load(const Locale('en'));
    SharedPreferences.setMockInitialValues({});
    await Settings.init(cacheProvider: SharePreferenceCache());
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isAndroid: true);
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

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<AccountCubit>.value(value: account),
          BlocProvider<VaultCubit>.value(value: vault),
          BlocProvider(create: (_) => AutofillCubit()),
          BlocProvider(create: (_) => FilterCubit()),
          BlocProvider(create: (_) => InteractionCubit()),
          BlocProvider(
            create: (_) =>
                Kv1WelcomeCubit(data: Kv1Data.browser(), store: Kv1MemoryWelcomeRecordStore(), enabled: false),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: S.supportedLocales,
          home: const Scaffold(body: SingleChildScrollView(child: AccountWrapperWidget())),
        ),
      ),
    );
    await tester.pump();
  }

  /// Lets a state emitted from outside the widgets reach them
  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump();
  }

  String fieldText(WidgetTester tester) => tester.widget<EditableText>(find.byType(EditableText)).controller.text;

  /// Submits on whichever password screen is showing, and waits for the server's answer
  Future<void> submit(WidgetTester tester, String password) async {
    await tester.enterText(find.byType(TextFormField), password);
    await tester.tap(find.byType(FilledButton));
    await tester.pump();
    expect(find.byType(VaultPasswordCredentialsWidget), findsNothing, reason: 'replaced while checking');
    await tester.pump(const Duration(milliseconds: 1));
    await settle(tester);
    expect(account.state, isA<AccountIdentified>());
    expect((account.state as AccountIdentified).causedByInteraction, isTrue);
  }

  testWidgets('a password the server did not accept is offered again', (tester) async {
    account.setState(AccountIdentified(someone, false));
    await pump(tester);
    expect(fieldText(tester), isEmpty);
    await submit(tester, 'pasword');
    expect(fieldText(tester), 'pasword');
  });

  testWidgets('one tried on the vault download screen is offered on the account screen it goes back to', (
    tester,
  ) async {
    account.setState(AccountChosen(someone));
    vault.setState(const VaultDownloadCredentialsRequired('', false));
    await pump(tester);
    await submit(tester, 'pasword');
    expect(fieldText(tester), 'pasword');
  });

  testWidgets('a password submitted while one is being checked is ignored, not an error', (tester) async {
    account.setState(AccountIdentified(someone, false));
    await pump(tester);
    // The screen's own submit, kept to submit again once the screen has gone, as a late event on a busy browser can
    final staleSubmit = tester
        .widget<VaultPasswordCredentialsWidget>(find.byType(VaultPasswordCredentialsWidget))
        .onSubmit;
    await tester.enterText(find.byType(TextFormField), 'pasword');
    await tester.tap(find.byType(FilledButton));
    await tester.pump();
    expect(account.state, isA<AccountAuthenticating>());
    await staleSubmit('password');
    expect(account.finishSignins, 1);
    await tester.pump(const Duration(milliseconds: 1));
    await settle(tester);
    expect(tester.takeException(), isNull);
    // The password offered again is the one that was checked
    expect(fieldText(tester), 'pasword');
  });

  // The states the app goes through to each of these
  final other = User()..email = 'other@example.com';
  for (final entry in <String, List<AccountState> Function()>{
    'when the email address is asked for again': () => [AccountUnknown()],
    'when an account is identified afresh': () => [AccountIdentifying(other), AccountIdentified(other, false)],
  }.entries) {
    testWidgets('it is forgotten ${entry.key}', (tester) async {
      account.setState(AccountIdentified(someone, false));
      await pump(tester);
      await submit(tester, 'pasword');
      expect(fieldText(tester), 'pasword');

      for (final state in entry.value()) {
        account.setState(state);
        await settle(tester);
      }
      // A failed state with no new attempt shows whatever is still kept: nothing
      account.setState(AccountIdentified(someone, true));
      await settle(tester);
      expect(find.byType(VaultPasswordCredentialsWidget), findsOneWidget);
      expect(fieldText(tester), isEmpty);
    });
  }
}
