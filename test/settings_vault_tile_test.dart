import 'dart:typed_data';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/autocomplete_cubit.dart';
import 'package:keevault/cubit/autofill_cubit.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/generator_profiles_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/local_vault_repository.dart';
import 'package:keevault/locked_vault_file.dart';
import 'package:keevault/remote_vault_repository.dart';
import 'package:keevault/storage/vault_storage.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/vault_file.dart';
import 'package:keevault/widgets/settings.dart';
import 'package:matomo_tracker/matomo_tracker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The entry point of the vault settings screen: the first tile of the Settings screen, only while a vault is open.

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

void main() {
  late PlatformCapabilities original;
  late _TestVaultCubit cubit;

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
    // The screen reports its views to Matomo. Opted out so that nothing is ever sent.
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

  setUp(() async {
    await CurrentStrings.load(const Locale('en'));
    SharedPreferences.setMockInitialValues({});
    await Settings.init(cacheProvider: SharePreferenceCache());
    // A platform with none of the optional groups, which need plugins
    original = PlatformCapabilities.current;
    PlatformCapabilities.current = PlatformCapabilities.forPlatform();
    cubit = _TestVaultCubit(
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
  });

  tearDown(() async {
    PlatformCapabilities.current = original;
    await cubit.close();
  });

  Future<void> pumpSettings(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiBlocProvider(
        providers: [
          BlocProvider<VaultCubit>.value(value: cubit),
          BlocProvider<AccountCubit>.value(value: AccountCubit(_FakeUserRepo())),
          BlocProvider<AutofillCubit>.value(value: AutofillCubit()),
        ],
        child: MaterialApp(
          localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: S.supportedLocales,
          home: const SettingsWidget(),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('with a vault open, the first tile is the vault name with settings, and says where they live', (
    tester,
  ) async {
    final file = KdbxFormat().create(Credentials(ProtectedValue.fromString('pw')), 'Tile vault');
    cubit.setState(VaultLoaded(vaultFor(file)));
    await pumpSettings(tester);

    expect(find.text('Tile vault settings'), findsOneWidget);
    expect(find.text('Settings saved inside this vault, shared by all your devices'), findsOneWidget);
    // Above the app's own settings
    final tileTop = tester.getTopLeft(find.text('Tile vault settings')).dy;
    expect(tileTop, lessThan(tester.getTopLeft(find.text('Theme')).dy));
  });

  testWidgets('without a vault open there is no tile', (tester) async {
    await pumpSettings(tester);
    expect(find.textContaining('settings'), findsNothing);
    expect(find.text('Settings saved inside this vault, shared by all your devices'), findsNothing);
  });

  testWidgets('the tile follows the vault: a rename shows, locking removes it', (tester) async {
    final file = KdbxFormat().create(Credentials(ProtectedValue.fromString('pw')), 'Before');
    cubit.setState(VaultLoaded(vaultFor(file)));
    await pumpSettings(tester);
    expect(find.text('Before settings'), findsOneWidget);

    file.body.meta.databaseName.set('After');
    cubit.setState(VaultLoaded(vaultFor(file)));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('After settings'), findsOneWidget);

    cubit.setState(const VaultLocalFileCredentialsRequired('locked', false));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('After settings'), findsNothing);
  });
}
