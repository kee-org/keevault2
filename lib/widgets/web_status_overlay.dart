import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import 'layout/toast_width.dart';

import '../generated/l10n.dart';
import '../web/connectivity_monitor.dart';
import '../web/tab_coordinator.dart';

/// Things only the web app needs to say, on top of everything else: that an update is ready, that it is offline, and
/// that the vault is open in another tab.
class WebStatusOverlay extends StatelessWidget {
  const WebStatusOverlay({
    super.key,
    required this.child,
    required this.connectivity,
    required this.tabRole,
    this.onUseHere,
    this.updateReady,
    this.onRestart,
  });

  final Widget child;
  final ConnectivityMonitor connectivity;
  final ValueListenable<TabRole> tabRole;
  final Future<void> Function()? onUseHere;

  /// Whether a new version is waiting. The bar above every page offers [onRestart] while it is.
  final ValueListenable<bool>? updateReady;
  final Future<void> Function()? onRestart;

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    final updates = updateReady;
    return Stack(
      children: [
        updates == null ? child : AppUpdateBar(updateReady: updates, onRestart: onRestart, child: child),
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

/// A bar across the top of the app, above every page's app bar, while [updateReady] is true. A Scaffold's material
/// banner would appear below each page's app bar instead. The bar's content is at most 1000 wide, like the toasts.
class AppUpdateBar extends StatefulWidget {
  const AppUpdateBar({super.key, required this.updateReady, required this.child, this.onRestart});

  final ValueListenable<bool> updateReady;
  final Future<void> Function()? onRestart;
  final Widget child;

  @override
  State<AppUpdateBar> createState() => _AppUpdateBarState();
}

class _AppUpdateBarState extends State<AppUpdateBar> {
  bool _restarting = false;

  Future<void> _restart() async {
    setState(() => _restarting = true);
    try {
      await widget.onRestart?.call();
    } finally {
      // Still here, so the update was not applied: offer it again
      if (mounted) setState(() => _restarting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: widget.updateReady,
      child: widget.child,
      builder: (context, ready, child) {
        // The same tree whether or not the bar shows, so that the pages below are not rebuilt from scratch
        final showing = ready && !_restarting;
        return Column(
          children: [
            if (showing) _bar(context) else const SizedBox.shrink(),
            Expanded(
              child: MediaQuery.removePadding(context: context, removeTop: showing, child: child!),
            ),
          ],
        );
      },
    );
  }

  Widget _bar(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.secondaryContainer,
      child: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: maxToastWidth),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
              child: Row(
                children: [
                  Icon(Icons.system_update_alt, color: theme.colorScheme.onSecondaryContainer),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      str.updateReadyBanner,
                      style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSecondaryContainer),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: widget.onRestart == null ? null : () => _restart(),
                    child: Text(str.updateRestart.toUpperCase()),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
