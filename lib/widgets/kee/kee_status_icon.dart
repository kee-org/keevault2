import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:keevault/config/app.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/config/routes.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/kprpc/kprpc_controller.dart';
import 'package:keevault/kprpc/transport/event_session.dart';
import 'package:keevault/widgets/kee/kee_scope.dart';

/// The state of the Kee connection as a toolbar icon: what the icon shows and what its tooltip says.
typedef _KeeIcon = ({IconData icon, String label});

/// The Kee connection state as the last row of the main menu (the side sheet and the bottom sheet). Tapping it opens the
/// settings, where the connection is explained and set up. Nothing is shown where Kee cannot connect, or while there is no
/// connection to report.
class KeeStatusMenuItem extends StatelessWidget {
  const KeeStatusMenuItem({super.key});

  @override
  Widget build(BuildContext context) {
    final capabilities = PlatformCapabilities.current;
    if (!capabilities.supportsKeeEventBridge && !capabilities.supportsKeeWebSocketServer) {
      return const SizedBox.shrink();
    }
    final controller = KeeControllerScope.of(context);
    if (controller == null) return const SizedBox.shrink();
    final str = S.of(context);
    if (capabilities.supportsKeeEventBridge) {
      return ValueListenableBuilder<KeeConnectionState>(
        valueListenable: controller.connectionState,
        builder: (context, state, _) {
          final icon = _webIcon(str, state);
          return icon == null ? const SizedBox.shrink() : _tile(context, icon);
        },
      );
    }
    return ValueListenableBuilder<KprpcServerState>(
      valueListenable: controller.serverState,
      builder: (context, state, _) {
        final icon = _desktopIcon(str, state);
        return icon == null ? const SizedBox.shrink() : _tile(context, icon);
      },
    );
  }

  /// Null for the inactive state: another tab of the app holds the connection, and this one has nothing to show.
  static _KeeIcon? _webIcon(S str, KeeConnectionState state) => switch (state) {
    KeeConnectionState.inactive => null,
    KeeConnectionState.connected => (icon: Icons.link, label: str.keeIconConnected),
    KeeConnectionState.notDetected => (icon: Icons.link_off, label: str.keeIconNotDetected),
    KeeConnectionState.needsUpdate => (icon: Icons.system_update_alt, label: str.keeIconNeedsUpdate),
    KeeConnectionState.waiting ||
    KeeConnectionState.enabled => (icon: Icons.hourglass_empty, label: str.keeIconWaiting),
  };

  static _KeeIcon? _desktopIcon(S str, KprpcServerState state) => switch (state.status) {
    KprpcServerStatus.stopped => null,
    KprpcServerStatus.running when state.authorisedSessions > 0 => (icon: Icons.link, label: str.keeIconConnected),
    KprpcServerStatus.running => (icon: Icons.hourglass_empty, label: str.keeIconWaiting),
    KprpcServerStatus.portConflict || KprpcServerStatus.failed => (icon: Icons.link_off, label: str.keeIconFailed),
  };

  /// Closes the menu before opening the settings, as the other menu rows do. The settings need an open vault, so while it
  /// is not open the row only reports the state.
  static Widget _tile(BuildContext context, _KeeIcon icon) {
    return BlocBuilder<VaultCubit, VaultState>(
      buildWhen: (previous, current) => (previous is VaultLoaded) != (current is VaultLoaded),
      builder: (context, vaultState) => ListTile(
        leading: Icon(icon.icon),
        title: Text(icon.label),
        onTap: vaultState is VaultLoaded
            ? () {
                Navigator.pop(context);
                unawaited(AppConfig.router.navigateTo(context, Routes.settings));
              }
            : null,
      ),
    );
  }
}
