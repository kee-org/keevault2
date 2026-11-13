import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// A Material 3 modal side sheet (https://m3.material.io/components/side-sheets): a panel that slides in from the leading
/// edge over the current screen, full height with rounded inner corners, a header with a close button, and a scrim
/// behind it that closes it. The wide layouts use it for the main menu and, where there is no room for a permanent
/// filters pane, for the filters.
Future<void> showSideSheet(BuildContext context, {required WidgetBuilder builder, String? title, double width = 360}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    // Material 3's scrim
    barrierColor: Colors.black.withValues(alpha: 0.32),
    transitionDuration: const Duration(milliseconds: 300),
    pageBuilder: (context, _, _) => _SideSheet(title: title, maxWidth: width, builder: builder),
    transitionBuilder: (context, animation, _, child) => SlideTransition(
      position: Tween(
        begin: Offset(Directionality.of(context) == TextDirection.rtl ? 1 : -1, 0),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic)),
      child: child,
    ),
  );
}

class _SideSheet extends StatelessWidget {
  const _SideSheet({required this.title, required this.maxWidth, required this.builder});

  final String? title;
  final double maxWidth;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final width = math.min(maxWidth, MediaQuery.sizeOf(context).width - 56);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: SizedBox(
        width: width,
        height: double.infinity,
        child: Material(
          color: theme.colorScheme.surfaceContainerLow,
          elevation: 1,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadiusDirectional.horizontal(end: Radius.circular(16)),
          ),
          clipBehavior: Clip.antiAlias,
          child: SafeArea(
            child: Semantics(
              scopesRoute: true,
              namesRoute: title != null,
              label: title,
              explicitChildNodes: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 24, end: 12, top: 12, bottom: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: title == null
                              ? const SizedBox.shrink()
                              : Text(title!, style: theme.textTheme.titleLarge),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close),
                          tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    ),
                  ),
                  Expanded(child: Builder(builder: builder)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
