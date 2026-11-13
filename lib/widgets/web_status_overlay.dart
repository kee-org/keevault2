import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../generated/l10n.dart';
import '../web/connectivity_monitor.dart';
import '../web/tab_coordinator.dart';

/// Things only the web app needs to say, on top of everything else: that it is offline, and that the vault is open in
/// another tab.
class WebStatusOverlay extends StatelessWidget {
  const WebStatusOverlay({
    super.key,
    required this.child,
    required this.connectivity,
    required this.tabRole,
    this.onUseHere,
  });

  final Widget child;
  final ConnectivityMonitor connectivity;
  final ValueListenable<TabRole> tabRole;
  final Future<void> Function()? onUseHere;

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    return Stack(
      children: [
        child,
        ListenableBuilder(
          listenable: connectivity,
          builder: (context, _) {
            if (!connectivity.isOffline) return const SizedBox.shrink();
            return Positioned(
              left: 12,
              bottom: 12,
              child: Material(
                color: theme.colorScheme.inverseSurface,
                borderRadius: BorderRadius.circular(8),
                elevation: 3,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 340),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.cloud_off, size: 18, color: theme.colorScheme.onInverseSurface),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            str.offlineIndicator,
                            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onInverseSurface),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        ValueListenableBuilder<TabRole>(
          valueListenable: tabRole,
          builder: (context, role, _) {
            if (role == TabRole.active) return const SizedBox.shrink();
            return Positioned.fill(
              child: Material(
                color: theme.colorScheme.surface,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.tab, size: 48, color: theme.colorScheme.primary),
                          const SizedBox(height: 16),
                          Text(str.otherTabTitle, style: theme.textTheme.titleLarge, textAlign: TextAlign.center),
                          const SizedBox(height: 12),
                          Text(str.otherTabBody, textAlign: TextAlign.center),
                          const SizedBox(height: 24),
                          FilledButton(
                            onPressed: onUseHere == null ? null : () => onUseHere!(),
                            child: Text(str.useHereInstead),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
