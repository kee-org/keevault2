/// Marketing screenshots, rendered in-process (kee-marketing/MARKETING_SCREENSHOTS_PLAN.md, 3.4): one test per (scene, target). The app's own widgets are
/// pumped with the marketing demo vault, the fonts and a fixed clock, and each capture is written as a PNG of the app
/// to build/marketing/raw/kee-vault/`<target>`/`<scene>`.png. Framing and captions come later (the compositor).
///
/// This file is tagged `marketing` and is skipped by a plain `flutter test` (dart_test.yaml). To render:
///
///   fvm flutter test --tags marketing --run-skipped test/marketing
///   fvm flutter test --tags marketing --run-skipped test/marketing --dart-define MARKETING_TARGETS=android_phone,web_wide
///   fvm flutter test --tags marketing --run-skipped test/marketing --dart-define MARKETING_SCENES=vault,entry
///
/// `--run-skipped` is needed because package:test cannot tell a tag filter from a plain run, and a tag-level skip
/// (dart_test.yaml) cannot be lifted by the tag alone. iOS targets (iphone_6_9, ipad_13) are skipped with a message
/// unless run on macOS, where they read San Francisco from the system fonts.
@Tags(['marketing'])
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:biometric_storage/biometric_storage.dart';
import 'package:flutter_autofill_service/flutter_autofill_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/config/routes.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/password_generation.dart' show passwordRandomness;
import 'package:keevault/widgets/autofill_target_card.dart';
import 'package:keevault/widgets/autofill_match_badge.dart';
import 'package:keevault/widgets/entry.dart';
import 'package:keevault/widgets/entry_filters.dart';
import 'package:keevault/widgets/entry_integration_settings.dart';
import 'package:keevault/widgets/entry_list.dart';
import 'package:keevault/widgets/import_export.dart';
import 'package:keevault/widgets/password_generator.dart';
import 'package:keevault/widgets/settings.dart';
import 'package:keevault/widgets/vault_settings.dart';
import 'package:keevault/widgets/vault_top.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:matomo_tracker/matomo_tracker.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:public_suffix/public_suffix.dart';

import 'harness.dart';
import 'targets.dart';

/// One screen to capture. [arrange] takes the app to the state (taps, typing) and [verify] checks it is the right
/// screen, using the target's expected layout.
class _Scene {
  const _Scene(
    this.id, {
    required this.route,
    this.dark = false,
    this.wideOnly = false,
    this.arrange,
    this.prepare,
    this.onlyTargets,
    required this.verify,
  });

  final String id;
  final String route;
  final bool dark;
  final bool wideOnly;

  /// Targets this scene is for (by id), or null for every target.
  final Set<String>? onlyTargets;

  /// Sets the app's state before it is pumped (no taps), for scenes that need a state the UI cannot reach by itself.
  final void Function(MarketingApp app)? prepare;
  final Future<void> Function(WidgetTester tester, MarketingTarget target)? arrange;
  final void Function(WidgetTester tester, MarketingTarget target) verify;
}

/// Opens the entry titled [title] from the list, scrolling to it first (the list is built lazily).
Future<void> _selectEntry(WidgetTester tester, String title) async {
  final list = find.descendant(of: find.byType(EntryListWidget), matching: find.byType(Scrollable));
  final row = find.descendant(of: find.byType(EntryListWidget), matching: find.text(title));
  if (row.evaluate().isEmpty) {
    await tester.scrollUntilVisible(row, 120, scrollable: list.first);
  }
  await tester.tap(row.first);
  await settleApp(tester);
}

/// The request a browser sends when a login form on northwind-mail.example is filled: Chrome, with the site's domain
/// verified through Digital Asset Links (so the site is trusted, as the real request would be).
AutofillMetadata _browserLoginRequest() => AutofillMetadata(
  appId: 'com.android.chrome',
  appIdSource: AppIdSource.component,
  appIsBrowser: true,
  webDomains: {AutofillWebDomain(scheme: 'https', domain: 'northwind-mail.example', dalVerified: true, focused: true)},
  isWebOrigin: true,
  saveInfo: null,
);

/// The vault's own layout: compact (one pane, no filter buttons) or wide (list and detail, filters shown or hidden).
void _expectVaultLayout(MarketingTarget target, {required bool detailSelected}) {
  if (target.isWide) {
    expect(find.byType(EntryListWidget), findsOneWidget);
    expect(
      find.byTooltip('Hide filters').evaluate().isNotEmpty || find.byTooltip('Show filters').evaluate().isNotEmpty,
      isTrue,
      reason: 'the filters button is there on wide layouts',
    );
    expect(find.text('Select an entry'), detailSelected ? findsNothing : findsOneWidget);
  } else {
    expect(find.byType(EntryListWidget), findsOneWidget);
    expect(find.text('Select an entry'), findsNothing);
    expect(find.byTooltip('Hide filters'), findsNothing);
  }
}

const _phonesAndTablets = {'android_phone', 'android_tablet10', 'iphone_6_9', 'ipad_13'};

final _scenes = <_Scene>[
  _Scene('vault', route: Routes.vault, verify: (tester, target) => _expectVaultLayout(target, detailSelected: false)),
  // The same list in the dark theme, for the images that show several devices together
  _Scene(
    'vault_dark',
    route: Routes.vault,
    dark: true,
    onlyTargets: _phonesAndTablets,
    verify: (tester, target) => _expectVaultLayout(target, detailSelected: false),
  ),
  // The filters drawer with a group chosen: the back device of the "search and filtering" image
  _Scene(
    'filters',
    route: Routes.vault,
    dark: true,
    onlyTargets: _phonesAndTablets,
    arrange: (tester, target) async {
      await tester.tap(find.byType(ShowFilterWidget));
      await settleApp(tester);
      await tester.tap(find.descendant(of: find.byType(EntryFilters), matching: find.text('Email')));
      await settleApp(tester);
    },
    verify: (tester, target) => expect(find.byType(EntryFilters), findsOneWidget),
  ),
  // A typed search without the system keyboard. The phones' `search` comes from a real device (Patrol, simctl) because
  // it shows the keyboard, so it is not rendered here and a render never overwrites it.
  _Scene(
    'search',
    route: Routes.vault,
    dark: true,
    onlyTargets: const {'android_tablet10', 'ipad_13'},
    arrange: (tester, target) async {
      await tester.enterText(find.byType(TextField).first, 'north');
      await settleApp(tester);
    },
    verify: (tester, target) {
      expect(find.text('north'), findsOneWidget);
      expect(find.text('Northwind Mail (work)'), findsOneWidget);
    },
  ),
  // Settings with autofill and quick sign-in both switched on. The extra Android-only autofill switches are not shown,
  // because the app asks the operating system (here Linux or macOS) whether to show them.
  _Scene(
    'settings',
    route: Routes.settings,
    onlyTargets: _phonesAndTablets,
    prepare: showAutofillEnabled,
    // From the autofill section down, so that quick sign-in and its options are in view
    arrange: (tester, target) async {
      final str = S.of(tester.element(find.byType(SettingsWidget)));
      final list = find.descendant(of: find.byType(SettingsWidget), matching: find.byType(Scrollable));
      await tester.scrollUntilVisible(find.text(str.requireFullPasswordEvery), 100, scrollable: list.first);
      await settleApp(tester);
      await Scrollable.ensureVisible(tester.element(find.text(str.autofillEnabled)), alignment: 0.07);
      await settleApp(tester);
    },
    verify: (tester, target) {
      final str = S.of(tester.element(find.byType(SettingsWidget)));
      expect(find.text(str.autofillEnabled), findsOneWidget);
      expect(find.text(str.biometricSignIn), findsOneWidget);
      expect(find.text(str.automaticallySignInFor), findsOneWidget, reason: 'quick sign-in is on');
    },
  ),
  // An entry's browser integration settings, for the add-on's "advanced options" image
  _Scene(
    'integration',
    route: Routes.vault,
    wideOnly: true,
    arrange: (tester, target) async {
      await _selectEntry(tester, 'Northwind Mail (work)');
      final header = find.text(S.of(tester.element(find.byType(EntryListWidget))).integrationSettings);
      await tester.ensureVisible(header);
      await settleApp(tester);
      await tester.tap(header);
      await settleApp(tester);
      await Scrollable.ensureVisible(tester.element(header), alignment: 0.02);
      await settleApp(tester);
    },
    verify: (tester, target) => expect(find.byType(MatchAccuracyRadioWidget), findsOneWidget),
  ),
  _Scene(
    'entry',
    route: Routes.vault,
    arrange: (tester, target) async {
      // Wide layouts show the list and the entry side by side. The filters are hidden so the detail pane has the room.
      if (target.isWide && find.byTooltip('Hide filters').evaluate().isNotEmpty) {
        await tester.tap(find.byTooltip('Hide filters'));
        await settleApp(tester);
      }
      await _selectEntry(tester, 'Harbor Bank');
    },
    verify: (tester, target) {
      if (target.isWide) _expectVaultLayout(target, detailSelected: true);
      expect(find.byType(EntryWidget), findsWidgets);
      expect(find.text('Harbor Bank'), findsWidgets);
    },
  ),
  _Scene(
    'autofill',
    route: Routes.vault,
    onlyTargets: const {'android_phone', 'android_tablet10'},
    prepare: (app) => showAutofillRequest(app, _browserLoginRequest()),
    verify: (tester, target) {
      _expectVaultLayout(target, detailSelected: false);
      expect(find.byType(AutofillTargetCard), findsOneWidget);
      expect(find.text('northwind-mail.example'), findsWidgets);
      expect(find.text('Matching entries for northwind-mail.example (2)'), findsOneWidget);
      expect(find.text('Northwind Mail (personal)'), findsOneWidget);
      expect(find.text('Northwind Mail (work)'), findsOneWidget);
      expect(find.byType(AutofillMatchBadge), findsNWidgets(2));
    },
  ),
  _Scene(
    'generator',
    route: Routes.passwordGenerator,
    verify: (tester, target) => expect(find.byType(PasswordGeneratorWidget), findsOneWidget),
  ),
  _Scene(
    'security',
    route: Routes.vaultSettings,
    arrange: (tester, target) => _scrollToBoostSection(tester),
    verify: (tester, target) {
      expect(find.byType(VaultSettingsWidget), findsOneWidget);
      expect(find.byType(AppBar), findsOneWidget, reason: 'the screen keeps its own app bar');
      final heading = find.text(S.of(tester.element(find.byType(VaultSettingsWidget))).vaultSettingsSectionBoost);
      expect(heading, findsOneWidget);
      final viewHeight = tester.view.physicalSize.height / tester.view.devicePixelRatio;
      expect(tester.getBottomLeft(heading).dy, lessThan(viewHeight), reason: 'the heading is in view');
      expect(find.byKey(const ValueKey('vault-settings-boost')), findsOneWidget);
    },
  ),
  _Scene(
    'import',
    route: Routes.importExport,
    verify: (tester, target) => expect(find.byType(ImportExportWidget), findsOneWidget),
  ),
  _Scene(
    'wide',
    route: Routes.vault,
    wideOnly: true,
    arrange: (tester, target) => _selectEntry(tester, 'Harbor Bank'),
    verify: (tester, target) {
      _expectVaultLayout(target, detailSelected: true);
      expect(find.byTooltip('Hide filters'), findsOneWidget, reason: 'the filters pane is open');
    },
  ),
  _Scene(
    'search_wide',
    route: Routes.vault,
    wideOnly: true,
    dark: true,
    arrange: (tester, target) async {
      await tester.enterText(find.byType(TextField).first, 'north');
      await settleApp(tester);
      // A matching entry, so the dark wide shot shows the list and the detail pane together
      await _selectEntry(tester, 'Northwind Mail (work)');
    },
    verify: (tester, target) {
      _expectVaultLayout(target, detailSelected: true);
      expect(find.byTooltip('Hide filters'), findsOneWidget, reason: 'the filters pane is open');
      expect(find.text('north'), findsWidgets);
    },
  ),
];

/// Scrolls the vault settings list so that the password security boost section starts at the top of the screen (under
/// the app bar), with its level dropdown and explanation below it.
Future<void> _scrollToBoostSection(WidgetTester tester) async {
  final heading = find.text(S.of(tester.element(find.byType(VaultSettingsWidget))).vaultSettingsSectionBoost);
  final list = find.descendant(of: find.byType(VaultSettingsWidget), matching: find.byType(Scrollable));
  if (heading.evaluate().isEmpty) {
    await tester.scrollUntilVisible(heading, 200, scrollable: list.first);
  }
  await Scrollable.ensureVisible(tester.element(heading), alignment: 0);
  await settleApp(tester);
}

/// Deterministic generated passwords: every generation draws from the same seed, so the screenshot always shows the
/// same password. Not secure, and only ever set in these tests.
Random _fixedRandom() => Random(20261120);

void main() {
  final dataSkip = demoDataSkipReason();
  late MarketingFixture fixture;
  final sceneIds = selectedSceneIds();
  final original = PlatformCapabilities.current;

  setUpAll(() async {
    if (dataSkip != null) return;
    BiometricStorage.instance = MarketingBiometricStorage();
    PackageInfo.setMockInitialValues(
      appName: 'Kee Vault',
      packageName: 'com.keevault.keevault',
      version: '1',
      buildNumber: '1',
      buildSignature: '',
    );
    // Real-time work, so outside each test's fake async: fonts, the strings and the vault bytes.
    await loadMarketingFonts(sanFrancisco: Platform.isMacOS && targetsNeedSanFrancisco());
    await CurrentStrings.load(const Locale('en'));
    fixture = await loadMarketingFixture();
    // URL and website matching (the autofill picker) needs the public suffix list, as main.dart loads it
    DefaultSuffixRules.initFromString(File('assets/public_suffix_list.dat').readAsStringSync());
    // Settings asks which Android version it runs on. There is no answer to give here, so the question is left open.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('dev.fluttercommunity.plus/device_info'),
      (_) => Completer<Object?>().future,
    );
    // The screens report their views to Matomo. Opted out, so nothing is sent (as the other widget tests do).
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
    if (dataSkip != null) return;
    await primeSettings();
  });

  tearDownAll(() => PlatformCapabilities.current = original);

  for (final target in selectedTargets()) {
    // Not declared at all where they cannot run (--run-skipped would run a skipped test, so a skip is not enough).
    final skipReason = target.skipReason;
    if (skipReason != null) {
      // ignore: avoid_print
      print('marketing: ${target.id} skipped: $skipReason');
      continue;
    }
    for (final scene in _scenes) {
      if (sceneIds != null && !sceneIds.contains(scene.id)) continue;
      if (scene.wideOnly && !target.isWide) continue;
      if (scene.onlyTargets != null && !scene.onlyTargets!.contains(target.id)) continue;
      testWidgets('${scene.id} on ${target.id}', skip: dataSkip != null, (tester) async {
        PlatformCapabilities.current = target.capabilities;
        addTearDown(() => PlatformCapabilities.current = original);
        applyTargetView(tester, target);
        final boundaryKey = GlobalKey();
        // flutter_test draws elevated surfaces (FABs, cards, raised buttons) with a solid black outline instead of
        // a shadow unless this is turned off. It has to be back on when the test body ends, or the test fails.
        debugDisableShadows = false;
        try {
          await withFixedClock(fixture, () async {
            final app = await MarketingApp.open(tester, fixture);
            passwordRandomness = _fixedRandom;
            addTearDown(() => passwordRandomness = Random.secure);
            scene.prepare?.call(app);
            await tester.pumpWidget(
              app.build(target: target, dark: scene.dark, initialRoute: scene.route, boundaryKey: boundaryKey),
            );
            await settleApp(tester);
            await scene.arrange?.call(tester, target);
            await settleApp(tester);
            scene.verify(tester, target);
            expect(tester.takeException(), isNull);
            // Nothing is left focused: a focused button would show its ring in the capture
            FocusManager.instance.primaryFocus?.unfocus();
            await settleApp(tester);
            final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(boundaryKey));
            await writeCapture(tester, boundary, target.pixelRatio, captureFile(target, scene.id));
            // Ends every timer the screens started (the vault's one-minute refresh), so the test can finish.
            await tester.pumpWidget(const SizedBox());
            await app.dispose();
          });
        } finally {
          debugDisableShadows = true;
        }
      });
    }
  }
}

/// Whether any selected target is an iOS one (so San Francisco must be loaded).
bool targetsNeedSanFrancisco() => selectedTargets().any((t) => t.isIOS);
