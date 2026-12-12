import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/widgets/kee_vault_app.dart';
import 'package:material_ui/material_ui.dart';
// Patrol is only enabled in pubspec.yaml while tool/marketing/patrol.sh runs it.
// ignore: depend_on_referenced_packages
import 'package:patrol/patrol.dart';

import 'marketing_setup.dart';

export 'marketing_setup.dart';

// Shared by every scene in marketing_test.dart. This file is not a test (no _test suffix), so Patrol does not run it.

/// Config shared by every scene. Patrol waits up to a minute for each step (slow emulators).
const marketingTesterConfig = PatrolTesterConfig(
  existsTimeout: Duration(seconds: 60),
  visibleTimeout: Duration(seconds: 60),
  settleTimeout: Duration(seconds: 60),
);

/// Enables the native automator (dark mode, native screenshots). Patrol 4 replaced `nativeAutomation`
/// with this parameter.
final marketingPlatformConfig = PlatformAutomatorConfig.defaultConfig();

/// Starts the app with a free user and the marketing demo vault, and unlocks it. Leaves the vault list on screen.
///
/// Every scene calls this, so each one starts from the same state.
Future<void> launchAndUnlockDemoVault(PatrolIntegrationTester $) async {
  await prepareMarketingApp();
  final navigatorKey = GlobalKey<NavigatorState>();
  await $.pumpWidgetAndSettle(KeeVaultApp(navigatorKey: navigatorKey));
  await $('Unlock').waitUntilVisible();
  expect($('Unlock'), findsOneWidget);
  await $(TextField).enterText(marketingDemoPassword);
  await $.tap($('Unlock'));
  await $(BottomAppBar).$(IconButton).waitUntilVisible();
  // Turned back on only after unlocking, so the unlock screen never shows the biometric prompt.
  await Settings.setValue('biometrics-enabled', true);
  await $.pumpAndSettle();
  // The vault opens after the bottom bar shows; wait for the entry list so no scene captures the loading indicator.
  await $('Northwind Mail (personal)').waitUntilVisible();
  await $.pumpAndSettle();
}

/// Opens the main menu (the hamburger in the bottom bar, which is a NotchedBottomAppBar on the vault list).
Future<void> openMainMenu(PatrolIntegrationTester $) async {
  await $(find.byIcon(Icons.menu)).waitUntilVisible().tap();
  await $.pumpAndSettle();
}

/// Opens the Settings screen from the vault list.
Future<void> openSettings(PatrolIntegrationTester $) async {
  await openMainMenu($);
  await $.tap($('Settings'));
  await $.pumpAndSettle();
}

/// Opens the password generator from the main menu.
Future<void> openGenerator(PatrolIntegrationTester $) async {
  await openMainMenu($);
  await $.tap($('Generate single password'));
  await $.pumpAndSettle();
}
