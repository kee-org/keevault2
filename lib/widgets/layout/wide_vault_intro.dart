import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../cubit/app_settings_cubit.dart';
import '../../cubit/kv1_welcome_cubit.dart';
import '../../generated/l10n.dart';

/// Whether the first-run hint of the vault screen still has to be shown. A returning Kee Vault 1 user's welcome message
/// ([Kv1WelcomeListener]) comes first, so [welcomePending] holds it back until that has been dismissed.
bool wideVaultIntroPending(AppSettingsState state, {bool welcomePending = false}) =>
    state is AppSettingsBasic && !state.introShownVaultSummary && !welcomePending;

/// The first-run hint of the wide vault layouts: callouts that sit next to the parts of the screen they describe and
/// point at them (the filters pane, the search field and sort button above the entry list, and the entry list itself).
/// The phone screen has its own, [IntroVaultSummaryWidget], which describes a different arrangement.
///
/// Fill the body of the screen with this. Everything that is not a callout lets pointer events through.
class WideVaultIntro extends StatefulWidget {
  const WideVaultIntro({super.key, required this.listRight, required this.filtersPaneWidth});

  /// Where the entry list pane ends: the callouts about it go in the pane to its right
  final double listRight;

  /// Width of the filters pane when it is on screen. Otherwise the filters are behind a button in the toolbar and the
  /// hint about them is [WideVaultIntroToolbarHint].
  final double? filtersPaneWidth;

  @override
  State<WideVaultIntro> createState() => _WideVaultIntroState();
}

class _WideVaultIntroState extends State<WideVaultIntro> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    duration: const Duration(milliseconds: 600),
    vsync: this,
  )..value = 1;
  late final Animation<double> _animation = CurvedAnimation(parent: _controller, curve: Curves.ease);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _dismiss() async {
    final appSettings = BlocProvider.of<AppSettingsCubit>(context);
    await _controller.reverse();
    await appSettings.completeIntroShownVaultSummary();
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final filtersPaneWidth = widget.filtersPaneWidth;
    return FadeTransition(
      opacity: _animation,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // The pane to the right of the list can be quite narrow in the medium layout
          final calloutWidth = (constraints.maxWidth - widget.listRight - 24).clamp(200.0, 340.0);
          return Stack(
            children: [
              if (filtersPaneWidth != null)
                Positioned(
                  left: 12,
                  // Below the group, label, colour and text tabs
                  top: 84,
                  width: filtersPaneWidth - 24,
                  child: _Callout(icon: Icons.north, text: str.introWideFilters),
                ),
              Positioned(
                left: widget.listRight + 12,
                top: 10,
                width: calloutWidth,
                child: _Callout(icon: Icons.west, text: str.introWideSearchSort),
              ),
              Positioned(
                left: widget.listRight + 12,
                top: 82,
                width: calloutWidth,
                child: _Callout(
                  icon: Icons.west,
                  text: str.introWideEntries,
                  action: FilledButton(onPressed: _dismiss, child: Text(str.gotIt)),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// For the toolbar's title slot, next to the filters button it describes, when there is no filters pane to hold the hint
class WideVaultIntroToolbarHint extends StatelessWidget {
  const WideVaultIntroToolbarHint({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AppSettingsCubit, AppSettingsState>(
      builder: (context, state) {
        final welcomePending = context.watch<Kv1WelcomeCubit>().state.unlockPending;
        if (!wideVaultIntroPending(state, welcomePending: welcomePending)) return const SizedBox.shrink();
        return Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: _Callout(icon: Icons.west, text: S.of(context).introWideFiltersHidden, dense: true),
          ),
        );
      },
    );
  }
}

class _Callout extends StatelessWidget {
  const _Callout({required this.icon, required this.text, this.action, this.dense = false});

  final IconData icon;
  final String text;
  final Widget? action;

  /// For the toolbar, which has room for little more than a line or two of text
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final textStyle = (dense ? theme.textTheme.bodyMedium : theme.textTheme.titleMedium)?.copyWith(
      color: scheme.onSecondaryContainer,
    );
    return Material(
      color: scheme.secondaryContainer,
      elevation: dense ? 0 : 4,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: dense ? 4 : 10),
        child: Row(
          children: [
            Icon(icon, size: dense ? 20 : 28, color: scheme.onSecondaryContainer),
            SizedBox(width: dense ? 8 : 12),
            Expanded(
              child: Text(text, style: textStyle, maxLines: dense ? 2 : null),
            ),
            if (action != null) ...[const SizedBox(width: 12), action!],
          ],
        ),
      ),
    );
  }
}
