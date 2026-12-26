import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:kdbx/kdbx.dart' show KdbxFormat;
import 'package:keevault/analytics/analytics_queue_storage.dart';
import 'package:keevault/config/platform.dart';
import 'package:keevault/kdf/argon2_factory.dart';
import 'package:keevault/kdf/argon2_self_test.dart';
import 'package:keevault/config/startup_link.dart';
import 'package:keevault/desktop/portal_relay.dart';
import 'package:keevault/files/attachment_opener.dart';
import 'package:keevault/logging/logger.dart';
import 'package:keevault/payment_service.dart';
import 'package:keevault/storage/quota_recovering_prefs_store.dart';
import 'package:keevault/widgets/dialog_utils.dart';
import 'package:logger/logger.dart';
import 'package:matomo_tracker/matomo_tracker.dart' hide Level;
import 'package:public_suffix/public_suffix.dart';

import 'vault_backend/exceptions.dart';
import 'widgets/kee_vault_app.dart';
import './generated/l10n.dart';
import './extension_methods.dart';
import 'config/platform_capabilities.dart';
import 'web/kv1_data.dart';
import 'web/kv1_welcome.dart';
import 'web/pwa_analytics.dart';

import 'package:flutter_settings_screens/flutter_settings_screens.dart';

/// Analytics must never get in the way: ad blockers and being offline are normal, so no failure is allowed to escape.
Future<void> _initAnalytics() async {
  try {
    await MatomoTracker.instance.initialize(
      siteId: '7',
      url: 'https://matomo.kee.pm/js/',
      // Actions tracked while offline are kept to be sent later, within limits (AnalyticsQueueLimits): actions that
      // cannot be sent are otherwise kept for ever, and on the web they fill the origin's localStorage
      dispatchSettings: DispatchSettings.persistent(onLoad: DispatchSettings.whereNotOlderThan(Duration(days: 14))),
      // matomo_tracker offers no other way to limit the queue it keeps in memory
      // ignore: invalid_use_of_visible_for_testing_member
      localStorage: AnalyticsQueueStorage(inMemoryQueue: () => MatomoTracker.instance.queue),
    );
    // A visit scoped custom dimension (dimension 1 in the Matomo site settings) so that usage can be split by platform
    MatomoTracker.instance.trackDimensions(dimensions: {'dimension1': KeeVaultPlatform.operatingSystem});
    // Whether the web app runs installed, and the browser's install events (web only)
    if (KeeVaultPlatform.isWeb) startPwaAnalytics();
  } catch (e) {
    l.i('Analytics are unavailable: $e');
  }
}

/// The link for a returning Kee Vault 1 user (web only), or null
StartupLink? _kv1StartupLink() {
  if (!PlatformCapabilities.current.supportsKv1DataRecovery) return null;
  try {
    return kv1StartupLink(Kv1Data.browser(), Kv1WelcomeRecord.fromJson(Kv1WelcomeRecordStore.browser().read()));
  } catch (e) {
    l.w('Could not look for Kee Vault 1 data: $e');
    return null;
  }
}

void main() async {
  Logger.level = Level.trace;
  recordLibraryLogs();
  l.i('Initialized logger');

  final navigatorKey = GlobalKey<NavigatorState>();

  await runZonedGuarded<Future<void>>(
    () async {
      WidgetsFlutterBinding.ensureInitialized();
      l.i('Initialized WidgetsFlutterBinding');
      // Before anything else so that tokens in the address bar are cleared as soon as possible
      // A returning Kee Vault 1 user who opens the site with no link of their own is taken to sign in, with their address
      // filled in (lib/web/kv1_welcome.dart)
      final startupLink = takeStartupLink() ?? _kv1StartupLink();
      // kdbx has to avoid isolates and 64 bit integer operations that the browser does not offer
      KdbxFormat.dartWebWorkaround = KeeVaultPlatform.isWeb;
      Settings.platform = TargetPlatform.android;
      // Before anything uses SharedPreferences. localStorage is small and shared by the whole origin.
      if (KeeVaultPlatform.isWeb) QuotaRecoveringPrefsStore.install();
      await Settings.init(cacheProvider: SharePreferenceCache());
      await usePortalRelay();
      await _initAnalytics();
      // Responsibility to check initialisation completed is deferred to any
      // Flutter views that actually want to use the IAP feature
      unawaited(PaymentService.instance.initConnection());
      // Copies made to open attachments with another app in an earlier run are no longer needed
      unawaited(AttachmentOpener.instance.deleteTemporaryCopies());
      var suffixList = await rootBundle.loadString('assets/public_suffix_list.dat');
      DefaultSuffixRules.initFromString(suffixList);
      l.i('Initialized PSL');
      runApp(KeeVaultApp(navigatorKey: navigatorKey, startupLink: startupLink));
      // A broken native Argon2 library would otherwise only show up when someone tries to open a vault. A failure reaches the
      // zone's error handler below, which tells the user.
      if (KeeVaultPlatform.isDesktop) unawaited(verifyArgon2(createArgon2()));
    },
    (dynamic error, StackTrace stackTrace) {
      if (error is KeeLoginFailedMITMException) {
        l.f('MITM attack detected!', error: error, stackTrace: stackTrace);
        navigatorKey.currentState?.overlay?.context.let((context) {
          var message =
              'Sign in failed because the response we received from the server indicates that it may be compromised. The most likely explanation is that someone near you or at your internet service provider is attempting to interfere with the secure connection and connect you to a malicious server (A Miscreant In The Middle attack). Find a different internet connection immediately, shut down the Kee Vault app and then try again. If it keeps happening, your local device may be compromised. The security of your Kee Vault remains intact so you need not panic. More information about the error is available at https://forum.kee.pm/';
          try {
            message = S.of(context).serverMITMWarning;
          } catch (e, stackTrace) {
            l.w('Error while localising error message', error: e, stackTrace: stackTrace);
          }
          unawaited(DialogUtils.showErrorDialog(context, null, message));
          MatomoTracker.instance.trackEvent(
            eventInfo: EventInfo(category: 'main', action: 'error', name: 'mitm'),
          );
        });
      } else if (error is FlutterError &&
          error.message.startsWith('Scaffold.geometryOf() must only be accessed during the paint phase.')) {
        l.w(
          "Known Flutter bug ignored: 'Scaffold.geometryOf() must only be accessed during the paint phase.' This is known to be caused by tap interactions while the animations package is actively animating from an entrylistitem to an entry for editing. Other potential causes should be investigated if this is unlikely to have been the cause in this specific situation.",
        );
      } else if (isQuotaExceeded(error)) {
        // Browser storage is full and something other than SharedPreferences, which makes room itself, ran into it.
        // Analytics data is the only thing there that can go. No dialog, and no analytics event, which would add to it:
        // the same write is likely to be retried and fail again before there is room.
        l.e('Browser storage is full', error: error, stackTrace: stackTrace);
        unawaited(QuotaRecoveringPrefsStore.freeAnalyticsData());
      } else {
        l.f('Unhandled error in app.', error: error, stackTrace: stackTrace);
        navigatorKey.currentState?.overlay?.context.let((context) {
          var message = 'Unexpected error: $error';
          try {
            message = S.of(context).unexpected_error('$error');
          } catch (e, stackTrace) {
            l.w('Error while localising error message', error: e, stackTrace: stackTrace);
          }
          unawaited(DialogUtils.showErrorDialog(context, null, '$message : $stackTrace'));
          MatomoTracker.instance.trackEvent(
            eventInfo: EventInfo(category: 'main', action: 'error', name: 'wtf'),
          );
        });
      }
    },
  );
}
