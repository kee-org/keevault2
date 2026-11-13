import 'package:flutter/widgets.dart';

/// State shared by the panes of the wide vault layout and the keyboard shortcuts that drive them.
class VaultLayoutController {
  final searchFocus = FocusNode(debugLabel: 'vault search');
  final detailScope = FocusScopeNode(debugLabel: 'entry details');

  /// Entries currently listed, in display order. Set by the list while it builds so the arrow keys can move through it.
  List<String> visibleEntryUuids = const [];

  /// Whether the permanent filters pane of the expanded layout is shown
  final filtersVisible = ValueNotifier<bool>(true);

  void toggleFilters() => filtersVisible.value = !filtersVisible.value;

  void dispose() {
    searchFocus.dispose();
    detailScope.dispose();
    filtersVisible.dispose();
  }
}
