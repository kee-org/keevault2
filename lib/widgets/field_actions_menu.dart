import 'package:material_ui/material_ui.dart';

/// Minimum width, in logical pixels, that the editor of a field must keep before its actions are shown inline.
const double kFieldActionsMinEditorWidth = 400;

/// Width of each action slot to the right of a field editor, in logical pixels. Inline buttons and the overflow
/// menu button each occupy one slot.
const double kFieldActionSlotWidth = 48;

/// One action of a field, as shown either in the overflow popup or as an inline [IconButton].
///
/// Both presentations are built from the same descriptors so they cannot drift apart. The caller rebuilds the list
/// whenever the state that determines icon or label changes (e.g. protected or not).
@immutable
class FieldAction<T> {
  const FieldAction({
    required this.value,
    required this.icon,
    required this.label,
    this.enabled = true,
    this.dividerBefore = false,
  });

  /// Passed to `onSelected` when the action is chosen.
  final T value;

  /// Icon used for both the inline button and the popup item.
  final IconData icon;

  /// Used as the inline button tooltip and the popup item title.
  final String label;

  /// Disabled actions are greyed out in the popup and have no inline callback.
  final bool enabled;

  /// Requests a [PopupMenuDivider] before this action in the overflow popup. Ignored when the action is the first one
  /// shown there, so a divider never leads a popup menu.
  final bool dividerBefore;

  FieldAction<T> copyWith({bool? enabled, bool? dividerBefore}) => FieldAction<T>(
    value: value,
    icon: icon,
    label: label,
    enabled: enabled ?? this.enabled,
    dividerBefore: dividerBefore ?? this.dividerBefore,
  );
}

/// Popup entries for [actions], in order. Dividers come from [FieldAction.dividerBefore] and never lead the menu.
List<PopupMenuEntry<T>> fieldActionPopupEntries<T>(List<FieldAction<T>> actions) {
  final entries = <PopupMenuEntry<T>>[];
  for (final action in actions) {
    if (action.dividerBefore && entries.isNotEmpty) {
      entries.add(const PopupMenuDivider());
    }
    entries.add(
      PopupMenuItem<T>(
        value: action.value,
        enabled: action.enabled,
        child: ListTile(leading: Icon(action.icon), title: Text(action.label)),
      ),
    );
  }
  return entries;
}

/// The action slots to the right of a field editor (not including the editor itself).
///
/// Narrow ([wide] false): a single 48px 3-dot menu holding every action. No actions gives an empty 48px slot, never
/// an empty popup.
///
/// Wide ([wide] true): two 48px slots, always present so that layouts line up between fields.
///  * Slot 1 is the first action as an [IconButton].
///  * Slot 2 is empty when there is no second action, the second action as an [IconButton] when there is exactly one
///    more, and otherwise a 3-dot menu whose popup holds the remaining actions (second onward).
///
/// [onSelected] receives the [FieldAction.value] of whichever action was chosen, from either presentation.
class FieldActionSlots<T> extends StatelessWidget {
  const FieldActionSlots({super.key, required this.wide, required this.actions, required this.onSelected});

  /// Whether the actions are shown inline. Normally decided by [ResponsiveFieldRow].
  final bool wide;
  final List<FieldAction<T>> actions;
  final void Function(T value) onSelected;

  @override
  Widget build(BuildContext context) {
    if (!wide) {
      return actions.isEmpty ? _emptySlot() : _overflowSlot(actions);
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        actions.isNotEmpty ? _inlineSlot(actions[0]) : _emptySlot(),
        switch (actions.length) {
          <= 1 => _emptySlot(),
          2 => _inlineSlot(actions[1]),
          _ => _overflowSlot(actions.sublist(1)),
        },
      ],
    );
  }

  Widget _emptySlot() => const SizedBox(width: kFieldActionSlotWidth, height: kFieldActionSlotWidth);

  Widget _inlineSlot(FieldAction<T> action) => SizedBox(
    width: kFieldActionSlotWidth,
    height: kFieldActionSlotWidth,
    child: IconButton(
      icon: Icon(action.icon),
      tooltip: action.label,
      onPressed: action.enabled ? () => onSelected(action.value) : null,
    ),
  );

  Widget _overflowSlot(List<FieldAction<T>> popupActions) => Container(
    width: kFieldActionSlotWidth,
    height: kFieldActionSlotWidth,
    alignment: Alignment.center,
    child: PopupMenuButton<T>(
      icon: const Icon(Icons.more_vert),
      offset: const Offset(0, 32),
      onSelected: onSelected,
      itemBuilder: (_) => fieldActionPopupEntries(popupActions),
    ),
  );
}

/// A field row: [editor] taking the remaining width, followed by the action slots of [FieldActionSlots].
///
/// The row is wide, and actions are shown inline, when the editor would still be at least [minEditorWidth] wide after
/// reserving two action slots: `maxWidth - padding.horizontal - 2 * kFieldActionSlotWidth >= minEditorWidth`. Otherwise
/// all actions sit behind a single 3-dot menu. [padding] is applied inside the measured area, so pass the same
/// horizontal padding the surrounding row uses.
///
/// Only width is measured; there is no height constraint. Unbounded width always uses the narrow layout.
class ResponsiveFieldRow<T> extends StatelessWidget {
  const ResponsiveFieldRow({
    super.key,
    required this.editor,
    required this.actions,
    required this.onSelected,
    this.padding = EdgeInsets.zero,
    this.minEditorWidth = kFieldActionsMinEditorWidth,
  });

  final Widget editor;
  final List<FieldAction<T>> actions;
  final void Function(T value) onSelected;
  final EdgeInsetsGeometry padding;

  /// The editor must keep at least this width (logical pixels) for actions to be shown inline.
  final double minEditorWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide =
            constraints.hasBoundedWidth &&
            constraints.maxWidth - padding.horizontal - 2 * kFieldActionSlotWidth >= minEditorWidth;
        return Padding(
          padding: padding,
          child: Row(
            children: [
              Expanded(child: editor),
              FieldActionSlots<T>(wide: wide, actions: actions, onSelected: onSelected),
            ],
          ),
        );
      },
    );
  }
}
