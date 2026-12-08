import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:fluro/fluro.dart';
import 'package:material_ui/material_ui.dart';
import 'package:keevault/config/app.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/config/routes.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/device_approval/device_approval_relays.dart';
import 'package:keevault/generated/l10n.dart';

/// "Approve a sign-in", in the general settings. Shown only where this device can approve (the phone app), the relay is
/// in this build, and the account is signed in with its vault open.
class DeviceApprovalSettingsTile extends StatelessWidget {
  const DeviceApprovalSettingsTile({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AccountCubit, AccountState>(
      builder: (context, accountState) {
        return BlocBuilder<VaultCubit, VaultState>(
          builder: (context, vaultState) {
            // Approving needs the account's identity token, so it is offered only to an account that has one.
            final hasToken = switch (accountState) {
              AccountExpired() => false,
              AccountAuthenticated(:final user) => user.tokens?.identity?.isNotEmpty ?? false,
              _ => false,
            };
            final show =
                PlatformCapabilities.current.supportsDeviceApprovalResponse &&
                DeviceApprovalRelays.instance.isEnabled &&
                hasToken &&
                vaultState is VaultLoaded;
            if (!show) return const SizedBox.shrink();
            final str = S.of(context);
            return SimpleSettingsTile(
              title: str.deviceApprovalApproveTitle,
              subtitle: str.deviceApprovalApproveSubtitle,
              onTap: () async => await AppConfig.router.navigateTo(
                context,
                Routes.deviceApproval,
                transition: TransitionType.inFromRight,
              ),
            );
          },
        );
      },
    );
  }
}
