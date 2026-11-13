import 'package:material_ui/material_ui.dart';

/// Limits [child] to [maxWidth] logical pixels and centres it horizontally, so wide windows keep
/// sign-in, registration and unlock forms at a readable width. Narrower layouts are unchanged.
class CenteredMaxWidth extends StatelessWidget {
  const CenteredMaxWidth({super.key, required this.child, this.maxWidth = 1000});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}

/// Title spacing for an [AppBar] above [CenteredMaxWidth] content, so the heading lines up with the content's left
/// edge in wide windows. [leadingWidth] is the width of the app bar's leading widget (56 for a back button).
double centeredTitleSpacing(BuildContext context, {double maxWidth = 1000, double leadingWidth = 56}) {
  final extra = (MediaQuery.sizeOf(context).width - maxWidth) / 2;
  final spacing = extra + 16 - leadingWidth;
  return spacing > NavigationToolbar.kMiddleSpacing ? spacing : NavigationToolbar.kMiddleSpacing;
}

/// An [AppBar] title for use above [CenteredMaxWidth] content. The offset is padding on the left only: using
/// [AppBar.titleSpacing] would also shrink the title's space on the right and cause it to be truncated needlessly.
Widget centeredAppBarTitle(BuildContext context, String text) {
  final left = centeredTitleSpacing(context) - NavigationToolbar.kMiddleSpacing;
  return Padding(
    padding: EdgeInsetsDirectional.only(start: left),
    child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
  );
}

/// A settings sub-page whose list is limited to [CenteredMaxWidth] in wide windows. The app bar stays full width.
class CenteredSettingsScreen extends StatelessWidget {
  const CenteredSettingsScreen({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: centeredAppBarTitle(context, title)),
      body: CenteredMaxWidth(child: ListView(children: children)),
    );
  }
}
