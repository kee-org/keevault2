import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../account/account_management_launcher.dart';
import '../cubit/account_cubit.dart';
import '../generated/l10n.dart';
import '../vault_backend/user.dart';
import 'dialog_utils.dart';

/// UI glue for [AccountManagementLauncher]
class AccountManagementUi {
  /// Call straight from the tap handler: the launcher has to open a browser tab before anything is awaited.
  ///
  /// Problems are shown in an alert dialog rather than a snackbar. A snackbar needs a Scaffold that is showing and
  /// can be hidden behind the page, which is why the dev message was not seen. A dialog is always on top.
  static Future<void> open(
    BuildContext context,
    User user,
    AccountManagementDestination destination, {
    bool sameTab = false,
  }) async {
    final launcher = RepositoryProvider.of<AccountManagementLauncher>(context);
    final str = S.of(context);
    // Checked before anything is awaited, so the dev message is shown straight away
    if (launcher.portalStage == null) {
      await _showMessage(context, str.accountManagementNotAvailableOnDev);
      return;
    }
    final outcome = await launcher.open(user, destination, sameTab: sameTab);
    if (!context.mounted) return;
    final message = switch (outcome) {
      AccountManagementOutcome.opened => null,
      AccountManagementOutcome.notAvailableOnDev => str.accountManagementNotAvailableOnDev,
      AccountManagementOutcome.needsNetwork => str.needsInternetConnection,
      AccountManagementOutcome.popupBlocked => str.accountManagementPopupBlocked,
      AccountManagementOutcome.vaultLocked => str.vaultLockedUnavailable,
      AccountManagementOutcome.failed => str.accountManagementFailed,
    };
    if (message != null) {
      await _showMessage(context, message);
    }
  }

  static Future<void> _showMessage(BuildContext context, String message) {
    return DialogUtils.showSimpleAlertDialog(context, null, message, routeAppend: 'accountManagement');
  }

  /// For use after the user has been to the portal
  static Widget refreshButton(BuildContext context) => TextButton.icon(
    icon: const Icon(Icons.refresh),
    label: Text(S.of(context).refreshSubscriptionStatus),
    onPressed: () async {
      final messenger = ScaffoldMessenger.of(context);
      final str = S.of(context);
      await BlocProvider.of<AccountCubit>(context).refreshSubscriptionStatus();
      messenger.showSnackBar(
        SnackBar(content: Text(str.subscriptionStatusRefreshed), duration: const Duration(seconds: 3)),
      );
    },
  );
}
