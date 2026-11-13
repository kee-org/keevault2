import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class SearchIntent extends Intent {
  const SearchIntent();
}

class NewEntryIntent extends Intent {
  const NewEntryIntent();
}

class SaveIntent extends Intent {
  const SaveIntent();
}

class LockIntent extends Intent {
  const LockIntent();
}

class CopyUsernameIntent extends Intent {
  const CopyUsernameIntent();
}

class CopyPasswordIntent extends Intent {
  const CopyPasswordIntent();
}

class CopyTotpIntent extends Intent {
  const CopyTotpIntent();
}

class EditEntryIntent extends Intent {
  const EditEntryIntent();
}

class DeleteEntryIntent extends Intent {
  const DeleteEntryIntent();
}

class SettingsIntent extends Intent {
  const SettingsIntent();
}

class NextEntryIntent extends Intent {
  const NextEntryIntent();
}

class PreviousEntryIntent extends Intent {
  const PreviousEntryIntent();
}

class OpenEntryIntent extends Intent {
  const OpenEntryIntent();
}

class BackOutIntent extends Intent {
  const BackOutIntent();
}

/// Whether a text field has the keyboard focus, in which case plain keys such as Delete and the arrows belong to it.
bool isEditingText() {
  final focusContext = FocusManager.instance.primaryFocus?.context;
  return focusContext?.findAncestorWidgetOfExactType<EditableText>() != null;
}

/// Whether the focused text field has selected text, in which case Ctrl/Cmd+C is the ordinary "copy" of that text.
bool hasTextSelection() {
  final focusContext = FocusManager.instance.primaryFocus?.context;
  final editable = focusContext?.findAncestorStateOfType<EditableTextState>();
  return editable != null && !editable.widget.controller.selection.isCollapsed;
}

/// Keyboard shortcuts of the wide vault layout: Cmd on macOS and Ctrl elsewhere for the letters, plain keys for the
/// rest. The actions are supplied by the layout with an [Actions] widget.
class AppShortcuts extends StatelessWidget {
  const AppShortcuts({super.key, required this.child, this.macOS});

  final Widget child;

  /// Overrides platform detection, for tests
  final bool? macOS;

  static Map<ShortcutActivator, Intent> bindings({required bool macOS}) {
    SingleActivator letter(LogicalKeyboardKey key, {bool shift = false}) =>
        SingleActivator(key, meta: macOS, control: !macOS, shift: shift);
    return {
      letter(LogicalKeyboardKey.keyF): const SearchIntent(),
      letter(LogicalKeyboardKey.keyN): const NewEntryIntent(),
      letter(LogicalKeyboardKey.keyS): const SaveIntent(),
      letter(LogicalKeyboardKey.keyL): const LockIntent(),
      letter(LogicalKeyboardKey.keyB): const CopyUsernameIntent(),
      letter(LogicalKeyboardKey.keyC): const CopyPasswordIntent(),
      letter(LogicalKeyboardKey.keyC, shift: true): const CopyTotpIntent(),
      letter(LogicalKeyboardKey.keyE): const EditEntryIntent(),
      letter(LogicalKeyboardKey.comma): const SettingsIntent(),
      const SingleActivator(LogicalKeyboardKey.delete): const DeleteEntryIntent(),
      const SingleActivator(LogicalKeyboardKey.arrowDown): const NextEntryIntent(),
      const SingleActivator(LogicalKeyboardKey.arrowUp): const PreviousEntryIntent(),
      const SingleActivator(LogicalKeyboardKey.enter): const OpenEntryIntent(),
      const SingleActivator(LogicalKeyboardKey.escape): const BackOutIntent(),
    };
  }

  @override
  Widget build(BuildContext context) {
    return Shortcuts(
      shortcuts: bindings(macOS: macOS ?? defaultTargetPlatform == TargetPlatform.macOS),
      child: child,
    );
  }
}

/// An [Action] that can be switched off for a moment, in which case the key press carries on to whatever else wants it
/// (typically a text field).
class GuardedAction<T extends Intent> extends CallbackAction<T> {
  GuardedAction({required super.onInvoke, required this.enabled});

  final bool Function() enabled;

  @override
  bool isEnabled(T intent) => enabled();
}
