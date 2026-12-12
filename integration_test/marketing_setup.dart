import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:keevault/config/platform.dart';
import 'package:matomo_tracker/matomo_tracker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:public_suffix/public_suffix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../tool/marketing/demo_vault_builder.dart';
import 'marketing_demo_data.g.dart';

// The app state every marketing scene starts from, shared by the Patrol scenes (marketing_harness.dart) and the iOS
// simulator scenes (marketing_ios_test.dart). No Patrol import here, so the iOS scenes can run without Patrol.

/// The marketing vault's master password (a fixed, public value: the vault holds only fictional data).
const marketingDemoPassword = demoVaultPassword;

/// Settings, analytics stub, a free user, the public suffix list and the demo vault on disk: everything the app's
/// own main() would set up, minus what the screenshots must not show (biometric prompt, intro hints).
Future<void> prepareMarketingApp() async {
  // As main() does
  Settings.platform = TargetPlatform.android;
  // Biometrics stay off until the vault is unlocked: the prompt cannot be automated.
  await Settings.init(cacheProvider: SharePreferenceCache());
  await Settings.setValue('biometrics-enabled', false);
  await Settings.setValue('introShownVaultSummary', true);

  await MatomoTracker.instance.initialize(siteId: '7', url: 'https://fakematomoaddressfortesting.kee.pm/');

  await installDemoVault();

  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool('user.current.isFree', true);

  final suffixList = await rootBundle.loadString('assets/public_suffix_list.dat');
  DefaultSuffixRules.initFromString(suffixList);
}

/// Builds the marketing vault from the embedded demo data and writes it where the app keeps the local vault.
Future<void> installDemoVault() async {
  final directory = await getStorageDirectory();
  final json = jsonDecode(marketingDemoDataJson) as Map<String, dynamic>;
  final kdbxBytes = await buildDemoVault(json);
  final file = File('${directory.path}/local_user/current.kdbx');
  await file.create(recursive: true);
  await file.writeAsBytes(kdbxBytes, flush: true);
}

Future<Directory> getStorageDirectory() async {
  const autoFillMethodChannel = MethodChannel('com.keevault.keevault/autofill');
  if (KeeVaultPlatform.isIOS) {
    final path = await autoFillMethodChannel.invokeMethod<String>('getAppGroupDirectory');
    return Directory(path!);
  }
  return getApplicationSupportDirectory();
}
