import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:keevault/cubit/filter_cubit.dart';
import 'package:keevault/cubit/sort_cubit.dart';

import '../generated/l10n.dart';

/// The search field above the entry list. Its text is always the [FilterCubit]'s: the field is created again whenever
/// the screen around it changes shape (the wide layout's filters pane shown or hidden, a resize across a layout
/// breakpoint, a sync that asks for the password again), and an empty new field would leave the list filtered by text
/// that is no longer shown. A reset of the filter (locking the vault) empties the field in the same way.
class VaultSearchField extends StatefulWidget {
  const VaultSearchField({super.key, this.focusNode});

  /// Lets the wider layouts focus the field from a keyboard shortcut
  final FocusNode? focusNode;

  @override
  State<VaultSearchField> createState() => _VaultSearchFieldState();
}

class _VaultSearchFieldState extends State<VaultSearchField> {
  late final TextEditingController _controller;

  static String _textOf(FilterState state) => state is FilterActive ? state.text : '';

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: _textOf(BlocProvider.of<FilterCubit>(context).state));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    return BlocListener<FilterCubit, FilterState>(
      listenWhen: (previous, current) => _textOf(current) != _controller.text,
      listener: (context, state) {
        final text = _textOf(state);
        _controller.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
      },
      child: TextField(
        controller: _controller,
        focusNode: widget.focusNode,
        maxLength: null,
        minLines: 1,
        maxLines: 1,
        autocorrect: false,
        autofillHints: null,
        enableSuggestions: false,
        expands: false,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          suffixIcon: Icon(Icons.search, semanticLabel: 'search'),
          isDense: true,
          errorMaxLines: 0,
          helperMaxLines: 0,
          floatingLabelBehavior: FloatingLabelBehavior.never,
          filled: true,
          hintText: str.search,
          hintMaxLines: 1,
        ),
        onChanged: (String value) {
          BlocProvider.of<FilterCubit>(context).changeText(value);
        },
      ),
    );
  }
}

/// The entries of the sort menu, shared by the compact app bar and the toolbar of the wider layouts
List<PopupMenuEntry> buildSortMenuEntries(BuildContext context) {
  final str = S.of(context);
  final sortCubit = BlocProvider.of<SortCubit>(context);
  final currentMode = (sortCubit.state is SortedState) ? (sortCubit.state as SortedState).mode : null;
  final navigator = Navigator.of(context);
  return <PopupMenuEntry>[
    PopupMenuItem(
      child: ListTile(
        trailing: currentMode == SortMode.titleAsc ? Icon(Icons.done) : null,
        title: Text(str.sortTitle),
        onTap: () async {
          await sortCubit.reorder(SortMode.titleAsc);
          navigator.pop();
        },
      ),
    ),
    PopupMenuItem(
      child: ListTile(
        trailing: currentMode == SortMode.titleDesc ? Icon(Icons.done) : null,
        title: Text(str.sortTitleReversed),
        onTap: () async {
          await sortCubit.reorder(SortMode.titleDesc);
          navigator.pop();
        },
      ),
    ),
    PopupMenuItem(
      child: ListTile(
        trailing: currentMode == SortMode.modifiedDesc ? Icon(Icons.done) : null,
        title: Text(str.sortModified),
        onTap: () async {
          await sortCubit.reorder(SortMode.modifiedDesc);
          navigator.pop();
        },
      ),
    ),
    PopupMenuItem(
      child: ListTile(
        trailing: currentMode == SortMode.modifiedAsc ? Icon(Icons.done) : null,
        title: Text(str.sortModifiedReversed),
        onTap: () async {
          await sortCubit.reorder(SortMode.modifiedAsc);
          navigator.pop();
        },
      ),
    ),
    PopupMenuItem(
      child: ListTile(
        trailing: currentMode == SortMode.createdDesc ? Icon(Icons.done) : null,
        title: Text(str.sortCreated),
        onTap: () async {
          await sortCubit.reorder(SortMode.createdDesc);
          navigator.pop();
        },
      ),
    ),
    PopupMenuItem(
      child: ListTile(
        trailing: currentMode == SortMode.createdAsc ? Icon(Icons.done) : null,
        title: Text(str.sortCreatedReversed),
        onTap: () async {
          await sortCubit.reorder(SortMode.createdAsc);
          navigator.pop();
        },
      ),
    ),
  ];
}

/// The sort menu's button. It says what it is for: a popup menu button's own default tooltip is a generic "menu" one.
class VaultSortButton extends StatelessWidget {
  const VaultSortButton({super.key});

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton(
      icon: const Icon(Icons.sort),
      tooltip: S.of(context).sortEntries,
      itemBuilder: buildSortMenuEntries,
    );
  }
}

AppBar vaultTopBarWidget(BuildContext context) {
  final str = S.of(context);
  return AppBar(
    automaticallyImplyLeading: false,
    leading: ShowFilterWidget(str: str),
    actions: [const VaultSortButton()],
    titleSpacing: 8.0,
    title: VaultSearchField(),
    bottom: PreferredSize(
      preferredSize: Size.fromHeight(48.0),
      child: Builder(
        builder: (context) => VaultFilterDescription(
          onTap: () => Scaffold.of(context).openDrawer(),
          height: 48.0,
          horizontalPadding: 24.0,
        ),
      ),
    ),
  );
}

/// Says how the entry list is filtered ("Showing all entries", "Filtered by text and colour" ...). Tapping it shows the
/// filters.
class VaultFilterDescription extends StatelessWidget {
  const VaultFilterDescription({
    super.key,
    this.onTap,
    required this.height,
    required this.horizontalPadding,
    this.hideWhenUnfiltered = false,
  });

  /// Shows the filters, or null where they are already on screen
  final VoidCallback? onTap;
  final double height;
  final double horizontalPadding;

  /// Where the filters are already on screen, there is nothing to say while they show every entry
  final bool hideWhenUnfiltered;

  /// Whether [state] shows every entry
  static bool isUnfiltered(FilterState state) =>
      state is FilterActive &&
      state.text.isEmpty &&
      state.groupUuid == state.rootGroupUuid &&
      state.tags.isEmpty &&
      state.colors.isEmpty;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<FilterCubit, FilterState>(
      builder: (context, state) {
        if (hideWhenUnfiltered && isUnfiltered(state)) return const SizedBox.shrink();
        final theme = Theme.of(context);
        return Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
              child: Container(
                height: height,
                width: double.infinity,
                alignment: AlignmentDirectional.centerStart,
                child: DefaultTextStyle.merge(
                  style: TextStyle(color: theme.hintColor),
                  overflow: TextOverflow.ellipsis,
                  maxLines: 1,
                  child: Text(_generateTitle(context, state)),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

String _generateTitle(BuildContext context, FilterState state) {
  final str = S.of(context);

  if (state is FilterActive) {
    final bool text = state.text.isNotEmpty;
    final bool group = state.groupUuid != state.rootGroupUuid;
    final bool tag = state.tags.isNotEmpty;
    final bool color = state.colors.isNotEmpty;

    if (!text && !group && !tag && !color) {
      return str.showing_all_entries;
    } else {
      final criteria = [
        if (group) str.group,
        if (text) str.text.toLowerCase(),
        if (tag && state.tags.length > 1) str.labels.toLowerCase(),
        if (tag && state.tags.length == 1) str.label.toLowerCase(),
        if (color && state.colors.length > 1) str.colors.toLowerCase(),
        if (color && state.colors.length == 1) str.color.toLowerCase(),
      ];
      return str.filteredByCriteria(
        criteria.length > 2
            ? '${criteria.getRange(0, criteria.length - 1).join(', ')} and ${criteria.last}'
            : criteria.join(' and '),
      );
    }
  }
  return str.loading;
}

class ShowFilterWidget extends StatelessWidget {
  const ShowFilterWidget({super.key, required this.str});

  final S str;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: Icon(Icons.filter_alt),
      tooltip: str.filterTooltipClosed,
      onPressed: () => Scaffold.of(context).openDrawer(),
    );
  }
}
