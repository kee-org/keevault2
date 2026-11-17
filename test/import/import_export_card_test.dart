import 'dart:typed_data';

import 'package:fluro/fluro.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/config/app.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/config/router.dart';
import 'package:keevault/config/routes.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/autocomplete_cubit.dart';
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
import 'package:keevault/widgets/import/import_sources.dart';
import 'package:keevault/widgets/import_export.dart';
import 'package:keevault/widgets/vault_imported.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matomo_tracker/matomo_tracker.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

/// A real [VaultCubit] whose state the test can set.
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

  void show(VaultState state) => emit(state);
}

/// Records the name of every route pushed on the app's navigator.
class _RecordingObserver extends NavigatorObserver {
  final List<String?> pushed = [];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    pushed.add(route.settings.name);
  }
}

void main() {
  // The screen reports its views to Matomo. Opted out so that nothing is ever sent.
  setUpAll(() async {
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

  final navigatorKey = GlobalKey<NavigatorState>();
  final originalCapabilities = PlatformCapabilities.current;
  late _TestVaultCubit vault;
  late AccountCubit account;
  late EntryCubit entry;
  late KdbxFile file;
  late _RecordingObserver observer;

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

  setUp(() async {
    await CurrentStrings.load(const Locale('en'));
    SharedPreferences.setMockInitialValues({});
    await Settings.init(cacheProvider: SharePreferenceCache());
    // AES-KDF so the test needs no native Argon2 library
    file = KdbxFormat(
      null,
      null,
    ).create(Credentials(ProtectedValue.fromString('pw')), 'import export card test', header: KdbxHeader.createV3());
    entry = EntryCubit();
    account = AccountCubit(_FakeUserRepo());
    vault = _TestVaultCubit(
      _FakeUserRepo(),
      QuickUnlocker(),
      _FakeRemoteRepo(),
      LocalVaultRepository(QuickUnlocker(), storage: _MemoryStorage()),
      entry,
      () => false,
      GeneratorProfilesCubit(),
      account,
      AutocompleteCubit(),
    );
    vault.show(VaultLoaded(vaultFor(file)));

    // Each import format's route renders a marker so the test can see where a tap led.
    final router = KeeVaultRouter();
    router.define(
      Routes.importFormat,
      handler: Handler(handlerFunc: (context, params) => Text('opened import ${params['format']!.first}')),
    );
    AppConfig.router = router;
    AppConfig.navigatorKey = navigatorKey;
    observer = _RecordingObserver();
  });

  tearDown(() async {
    PlatformCapabilities.current = originalCapabilities;
    await vault.close();
    await entry.close();
    await account.close();
  });

  Future<void> pumpScreen(WidgetTester tester, {required bool wide}) async {
    tester.view.physicalSize = wide ? const Size(1200, 3200) : const Size(400, 3200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    PlatformCapabilities.current = wide
        ? PlatformCapabilities.forPlatform(isWeb: true)
        : PlatformCapabilities.forPlatform(isAndroid: true, iapGooglePlay: true);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        navigatorObservers: [observer],
        localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: S.supportedLocales,
        home: MultiBlocProvider(
          providers: [
            BlocProvider<VaultCubit>.value(value: vault),
            BlocProvider<AccountCubit>.value(value: account),
            BlocProvider<EntryCubit>.value(value: entry),
          ],
          child: const ImportExportWidget(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The row of the "Import from another app" card for [source].
  Finder rowFor(ImportSource source) => find.widgetWithText(ListTile, source.name(CurrentStrings.current));

  Finder importButtonFor(ImportSource source) =>
      find.descendant(of: rowFor(source), matching: find.byType(FilledButton));

  FilledButton buttonFor(WidgetTester tester, ImportSource source) =>
      tester.widget<FilledButton>(importButtonFor(source));

  for (final wide in [false, true]) {
    final window = wide ? 'wide window' : 'narrow window';

    group(window, () {
      testWidgets('the Import / Export screen lists every import format with an Import button', (tester) async {
        await pumpScreen(tester, wide: wide);
        final s = CurrentStrings.current;
        expect(find.text(s.importFromAnotherApp), findsOneWidget);
        expect(importSources, hasLength(8));
        for (final source in importSources) {
          expect(rowFor(source), findsOneWidget, reason: source.id.key);
          expect(
            find.descendant(of: rowFor(source), matching: find.text(source.subtitle(s))),
            findsOneWidget,
            reason: source.id.key,
          );
          expect(importButtonFor(source), findsOneWidget, reason: source.id.key);
        }
      });

      testWidgets('the KDBX card is still there above the other formats', (tester) async {
        await pumpScreen(tester, wide: wide);
        final s = CurrentStrings.current;
        expect(find.widgetWithText(ListTile, s.importKdbx), findsWidgets);
        expect(find.text(s.willTrySamePasswordFirst), findsOneWidget);
        final kdbxTop = tester.getTopLeft(find.text(s.willTrySamePasswordFirst)).dy;
        final anotherAppTop = tester.getTopLeft(find.text(s.importFromAnotherApp)).dy;
        expect(kdbxTop, lessThan(anotherAppTop));
      });

      testWidgets('the Import button of each row opens that format at /import/<key>', (tester) async {
        await pumpScreen(tester, wide: wide);
        for (final source in importSources) {
          observer.pushed.clear();
          await tester.ensureVisible(importButtonFor(source));
          await tester.tap(importButtonFor(source));
          await tester.pumpAndSettle();
          expect(observer.pushed, contains('/import/${source.id.key}'), reason: source.id.key);
          expect(find.text('opened import ${source.id.key}'), findsOneWidget, reason: source.id.key);
          // Back to the screen for the next row
          navigatorKey.currentState!.pop();
          await tester.pumpAndSettle();
        }
      });

      testWidgets('the Import buttons are disabled when the vault is not loaded', (tester) async {
        vault.show(const VaultInitial());
        await pumpScreen(tester, wide: wide);
        for (final source in importSources) {
          expect(buttonFor(tester, source).onPressed, isNull, reason: source.id.key);
        }
        // The KDBX import and export buttons follow the same rule
        final kdbxImport = find.byWidgetPredicate((w) => w is FilledButton && w.onPressed == null);
        expect(kdbxImport, findsWidgets);
      });

      testWidgets('the Import buttons are enabled when the vault is loaded', (tester) async {
        await pumpScreen(tester, wide: wide);
        for (final source in importSources) {
          expect(buttonFor(tester, source).onPressed, isNotNull, reason: source.id.key);
        }
      });
    });
  }

  group('completion screen after importing from a plaintext export', () {
    Future<void> pumpCompletion(WidgetTester tester, {required bool fromPlaintext}) async {
      tester.view.physicalSize = const Size(400, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      vault.show(VaultImported(vaultFor(file), true, fromPlaintext: fromPlaintext));
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: S.supportedLocales,
          home: BlocProvider<VaultCubit>.value(
            value: vault,
            child: const Scaffold(body: SingleChildScrollView(child: VaultImportedWidget())),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows the reminder to delete the export when the data came from a plaintext file', (tester) async {
      await pumpCompletion(tester, fromPlaintext: true);
      expect(find.text(CurrentStrings.current.importDeleteExportReminder), findsOneWidget);
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    });

    testWidgets('does not show the reminder for other imports', (tester) async {
      await pumpCompletion(tester, fromPlaintext: false);
      expect(find.text(CurrentStrings.current.importDeleteExportReminder), findsNothing);
      expect(find.byIcon(Icons.warning_amber_rounded), findsNothing);
    });
  });
}
