import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/semantics.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../config/app.dart';
import '../../config/platform_capabilities.dart';
import '../../config/routes.dart';
import '../../cubit/account_cubit.dart';
import '../../cubit/app_settings_cubit.dart';
import '../../cubit/entry_cubit.dart';
import '../../cubit/kv1_welcome_cubit.dart';
import '../../cubit/vault_cubit.dart';
import '../../generated/l10n.dart';
import '../../shortcuts/app_shortcuts.dart';
import '../bottom.dart';
import '../dialog_utils.dart';
import '../entry_filters.dart';
import '../vault_top.dart';
import 'entry_actions.dart';
import 'entry_detail_pane.dart';
import 'entry_selection.dart';
import 'layout_class.dart';
import 'side_sheet.dart';
import 'vault_layout_controller.dart';
import 'wide_vault_intro.dart';

/// Chooses between the single pane vault screen that phones have always had ([compact], used untouched) and the wider
/// layouts: entry list and entry details side by side (medium), with the filters as a third pane when there is room
/// (expanded).
class AdaptiveVaultLayout extends StatelessWidget {
  const AdaptiveVaultLayout({
    super.key,
    required this.compact,
    required this.listPane,
    this.forceCompact = false,
    this.macOSMenu,
  });

  /// The vault screen for narrow windows
  final Widget compact;

  /// The entry list (with the introduction banner above it), as the wide layouts' middle pane
  final Widget listPane;

  /// For example while choosing an entry for Android autofill, which is always the single pane screen
  final bool forceCompact;

  /// Overrides platform detection of macOS for the menu bar, for tests
  final bool? macOSMenu;

  @override
  Widget build(BuildContext context) {
    if (forceCompact || !PlatformCapabilities.current.usesWideLayouts) return compact;
    final layoutClass = LayoutClass.forWidth(MediaQuery.sizeOf(context).width);
    if (!layoutClass.isWide) return compact;
    return _WideVaultLayout(layoutClass: layoutClass, listPane: listPane, macOSMenu: macOSMenu);
  }
}

class _WideVaultLayout extends StatefulWidget {
  const _WideVaultLayout({required this.layoutClass, required this.listPane, this.macOSMenu});

  final LayoutClass layoutClass;
  final Widget listPane;
  final bool? macOSMenu;

  @override
  State<_WideVaultLayout> createState() => _WideVaultLayoutState();
}

class _WideVaultLayoutState extends State<_WideVaultLayout> {
  final _controller = VaultLayoutController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _isMacOS => widget.macOSMenu ?? defaultTargetPlatform == TargetPlatform.macOS;

  @override
  Widget build(BuildContext context) {
    return RepositoryProvider.value(
      value: _controller,
      child: AppShortcuts(
        macOS: _isMacOS,
        child: Builder(
          // Actions run with a context below the controller and the Scaffold-less parts of the screen
          builder: (context) => Actions(
            actions: _actions(context),
            // Key events only reach shortcuts from a focused widget below them. The app clears focus when the user taps
            // an empty area, which leaves this scope focused, so the shortcuts keep working.
            child: FocusScope(
              autofocus: true,
              // The toolbar buttons and the menu bar invoke the actions above, so they need a context below them
              child: Builder(
                builder: (context) => _maybeMenuBar(context, FocusTraversalGroup(child: Builder(builder: _scaffold))),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static const _filtersPaneWidth = 280.0;

  Widget _scaffold(BuildContext context) {
    final expanded = widget.layoutClass == LayoutClass.expanded;
    final str = S.of(context);
    return ValueListenableBuilder<bool>(
      valueListenable: _controller.filtersVisible,
      builder: (context, filtersVisible, _) {
        final filtersPane = expanded && filtersVisible;
        final listWidth = expanded ? 400.0 : 360.0;
        // 1 is the divider
        final listRight = (filtersPane ? _filtersPaneWidth + 1 : 0) + listWidth;
        return Scaffold(
          appBar: AppBar(
            automaticallyImplyLeading: false,
            leadingWidth: 120,
            leading: Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // The menu slides in over the filters pane and the entry list rather than replacing the screen
                  IconButton(
                    icon: const Icon(Icons.menu),
                    tooltip: str.mainMenu,
                    onPressed: () => toggleBottomDrawerVisibility(context, showVaultActions: false),
                  ),
                  if (expanded)
                    IconButton(
                      icon: Icon(filtersVisible ? Icons.filter_alt : Icons.filter_alt_outlined),
                      tooltip: filtersVisible ? str.hideFilters : str.showFilters,
                      onPressed: _controller.toggleFilters,
                    )
                  else
                    IconButton(
                      icon: const Icon(Icons.filter_alt),
                      tooltip: str.filterTooltipClosed,
                      onPressed: () => _showFiltersSheet(context),
                    ),
                ],
              ),
            ),
            titleSpacing: 0,
            title: filtersPane ? null : const WideVaultIntroToolbarHint(),
            actions: _toolbarActions(context),
          ),
          body: Stack(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (filtersPane) ...[
                    SizedBox(
                      width: _filtersPaneWidth,
                      child: Semantics(
                        container: true,
                        label: str.filtersPane,
                        sortKey: const OrdinalSortKey(0),
                        child: const EntryFilters(permanent: true),
                      ),
                    ),
                    const VerticalDivider(width: 1),
                  ],
                  SizedBox(
                    width: listWidth,
                    child: Semantics(
                      container: true,
                      label: str.entryListPane,
                      sortKey: const OrdinalSortKey(1),
                      child: _listColumn(context, expanded: expanded, filtersPane: filtersPane),
                    ),
                  ),
                  const VerticalDivider(width: 1),
                  const Expanded(child: EntryDetailPane()),
                ],
              ),
              BlocBuilder<AppSettingsCubit, AppSettingsState>(
                builder: (context, state) =>
                    wideVaultIntroPending(state, welcomePending: context.watch<Kv1WelcomeCubit>().state.unlockPending)
                    ? Positioned.fill(
                        child: WideVaultIntro(
                          listRight: listRight,
                          filtersPaneWidth: filtersPane ? _filtersPaneWidth : null,
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        );
      },
    );
  }

  /// The search field and sort button above the entries, with the new entry button floating over their bottom right.
  /// Below the search field is what the list is filtered by: always while the filters are out of sight (hidden, or in a
  /// side sheet), and with the filters pane on screen only while it narrows the list.
  Widget _listColumn(BuildContext context, {required bool expanded, required bool filtersPane}) {
    final str = S.of(context);
    return Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 4, 4),
              child: Row(
                children: [
                  Expanded(child: VaultSearchField(focusNode: _controller.searchFocus)),
                  const SizedBox(width: 4),
                  const VaultSortButton(),
                ],
              ),
            ),
            VaultFilterDescription(
              height: 32,
              horizontalPadding: 20,
              hideWhenUnfiltered: filtersPane,
              onTap: filtersPane
                  ? null
                  : expanded
                  ? _controller.toggleFilters
                  : () => _showFiltersSheet(context),
            ),
            const SizedBox(height: 4),
            const Divider(height: 1),
            Expanded(child: widget.listPane),
          ],
        ),
        Positioned(
          right: 16,
          bottom: 16,
          child: FloatingActionButton.extended(
            heroTag: null,
            icon: const Icon(Icons.add),
            label: Text(str.newEntryShort),
            tooltip: str.createNewEntry,
            onPressed: () => Actions.invoke(context, const NewEntryIntent()),
          ),
        ),
      ],
    );
  }

  /// Without room for a permanent filters pane, the filters slide in from the left like the main menu does
  void _showFiltersSheet(BuildContext context) {
    final str = S.of(context);
    unawaited(showSideSheet(context, title: str.filtersPane, builder: (context) => const EntryFilters()));
  }

  List<Widget> _toolbarActions(BuildContext context) {
    final str = S.of(context);
    return [
      const VaultStatusIconWidget(),
      BlocBuilder<VaultCubit, VaultState>(
        builder: (context, vaultState) => BlocBuilder<EntryCubit, EntryState>(
          // Changes in an open entry count as unsaved too, so this follows both
          builder: (context, _) {
            // Changes merged from another device ("Save needed") are saved too
            final dirty =
                BlocProvider.of<VaultCubit>(context).hasUnsavedChanges ||
                (vaultState is VaultLoaded && vaultState.vault.hasPendingChanges);
            final saving = vaultState is VaultSaving && vaultState.locally;
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // An animation, so only while there is something to show
                if (showsSaveInProgress(vaultState)) const SaveInProgressIndicatorWidget(),
                // Nothing to offer when there is nothing to save
                if (dirty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: FilledButton.icon(
                      icon: const Icon(Icons.save),
                      label: Text(str.save.toUpperCase()),
                      onPressed: saving ? null : () => Actions.invoke(context, const SaveIntent()),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
      IconButton(
        icon: const Icon(Icons.lock),
        tooltip: str.lock,
        onPressed: () => Actions.invoke(context, const LockIntent()),
      ),
      const SizedBox(width: 4),
    ];
  }

  // Intents -> actions

  Map<Type, Action<Intent>> _actions(BuildContext context) {
    final entryCubit = BlocProvider.of<EntryCubit>(context);
    bool entryOpen() => entryCubit.state is EntryLoaded;
    bool notTyping() => !isEditingText();

    GuardedAction<T> guarded<T extends Intent>(bool Function() enabled, FutureOr<void> Function() run) =>
        GuardedAction<T>(enabled: enabled, onInvoke: (_) => unawaited(Future.sync(run)));

    return <Type, Action<Intent>>{
      SearchIntent: guarded<SearchIntent>(() => true, () => _controller.searchFocus.requestFocus()),
      NewEntryIntent: guarded<NewEntryIntent>(() => true, () => EntrySelection(context).startNew()),
      SaveIntent: guarded<SaveIntent>(() => true, () => _save(context)),
      LockIntent: guarded<LockIntent>(() => true, () => _lock(context)),
      CopyUsernameIntent: guarded<CopyUsernameIntent>(entryOpen, () {
        final values = EntryActions.openEntryValues(context);
        if (values != null) return EntryActions.copyUsername(context, values);
      }),
      // Ctrl/Cmd+C stays the ordinary copy while text is selected or nothing is open
      CopyPasswordIntent: guarded<CopyPasswordIntent>(() => entryOpen() && !hasTextSelection(), () {
        final values = EntryActions.openEntryValues(context);
        if (values != null) return EntryActions.copyPassword(context, values);
      }),
      CopyTotpIntent: guarded<CopyTotpIntent>(entryOpen, () {
        final values = EntryActions.openEntryValues(context);
        if (values != null) return EntryActions.copyTotp(context, values);
      }),
      EditEntryIntent: guarded<EditEntryIntent>(entryOpen, _focusDetails),
      OpenEntryIntent: guarded<OpenEntryIntent>(() => entryOpen() && notTyping(), _focusDetails),
      DeleteEntryIntent: guarded<DeleteEntryIntent>(() => entryOpen() && notTyping(), () => _deleteOpenEntry(context)),
      // This layout is only shown while the vault is open, but the settings must never open over a locked vault
      SettingsIntent: guarded<SettingsIntent>(
        () => BlocProvider.of<VaultCubit>(context).state is VaultLoaded,
        () => AppConfig.router.navigateTo(context, Routes.settings),
      ),
      NextEntryIntent: guarded<NextEntryIntent>(notTyping, () => _moveSelection(context, 1)),
      PreviousEntryIntent: guarded<PreviousEntryIntent>(notTyping, () => _moveSelection(context, -1)),
      BackOutIntent: guarded<BackOutIntent>(() => true, () async {
        if (entryOpen()) {
          await EntrySelection(context).requestClose();
        } else {
          FocusManager.instance.primaryFocus?.unfocus();
        }
      }),
    };
  }

  void _focusDetails() {
    _controller.detailScope.requestFocus();
    _controller.detailScope.nextFocus();
  }

  Future<void> _save(BuildContext context) async {
    final vaultCubit = BlocProvider.of<VaultCubit>(context);
    final accountCubit = BlocProvider.of<AccountCubit>(context);
    final entryCubit = BlocProvider.of<EntryCubit>(context);
    final selection = EntrySelection(context);
    final state = entryCubit.state;
    // Apply what has been typed into the open entry (it stays open) so that it is part of what is saved
    if (state is EntryLoaded && state.entry.isDirty) await selection.finish(true);
    final vaultState = vaultCubit.state;
    if (vaultState is VaultLoaded &&
        vaultState is! VaultSaving &&
        (vaultState.vault.files.current.isDirty || vaultState.vault.hasPendingChanges)) {
      await vaultCubit.saveFromUser(accountCubit.currentUserIfKnown);
    }
  }

  Future<void> _lock(BuildContext context) async {
    final vaultCubit = BlocProvider.of<VaultCubit>(context);
    final accountCubit = BlocProvider.of<AccountCubit>(context);
    final str = S.of(context);
    if (vaultCubit.hasUnsavedChanges) {
      final proceed = await DialogUtils.showConfirmDialog(
        context: context,
        params: ConfirmDialogParams(
          content: str.appCannotLock,
          negativeButtonText: str.alertNo,
          positiveButtonText: str.discardChanges,
        ),
      );
      if (!proceed) return;
    }
    vaultCubit.lock();
    await accountCubit.signout();
  }

  Future<void> _deleteOpenEntry(BuildContext context) async {
    final entryCubit = BlocProvider.of<EntryCubit>(context);
    final vaultCubit = BlocProvider.of<VaultCubit>(context);
    final selection = EntrySelection(context);
    final state = entryCubit.state;
    if (state is! EntryLoaded) return;
    final uuid = state.entry.uuid?.uuid;
    final existing = uuid == null ? null : vaultCubit.findEntryByUuid(uuid);
    if (existing == null) {
      selection.discardNew();
    } else {
      await selection.delete(existing);
    }
  }

  Future<void> _moveSelection(BuildContext context, int delta) async {
    final uuids = _controller.visibleEntryUuids;
    if (uuids.isEmpty) return;
    final selection = EntrySelection(context);
    final current = selection.selectedUuid;
    final index = current == null ? -1 : uuids.indexOf(current);
    final next = index < 0 ? (delta > 0 ? 0 : uuids.length - 1) : (index + delta).clamp(0, uuids.length - 1);
    final entry = BlocProvider.of<VaultCubit>(context).findEntryByUuid(uuids[next]);
    if (entry != null) await selection.select(entry);
  }

  // macOS menu bar (OS chrome rather than app design) wired to the same actions

  Widget _maybeMenuBar(BuildContext context, Widget child) {
    if (!_isMacOS) return child;
    final str = S.of(context);
    PlatformMenuItem item(String label, Intent intent, {SingleActivator? shortcut}) =>
        PlatformMenuItem(label: label, shortcut: shortcut, onSelected: () => Actions.maybeInvoke(context, intent));
    SingleActivator cmd(LogicalKeyboardKey key, {bool shift = false}) => SingleActivator(key, meta: true, shift: shift);
    // Items the system provides (About, Hide, Quit, window handling), only where this platform has them
    List<PlatformMenuItem> provided(List<PlatformProvidedMenuItemType> types) => [
      for (final type in types)
        if (PlatformProvidedMenuItem.hasMenu(type)) PlatformProvidedMenuItem(type: type),
    ];
    // A group may not be empty (tests and other hosts without the system items would otherwise assert)
    List<PlatformMenuItemGroup> group(List<PlatformMenuItem> members) => [
      if (members.isNotEmpty) PlatformMenuItemGroup(members: members),
    ];
    return PlatformMenuBar(
      menus: [
        // The first menu of a Flutter menu bar is the application menu: without it there would be no About, Hide or Quit
        // (Cmd+Q). Quit ends up in AppDelegate.applicationShouldTerminate, which hands it to the close handling in Dart.
        PlatformMenu(
          label: 'Kee Vault',
          menus: [
            ...group(provided([PlatformProvidedMenuItemType.about])),
            ...group([item(str.settings, const SettingsIntent(), shortcut: cmd(LogicalKeyboardKey.comma))]),
            ...group(
              provided([
                PlatformProvidedMenuItemType.hide,
                PlatformProvidedMenuItemType.hideOtherApplications,
                PlatformProvidedMenuItemType.showAllApplications,
              ]),
            ),
            ...group(provided([PlatformProvidedMenuItemType.quit])),
          ],
        ),
        PlatformMenu(
          label: str.menuVault,
          menus: [
            item(str.createNewEntry, const NewEntryIntent(), shortcut: cmd(LogicalKeyboardKey.keyN)),
            item(str.save, const SaveIntent(), shortcut: cmd(LogicalKeyboardKey.keyS)),
            item(str.lock, const LockIntent(), shortcut: cmd(LogicalKeyboardKey.keyL)),
          ],
        ),
        PlatformMenu(
          label: str.menuEntry,
          menus: [
            item(str.copyUsername, const CopyUsernameIntent(), shortcut: cmd(LogicalKeyboardKey.keyB)),
            item(str.copyPassword, const CopyPasswordIntent(), shortcut: cmd(LogicalKeyboardKey.keyC)),
            item(str.copyTotp, const CopyTotpIntent(), shortcut: cmd(LogicalKeyboardKey.keyC, shift: true)),
            item(str.editEntry, const EditEntryIntent(), shortcut: cmd(LogicalKeyboardKey.keyE)),
            item(str.delete, const DeleteEntryIntent()),
            item(str.search, const SearchIntent(), shortcut: cmd(LogicalKeyboardKey.keyF)),
          ],
        ),
        PlatformMenu(
          label: str.menuWindow,
          menus: provided([
            PlatformProvidedMenuItemType.minimizeWindow,
            PlatformProvidedMenuItemType.zoomWindow,
            PlatformProvidedMenuItemType.toggleFullScreen,
          ]),
        ),
      ],
      child: child,
    );
  }
}
