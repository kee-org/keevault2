import 'package:fluro/fluro.dart';
import 'package:material_ui/material_ui.dart';
import 'package:keevault/widgets/account_create.dart';
import 'package:keevault/widgets/account_reset.dart';
import 'package:keevault/widgets/account_reset_confirm.dart';
import 'package:keevault/widgets/device_approval/device_approval_approve_screen.dart';

import 'startup_link_handler.dart';
import 'deferred_pages.dart';

import 'package:keevault/import/import_batch.dart';
import 'package:keevault/widgets/change_subscription.dart';
import 'package:keevault/widgets/import/import_format_screen.dart';
import 'package:keevault/widgets/password_generator.dart';
import 'package:keevault/widgets/settings.dart';
import 'package:keevault/widgets/support_messages.dart';
import 'package:keevault/widgets/vault.dart';
import 'package:keevault/widgets/vault_settings.dart';

import '../widgets/blocking_overlay.dart';
import '../widgets/vault_gate.dart';
import '../widgets/layout/layout_class.dart';
import 'platform.dart';
import '../widgets/change_email_prefs.dart';
import '../widgets/change_password.dart';
import '../widgets/root.dart' as kv_root;

/// On the web and desktop, where windows can be much wider than a page of settings or a form is designed for, keeps the
/// content of full-screen pages to a readable width. Phones and tablets are not changed.
Widget _page(Widget page) {
  if (!(KeeVaultPlatform.isWeb || KeeVaultPlatform.isDesktop)) return page;
  return Builder(
    builder: (context) => ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: maxPageContentWidth),
          child: page,
        ),
      ),
    ),
  );
}

var rootHandler = Handler(
  handlerFunc: (BuildContext? context, Map<String, List<String>> params) {
    return const kv_root.RootWidget();
  },
);

var vaultHandler = Handler(
  handlerFunc: (BuildContext? context, Map<String, List<String>> params) {
    return const VaultWidget();
  },
);

var passwordGeneratorHandler = Handler(
  handlerFunc: (BuildContext? context, Map<String, List<String>> params) {
    return _page(const PasswordGeneratorWidget());
  },
);

var importExportHandler = Handler(
  handlerFunc: (BuildContext? context, Map<String, List<String>> params) {
    return _page(importExportPage());
  },
);

/// What an unknown route shows. Shared by the router's not-found handler and [importFormatHandler].
Widget routeNotFoundWidget() {
  return const Text('Fatal application error. Route not found. Tell us about this because it will never happen.');
}

/// `/import/:format`. An unknown format id is treated as an unknown route.
var importFormatHandler = Handler(
  handlerFunc: (BuildContext? context, Map<String, List<String>> params) {
    final values = params['format'];
    final id = ImportFormatId.fromKey(values == null || values.isEmpty ? '' : values.first);
    if (id == null) return routeNotFoundWidget();
    return _page(ImportFormatScreen(format: id));
  },
);

var settingsHandler = Handler(
  handlerFunc: (BuildContext? context, Map<String, List<String>> params) {
    return _page(const VaultGate.unlocked(child: SettingsWidget()));
  },
);

var vaultSettingsHandler = Handler(
  handlerFunc: (BuildContext? context, Map<String, List<String>> params) {
    return _page(const VaultGate.unlocked(child: VaultSettingsWidget()));
  },
);

var passwordPresetManagerHandler = Handler(
  handlerFunc: (BuildContext? context, Map<String, List<String>> params) {
    return _page(VaultGate.unlocked(child: passwordPresetManagerPage()));
  },
);

var helpHandler = Handler(
  handlerFunc: (BuildContext? context, Map<String, List<String>> params) {
    return _page(helpPage());
  },
);

var supportMessagesHandler = Handler(
  handlerFunc: (BuildContext? context, Map<String, List<String>> params) {
    return _page(const VaultGate.notLocked(child: SupportMessagesWidget()));
  },
);

var loggerHandler = Handler(
  handlerFunc: (BuildContext? context, Map<String, List<String>> params) {
    return _page(logConsolePage());
  },
);

var changePasswordHandler = Handler(
  handlerFunc: (BuildContext? context, Map<String, List<String>> params) {
    return _page(const VaultGate.unlocked(child: ChangePasswordWidget()));
  },
);

var deviceApprovalHandler = Handler(
  handlerFunc: (BuildContext? context, Map<String, List<String>> params) {
    return _page(const VaultGate.unlocked(child: DeviceApprovalApproveScreen()));
  },
);

var changeEmailPrefsHandler = Handler(
  handlerFunc: (BuildContext? context, Map<String, List<String>> params) {
    return _page(const VaultGate.unlocked(child: ChangeEmailPrefsWidget()));
  },
);

var changeSubscriptionHandler = Handler(
  handlerFunc: (BuildContext? context, Map<String, List<String>> params) {
    return _page(const VaultGate.notLocked(child: ChangeSubscriptionWidget()));
  },
);

var createAccountHandler = Handler(
  handlerFunc: (BuildContext? context, Map<String, List<String>> params) {
    // The address travels as the route argument rather than in the path so that it never appears in a browser's URL bar
    // or history
    final arguments = context?.arguments;
    return _page(BlockingOverlay(child: AccountCreateWidget(emailAddress: arguments is String ? arguments : null)));
  },
);

var accountResetHandler = Handler(
  handlerFunc: (BuildContext? context, Map<String, List<String>> params) {
    final arguments = context?.arguments;
    return _page(AccountResetWidget(emailAddress: arguments is String ? arguments : null));
  },
);

var accountResetConfirmHandler = Handler(
  handlerFunc: (BuildContext? context, Map<String, List<String>> params) {
    final arguments = context?.arguments;
    if (arguments is! AccountResetConfirmArguments) {
      return _page(const AccountResetWidget());
    }
    return _page(AccountResetConfirmWidget(email: arguments.email, authToken: arguments.authToken));
  },
);
