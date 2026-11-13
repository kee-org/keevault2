import 'package:flutter_treeview/flutter_treeview.dart';
import 'package:material_ui/material_ui.dart';

/// The colour scheme for the group trees' `TreeViewTheme`.
///
/// The treeview package paints the selected row with its theme's `colorScheme.primary` and the label on it with
/// `onPrimary`, and its default scheme is a fixed light purple. This gives the selected row the standard Material 3
/// tonal selection colours of the app's own theme instead, which stay legible in light and dark mode. Hover is left to
/// the package's `InkWell`s, which use the app theme's `hoverColor`.
ColorScheme groupTreeColorScheme(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  return scheme.copyWith(primary: scheme.secondaryContainer, onPrimary: scheme.onSecondaryContainer);
}

/// The package's own plain label for a node, with the same left inset as the rows of the main group tree
/// (group_tree.dart), which the package's label has no option for
Widget buildPlainTreeNode<T>(BuildContext context, Node<T> node) {
  final treeView = TreeView.of<T>(context)!;
  final theme = treeView.theme;
  final selected = treeView.controller.selectedKey != null && treeView.controller.selectedKey == node.key;
  final baseStyle = node.isParent ? theme.parentLabelStyle : theme.labelStyle;
  final verticalSpacing = theme.verticalSpacing ?? (theme.dense ? 10 : 15);
  return Container(
    padding: EdgeInsets.only(left: 8, top: verticalSpacing, bottom: verticalSpacing),
    child: Text(
      node.label,
      softWrap: node.isParent ? theme.parentLabelOverflow == null : theme.labelOverflow == null,
      overflow: node.isParent ? theme.parentLabelOverflow : theme.labelOverflow,
      style: baseStyle.copyWith(color: selected ? theme.colorScheme.onPrimary : baseStyle.color),
    ),
  );
}
