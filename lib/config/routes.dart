import 'package:fluro/fluro.dart';
import 'package:material_ui/material_ui.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/logging/logger.dart';

import './route_handlers.dart';

class Routes {
  static String root = '/';
  static String vault = '/vault';
  static String passwordGenerator = '/password_generator';
  static String passwordPresetManager = '/password_preset_manager';
  static String importExport = '/import_export';
  static String importFormat = '/import/:format';
  static String settings = '/settings';
  static String vaultSettings = '/vault_settings';
  static String help = '/help';
  static String supportMessages = '/support_messages';
  static String logger = '/logger';
  static String changePassword = '/change_password';
  static String changeEmailPrefs = '/change_email_prefs';
  static String changeSubscription = '/change_subscription';
  static String createAccount = '/create_account';
  static String accountReset = '/account_reset';
  static String accountResetConfirm = '/account_reset_confirm';
  static String deviceApproval = '/device_approval';

  /// The import screen for [id]. Use this rather than building the path by hand.
  static String importFormatPath(ImportFormatId id) => '/import/${id.key}';

  static void configureRoutes(FluroRouter router) {
    router.notFoundHandler = Handler(
      handlerFunc: (BuildContext? context, Map<String, List<String>> params) {
        l.e('ROUTE WAS NOT FOUND!');
        return routeNotFoundWidget();
      },
    );
    router.define(root, handler: rootHandler);
    router.define(vault, handler: vaultHandler);
    router.define(passwordGenerator, handler: passwordGeneratorHandler);
    router.define(importExport, handler: importExportHandler);
    router.define(importFormat, handler: importFormatHandler);
    router.define(settings, handler: settingsHandler);
    router.define(vaultSettings, handler: vaultSettingsHandler);
    router.define(passwordPresetManager, handler: passwordPresetManagerHandler);
    router.define(help, handler: helpHandler);
    router.define(supportMessages, handler: supportMessagesHandler);
    router.define(logger, handler: loggerHandler);
    router.define(changePassword, handler: changePasswordHandler);
    router.define(changeEmailPrefs, handler: changeEmailPrefsHandler);
    router.define(changeSubscription, handler: changeSubscriptionHandler);
    router.define(createAccount, handler: createAccountHandler);
    router.define(accountReset, handler: accountResetHandler);
    router.define(accountResetConfirm, handler: accountResetConfirmHandler);
    router.define(deviceApproval, handler: deviceApprovalHandler);
  }
}
