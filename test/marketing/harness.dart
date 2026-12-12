// Shared setup for the in-process marketing renderer (test/marketing/render_test.dart). Renders the real app widgets
// with the marketing demo vault, fixed clock and fonts, and writes each capture as a PNG of the app only.
//
// Not a test (no _test suffix). Run through `flutter test --tags marketing --run-skipped test/marketing`; see README
// notes at the top of render_test.dart.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:biometric_storage/biometric_storage.dart';
import 'package:clock/clock.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_autofill_service/flutter_autofill_service.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/config/app.dart';
import 'package:keevault/widgets/in_app_messenger.dart';
import 'package:keevault/config/router.dart';
import 'package:keevault/config/routes.dart';
import 'package:keevault/autofill_matching.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/app_rating_cubit.dart';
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
import 'package:keevault/theme.dart';
import 'package:keevault/user_repository.dart';
import 'package:keevault/vault_file.dart';
import 'package:keevault/web/kv1_cleanup.dart';
import 'package:keevault/web/kv1_data.dart';
import 'package:keevault/web/kv1_recovery.dart';
import 'package:keevault/web/kv1_welcome.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../tool/marketing/demo_vault_builder.dart';
import 'status_bar.dart';
import 'targets.dart';

/// The demo vault as the renderer needs it: the parsed JSON (for its fixed clock) and the KDBX bytes.
class MarketingFixture {
  MarketingFixture(this.json, this.vaultBytes);

  final Map<String, dynamic> json;
  final Uint8List vaultBytes;

  /// Every clock-dependent value in the app reads this time (see [withClock]).
  DateTime get fixedClock => DateTime.parse(json['fixedClock'] as String).toUtc();
}

/// The canonical demo data lives in the kee-marketing repository: next to this one (`../kee-marketing`) or one level up
/// (`../../kee-marketing`), whichever exists. MARKETING_DEMO_DATA overrides it.
final _demoDataPath =
    Platform.environment['MARKETING_DEMO_DATA'] ??
    [
      '${Directory.current.parent.path}/kee-marketing/demo_data.json',
      '${Directory.current.parent.parent.path}/kee-marketing/demo_data.json',
    ].firstWhere(
      (p) => File(p).existsSync(),
      orElse: () => '${Directory.current.parent.parent.path}/kee-marketing/demo_data.json',
    );

/// Null when the demo data is not on this machine (the suite then skips, saying so).
String? demoDataSkipReason() =>
    File(_demoDataPath).existsSync() ? null : 'demo data not found at $_demoDataPath (set MARKETING_DEMO_DATA)';

/// Builds the demo vault once per run. Runs in real time, outside fake async, because the key derivation is slow.
Future<MarketingFixture> loadMarketingFixture() async {
  final json = jsonDecode(await File(_demoDataPath).readAsString()) as Map<String, dynamic>;
  final bytes = await buildDemoVault(json);
  return MarketingFixture(json, bytes);
}

Future<KdbxFile> openDemoVault(MarketingFixture fixture) =>
    KdbxFormat().read(fixture.vaultBytes, Credentials(ProtectedValue.fromString(demoVaultPassword)));

// Fonts ---------------------------------------------------------------------------------------------------------------

bool _fontsLoaded = false;
bool _sanFranciscoLoaded = false;

/// Loads every font the UI draws with. `flutter test` otherwise draws text in Ahem and icons as empty boxes (it is run
/// with --use-test-fonts and --disable-asset-fonts). Idempotent.
///
/// - Roboto: the app's bundled copy (assets/fonts), the typeface of the web and desktop themes and of Android.
/// - MaterialIcons: from the Flutter SDK's cache, which is where `flutter build` takes it from.
/// - FontAwesome and CupertinoIcons: the packages' own font files.
/// - San Francisco (iOS targets only, on macOS): the system font, never copied anywhere.
Future<void> loadMarketingFonts({bool sanFrancisco = false}) async {
  if (!_fontsLoaded) {
    final roboto = FontLoader('Roboto');
    for (final weight in ['Regular', 'Medium', 'Bold', 'Italic']) {
      roboto.addFont(_readFont('assets/fonts/Roboto-$weight.ttf'));
    }
    await roboto.load();

    await _loadFamily('MaterialIcons', [_flutterSdkMaterialIcons()]);
    // Icons from a package name their font package, so Flutter looks for 'packages/<package>/<family>'.
    final awesome = {
      'FontAwesomeSolid': 'lib/fonts/Font-Awesome-7-Free-Solid-900.otf',
      'FontAwesomeRegular': 'lib/fonts/Font-Awesome-7-Free-Regular-400.otf',
      'FontAwesomeBrands': 'lib/fonts/Font-Awesome-7-Brands-Regular-400.otf',
    };
    for (final MapEntry(key: family, value: file) in awesome.entries) {
      final path = await _packageFile('font_awesome_flutter', file);
      await _loadFamily(family, [path]);
      await _loadFamily('packages/font_awesome_flutter/$family', [path]);
    }
    final cupertino = await _packageFile('cupertino_icons', 'assets/CupertinoIcons.ttf');
    await _loadFamily('CupertinoIcons', [cupertino]);
    await _loadFamily('packages/cupertino_icons/CupertinoIcons', [cupertino]);
    _fontsLoaded = true;
  }
  if (sanFrancisco && !_sanFranciscoLoaded) {
    if (!Platform.isMacOS) throw StateError('San Francisco is only read on macOS');
    await _loadFamily(iosFontFamily, ['/System/Library/Fonts/SFNS.ttf']);
    _sanFranciscoLoaded = true;
  }
}

Future<void> _loadFamily(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    loader.addFont(_readFont(path));
  }
  await loader.load();
}

Future<ByteData> _readFont(String path) async => ByteData.sublistView(File(path).readAsBytesSync());

String _flutterSdkMaterialIcons() {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) throw StateError('FLUTTER_ROOT is not set: run through flutter test');
  final path = '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf';
  if (!File(path).existsSync()) throw StateError('MaterialIcons not found at $path (run flutter precache)');
  return path;
}

/// A file inside a pub package, found through the package config that `flutter test` runs with (Isolate.resolvePackageUri
/// is not available in the test isolate).
Future<String> _packageFile(String package, String relative) async {
  final config = File('${Directory.current.path}/.dart_tool/package_config.json');
  final packages = (jsonDecode(config.readAsStringSync()) as Map<String, dynamic>)['packages'] as List<dynamic>;
  final entry = packages.cast<Map<String, dynamic>>().singleWhere(
    (p) => p['name'] == package,
    orElse: () => throw StateError('package:$package is not in ${config.path}'),
  );
  final rootUri = entry['rootUri'] as String;
  final root = Uri.file(config.path).resolve(rootUri.endsWith('/') ? rootUri : '$rootUri/');
  final path = root.resolve(relative).toFilePath();
  if (!File(path).existsSync()) throw StateError('$package font not found at $path');
  return path;
}

// Capture -------------------------------------------------------------------------------------------------------------

/// Where the raw captures go: build/marketing/raw/kee-vault/`<target>`/`<scene>`.png, relative to the package root.
String captureFile(MarketingTarget target, String sceneId) =>
    '${Directory.current.path}/build/marketing/raw/kee-vault/${target.id}/$sceneId.png';

/// Encodes what [boundary] currently paints. The image encoding is real asynchronous work, so it runs outside fake async.
Future<void> writeCapture(WidgetTester tester, RenderRepaintBoundary boundary, double pixelRatio, String path) async {
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  });
  if (bytes == null) throw StateError('no image for $path');
  File(path)
    ..createSync(recursive: true)
    ..writeAsBytesSync(bytes);
}

/// Lets images decode and frames run until nothing is scheduled. Repeated because decoding finishes in real time.
Future<void> settleApp(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
  }
  await tester.pumpAndSettle();
}

// Device -------------------------------------------------------------------------------------------------------------

/// Sets the view to [target]'s size and pixel ratio, with the status bar's inset on phones and tablets. Restored after
/// the test.
void applyTargetView(WidgetTester tester, MarketingTarget target) {
  // Screenshots are taken as a touch user sees the app, with no keyboard focus highlights. (The black outlines once seen
  // around FABs and cards were flutter_test's debugDisableShadows, which render_test.dart turns off.)
  final previousStrategy = FocusManager.instance.highlightStrategy;
  FocusManager.instance.highlightStrategy = FocusHighlightStrategy.alwaysTouch;
  addTearDown(() {
    FocusManager.instance.highlightStrategy = previousStrategy;
  });
  final view = tester.view;
  view.physicalSize = Size(target.width * target.pixelRatio, target.height * target.pixelRatio);
  view.devicePixelRatio = target.pixelRatio;
  view.padding = FakeViewPadding(
    top: target.statusBarHeight * target.pixelRatio,
    bottom: target.bottomInset * target.pixelRatio,
  );
  view.viewPadding = view.padding;
  addTearDown(view.reset);
}

// The app -------------------------------------------------------------------------------------------------------------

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

/// The autofill cubit with its state set directly: the plugin (platform channels) is never asked anything. The app
/// root (pushed under the initial route) asks for a refresh at startup, which would report the plugin as missing.
class _TestAutofillCubit extends AutofillCubit {
  @override
  Future<void> refresh({String? dialogHeaderText}) async {}

  void setState(AutofillState s) => emit(s);
}

/// The Settings screen's "Provide Feedback" row reads this. The real one looks up stored preferences and the store.
class _FakeAppRatingCubit extends Cubit<AppRatingState> implements AppRatingCubit {
  _FakeAppRatingCubit() : super(AppRatingInitial());

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeUserRepo implements UserRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRemoteRepo implements RemoteVaultRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Storage that holds nothing: the vault is already open in memory, so nothing is read or written.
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

/// The app's state for one render: the cubits the vault and the other screens read, with the demo vault open.
class MarketingApp {
  MarketingApp._(
    this.entryCubit,
    this.vaultCubit,
    this.filterCubit,
    this.generator,
    this.file,
    this.appSettings,
    this.navigatorKey,
    this.autofillCubit,
  );

  final EntryCubit entryCubit;
  final VaultCubit vaultCubit;
  final FilterCubit filterCubit;
  final GeneratorProfilesCubit generator;
  final KdbxFile file;
  final AppSettingsCubit appSettings;
  final GlobalKey<NavigatorState> navigatorKey;

  /// Idle until a scene puts a request on screen with [showAutofillRequest].
  final AutofillCubit autofillCubit;

  static final _router = () {
    final router = KeeVaultRouter();
    Routes.configureRoutes(router);
    return router;
  }();

  /// Builds the state with the demo vault open and unlocked. [vaultOpenedAt] is the fixed clock of the demo data.
  static Future<MarketingApp> open(WidgetTester tester, MarketingFixture fixture) async {
    final file = await tester.runAsync(() => openDemoVault(fixture));
    if (file == null) throw StateError('the demo vault did not open');
    file.onSaved();
    AppConfig.router = _router;
    final navigatorKey = GlobalKey<NavigatorState>();
    AppConfig.navigatorKey = navigatorKey;
    final entryCubit = EntryCubit();
    final generator = GeneratorProfilesCubit();
    final vaultCubit = _TestVaultCubit(
      _FakeUserRepo(),
      QuickUnlocker(),
      _FakeRemoteRepo(),
      LocalVaultRepository(QuickUnlocker(), storage: _NoStorage()),
      entryCubit,
      () => false,
      generator,
      AccountCubit(_FakeUserRepo()),
      AutocompleteCubit(),
    );
    final opened = fixture.fixedClock;
    vaultCubit.setState(
      VaultLoaded(
        LocalVaultFile(
          VaultFileVersions(
            current: file,
            remoteMergeTargetLocked: LockedVaultFile(Uint8List(0), opened, file.credentials, null, null),
          ),
          opened,
          opened,
          file.body.rootGroup.uuid.uuid,
          null,
          null,
        ),
      ),
    );
    final filterCubit = FilterCubit()..start(file.body.rootGroup.uuid.uuid, true);
    return MarketingApp._(
      entryCubit,
      vaultCubit,
      filterCubit,
      generator,
      file,
      AppSettingsCubit(),
      navigatorKey,
      _TestAutofillCubit(),
    );
  }

  /// The app as the app itself builds it (`KeeVaultApp`), minus the services that need a network or a device.
  Widget build({
    required MarketingTarget target,
    required bool dark,
    required String initialRoute,
    required Key boundaryKey,
  }) {
    final brightness = dark ? Brightness.dark : Brightness.light;
    final family = target.fontFamily;
    final app = MultiBlocProvider(
      providers: [
        BlocProvider<EntryCubit>.value(value: entryCubit),
        BlocProvider<VaultCubit>.value(value: vaultCubit),
        BlocProvider<FilterCubit>.value(value: filterCubit),
        BlocProvider(create: (_) => SortCubit()),
        BlocProvider<AutofillCubit>.value(value: autofillCubit),
        BlocProvider(create: (_) => InteractionCubit()),
        BlocProvider<AppRatingCubit>(create: (_) => _FakeAppRatingCubit()),
        BlocProvider(create: (_) => AutocompleteCubit()),
        BlocProvider(create: (_) => AccountCubit(_FakeUserRepo())),
        BlocProvider<GeneratorProfilesCubit>.value(value: generator),
        BlocProvider.value(value: appSettings),
        BlocProvider<Kv1WelcomeCubit>(
          create: (_) => Kv1WelcomeCubit(data: Kv1Data.browser(), store: Kv1MemoryWelcomeRecordStore()),
        ),
        BlocProvider<Kv1RecoveryCubit>(
          create: (_) => Kv1RecoveryCubit(
            vault: vaultCubit,
            data: Kv1Data.browser(),
            records: Kv1RecoveryRecords(Kv1MemoryRecordStore()),
            cleanup: Kv1LegacyCleanup(data: Kv1Data.browser(), records: Kv1RecoveryRecords(Kv1MemoryRecordStore())),
            enabled: false,
          ),
        ),
      ],
      child: InAppMessengerWidget(
        appSettingsState: appSettings.state,
        navigatorKey: navigatorKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'Kee Vault',
          navigatorKey: navigatorKey,
          localizationsDelegates: const [CurrentStrings.delegate, ...GlobalMaterialLocalizations.delegates],
          supportedLocales: S.supportedLocales,
          // The family goes into every text style too: Material's default text style takes its family from the text
          // theme, and a null one falls back to the test font (Ahem, drawn as solid blocks).
          theme: _withFamily(AppTheme.buildLight(fontFamily: family), family),
          darkTheme: _withFamily(AppTheme.buildDark(fontFamily: family), family),
          themeMode: dark ? ThemeMode.dark : ThemeMode.light,
          onGenerateRoute: _router.generator,
          initialRoute: initialRoute,
          // As the app does: widgets from package:material_ui read the theme through this bridge
          // ignore: deprecated_member_use
          builder: (context, child) => MaterialUiCompatibilityBridge(child: child!),
        ),
      ),
    );
    return Directionality(
      textDirection: TextDirection.ltr,
      // Text with no family of its own would fall back to the test font (Ahem, drawn as solid blocks)
      child: DefaultTextStyle(
        style: TextStyle(fontFamily: family),
        child: RepaintBoundary(
          key: boundaryKey,
          child: Stack(
            fit: StackFit.expand,
            children: [
              app,
              if (target.drawsStatusBar)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: MarketingStatusBar(height: target.statusBarHeight, brightness: brightness, fontFamily: family),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Closes the cubits that hold streams or timers. Call at the end of each render.
  Future<void> dispose() async {
    await entryCubit.close();
    await filterCubit.close();
    await autofillCubit.close();
  }
}

/// Puts the Android in-app picker on screen for an autofill request described by [metadata]: the same state the app
/// emits from `AutofillCubit.refresh`, with the same target assessment and matching (`prepareMatches`), but without
/// asking the plugin anything. Call before the app is pumped.
void showAutofillRequest(MarketingApp app, AutofillMetadata metadata) {
  final vault = (app.vaultCubit.state as VaultLoaded).vault;
  final target = AutofillTarget.fromMetadata(metadata, ownPackageName: 'com.keevault.keevault');
  final cubit = app.autofillCubit as _TestAutofillCubit;
  cubit.setState(AutofillRequested(target, metadata));
  cubit.prepareMatches(vault);
}

/// Shows Kee Vault as the device's active autofill service (the Settings screen). Call before the app is pumped.
void showAutofillEnabled(MarketingApp app) =>
    (app.autofillCubit as _TestAutofillCubit).setState(AutofillAvailable(true));

/// A device whose biometrics (or PIN) are set up, so Settings shows quick sign-in as available. Nothing is stored.
class MarketingBiometricStorage extends BiometricStorage {
  MarketingBiometricStorage() : super.create();

  @override
  Future<CanAuthenticateResponse> canAuthenticate({StorageFileInitOptions? options}) async =>
      CanAuthenticateResponse.success;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ThemeData _withFamily(ThemeData theme, String family) =>
    theme.copyWith(textTheme: theme.textTheme.apply(fontFamily: family));

/// Runs [body] with the app's clock fixed at the demo data's time: the TOTP code and its countdown (entry_field.dart
/// reads package:clock) and the vault's own times are then the same on every run.
Future<T> withFixedClock<T>(MarketingFixture fixture, Future<T> Function() body) =>
    withClock(Clock.fixed(fixture.fixedClock), body);

/// Settings that the app would otherwise show as first-run hints, and the sort order the list is captured with.
Future<void> primeSettings() async {
  // autofillHelpSeen: the first autofill request shows a help overlay, which is not part of the picker being captured
  SharedPreferences.setMockInitialValues({'currentSortOrder': 'titleAsc', 'autofillHelpSeen': true});
  await Settings.init(cacheProvider: SharePreferenceCache());
  await Settings.setValue<bool>('introShownVaultSummary', true);
  await Settings.setValue<bool>('biometrics-enabled', true);
}
