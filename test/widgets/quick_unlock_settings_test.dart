import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/credentials/quick_unlock/quick_unlock_backend.dart';
import 'package:keevault/credentials/quick_unlock/quick_unlock_backends.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/autocomplete_cubit.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/generator_profiles_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/remote_vault_repository.dart';
import 'package:keevault/storage/vault_storage.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/vault_backend/user.dart';
import 'package:keevault/vault_file.dart';
import 'package:keevault/widgets/quick_unlock_settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../credentials/quick_unlock/fake_quick_unlock_backend.dart';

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

class _FakeLocalVaultFile implements LocalVaultFile {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestAccountCubit extends AccountCubit {
  _TestAccountCubit() : super(_FakeUserRepo());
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

  /// Pretends a vault is open when [openVault] is set.
  bool openVault = false;

  /// Enrolments asked for, and the user each was asked for.
  final List<User?> enrolCalls = [];

  @override
  LocalVaultFile? get currentVaultFile => openVault ? _FakeLocalVaultFile() : null;

  /// What enrolQuickUnlock throws, if anything.
  Object? enrolError;

  @override
  Future<void> enrolQuickUnlock(User? user) async {
    enrolCalls.add(user);
    final error = enrolError;
    if (error != null) throw error;
  }
}

void main() {
  late FakeQuickUnlockBackend backend;
  late _TestAccountCubit account;
  late _TestVaultCubit vault;

  setUp(() async {
    await CurrentStrings.load(const Locale('en'));
    SharedPreferences.setMockInitialValues({});
    await Settings.init(cacheProvider: SharePreferenceCache());
    backend = FakeQuickUnlockBackend(needsEnrolment: true, kind: 'webauthn-prf', enrolled: false);
    QuickUnlockBackends.instance = backend;
    account = _TestAccountCubit();
    vault = _TestVaultCubit(
      _FakeUserRepo(),
      QuickUnlocker(backend: backend),
      _FakeRemoteRepo(),
      LocalVaultRepository(QuickUnlocker(backend: backend), storage: _NoStorage()),
      EntryCubit(),
      () => false,
      GeneratorProfilesCubit(),
      account,
      AutocompleteCubit(),
    );
  });

  tearDown(() async {
    QuickUnlockBackends.instance = null;
    await vault.close();
    await account.close();
  });

  /// The settings widget loads with real async work (probes, a process for polkit), which fake time does not run.
  /// Lets real time pass until the frame settles.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 25; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<AccountCubit>.value(value: account),
          BlocProvider<VaultCubit>.value(value: vault),
        ],
        child: MaterialApp(
          localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: S.supportedLocales,
          home: const Scaffold(body: SingleChildScrollView(child: DeviceQuickUnlockSettings())),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> tapText(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await settle(tester);
  }

  testWidgets('shows the reason and no switch when the browser cannot release a key', (tester) async {
    backend.probeResult = const QuickUnlockProbe(QuickUnlockAvailability.unavailable, QuickUnlockReason.noPrf);
    await pump(tester);
    expect(find.text(CurrentStrings.current.quickUnlockReasonNoPrf), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
    expect(find.byType(OutlinedButton), findsNothing);
  });

  testWidgets('offers Turn on when available and not enrolled', (tester) async {
    await pump(tester);
    expect(find.text(CurrentStrings.current.quickUnlockIsOff), findsOneWidget);
    expect(find.widgetWithText(FilledButton, CurrentStrings.current.quickUnlockTurnOn), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, CurrentStrings.current.quickUnlockTurnOff), findsNothing);
  });

  testWidgets('Turn on without an open vault explains that the vault must be unlocked first', (tester) async {
    await pump(tester);
    await tapText(tester, find.widgetWithText(FilledButton, CurrentStrings.current.quickUnlockTurnOn));
    expect(find.text(CurrentStrings.current.quickUnlockNeedsOpenVault), findsOneWidget);
    expect(vault.enrolCalls, isEmpty);
  });

  testWidgets('Turn on with an open vault starts the enrolment', (tester) async {
    vault.openVault = true;
    await pump(tester);
    await tapText(tester, find.widgetWithText(FilledButton, CurrentStrings.current.quickUnlockTurnOn));
    expect(vault.enrolCalls, hasLength(1));
  });

  testWidgets('an authenticator that gives no PRF output says so after Turn on', (tester) async {
    vault.openVault = true;
    vault.enrolError = const QuickUnlockException(QuickUnlockReason.prfFailed);
    await pump(tester);
    await tapText(tester, find.widgetWithText(FilledButton, CurrentStrings.current.quickUnlockTurnOn));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      find.text(CurrentStrings.current.quickUnlockReasonPrfFailed(CurrentStrings.current.quickUnlockCredentialName)),
      findsOneWidget,
    );
  });

  testWidgets('offers Turn off when enrolled, and Turn off deletes the enrolment', (tester) async {
    backend.enrolled = true;
    await pump(tester);
    expect(find.text(CurrentStrings.current.quickUnlockIsOn), findsOneWidget);
    expect(find.widgetWithText(FilledButton, CurrentStrings.current.quickUnlockTurnOn), findsNothing);
    await tapText(tester, find.widgetWithText(OutlinedButton, CurrentStrings.current.quickUnlockTurnOff));
    expect(backend.deleteCount, 1);
  });

  testWidgets('polkit without the policy says so', (tester) async {
    backend
      ..kind = 'polkit-session'
      ..probeResult = const QuickUnlockProbe(QuickUnlockAvailability.unavailable, QuickUnlockReason.noPolicy);
    await pump(tester);
    expect(find.text(CurrentStrings.current.quickUnlockReasonNoPolicy), findsOneWidget);
    expect(find.byType(OutlinedButton), findsNothing);
  });

  testWidgets('a polkit rule that approves without asking is explained, with no way to turn it on', (tester) async {
    backend
      ..kind = 'polkit-session'
      ..probeResult = const QuickUnlockProbe(QuickUnlockAvailability.unavailable, QuickUnlockReason.policyPermissive);
    await pump(tester);
    expect(
      find.text(CurrentStrings.current.quickUnlockReasonPolicyPermissive('com.keevault.keevault.quickunlock')),
      findsOneWidget,
    );
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('on Linux it says that the password is needed at each start', (tester) async {
    backend.kind = 'polkit-session';
    await pump(tester);
    expect(find.text(CurrentStrings.current.quickUnlockExplainerLinux), findsOneWidget);
    expect(CurrentStrings.current.quickUnlockExplainerLinux, contains('each time it starts'));
  });

  testWidgets('unprotected memory is explained, with no way to turn it on', (tester) async {
    backend
      ..kind = 'polkit-session'
      ..probeResult = const QuickUnlockProbe(QuickUnlockAvailability.unavailable, QuickUnlockReason.unprotectedMemory);
    await pump(tester);
    expect(find.text(CurrentStrings.current.quickUnlockReasonUnprotectedMemory), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('a record that could not be authenticated is explained, and only while it is on', (tester) async {
    backend
      ..enrolled = true
      ..lastWriteFailure = QuickUnlockReason.recordUntrusted;
    await pump(tester);
    expect(find.text(CurrentStrings.current.quickUnlockRecordUntrusted), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, CurrentStrings.current.quickUnlockTurnOff), findsOneWidget);
  });

  testWidgets('another write failure is not reported as an untrusted record', (tester) async {
    backend
      ..enrolled = true
      ..lastWriteFailure = QuickUnlockReason.error;
    await pump(tester);
    expect(find.text(CurrentStrings.current.quickUnlockRecordUntrusted), findsNothing);
  });
}
