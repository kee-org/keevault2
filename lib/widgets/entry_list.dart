import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/cubit/autocomplete_cubit.dart';
import 'package:keevault/cubit/autofill_cubit.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/filter_cubit.dart';
import 'package:keevault/cubit/sort_cubit.dart';
import 'package:keevault/logging/logger.dart';
import 'package:keevault/model/entry.dart';
import 'package:keevault/widgets/entry.dart';
import 'package:keevault/widgets/in_app_messenger.dart';
import 'package:keevault/autofill_matching.dart';
import 'package:keevault/widgets/autofill_match_badge.dart';
import 'package:keevault/widgets/autofill_target_card.dart';

import '../config/app.dart';
import '../config/routes.dart';
import '../cubit/account_cubit.dart';
import '../cubit/interaction_cubit.dart';
import '../cubit/vault_cubit.dart';

import 'package:animations/animations.dart';
import 'package:collection/collection.dart';

import 'loading_spinner.dart';

import 'package:keevault/extension_methods.dart';
import 'package:keevault/generated/l10n.dart';

import 'dialog_utils.dart';
import 'layout/entry_actions.dart';
import 'layout/entry_selection.dart';
import 'layout/vault_layout_controller.dart';

/// Rebuild the list only when the request or its matches change, not for every state change (e.g. the "also link" switch)
bool _autofillListNeedsRebuild(AutofillState previous, AutofillState current) {
  if (previous is AutofillRequested && current is AutofillRequested) {
    return previous.target != current.target || previous.matches != current.matches;
  }
  return previous.runtimeType != current.runtimeType;
}

class EntryListWidget extends StatelessWidget {
  const EntryListWidget({super.key, this.wide = false});

  /// In the wide layouts a tap selects the entry for the detail pane instead of opening it full screen
  final bool wide;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AutofillCubit, AutofillState>(
      buildWhen: _autofillListNeedsRebuild,
      builder: (context, autofillState) => BlocBuilder<SortCubit, SortState>(
        builder: (context, state) {
          final comparator = (state as SortedState).comparator;
          return BlocBuilder<FilterCubit, FilterState>(
            builder: (context, filterState) {
              final str = S.of(context);
              final List<Widget> listItems = [];
              listItems.add(EntryListHeaderWidget());

              if (filterState is FilterActive) {
                final filterCubit = BlocProvider.of<FilterCubit>(context);
                final vaultCubit = BlocProvider.of<VaultCubit>(context);
                final group = vaultCubit.findGroupByUuidOrRoot(filterState.groupUuid);
                final entries = filterState.includeChildGroups
                    ? group.getAllEntriesExceptBin().values
                    : group.entries.values;

                // This won't catch every case where there are no entries in the Vault
                // but will work for the most important (first-time view of a new KDBX file) and is fast.
                final emptyVault =
                    entries.isEmpty &&
                    filterState.groupUuid == filterState.rootGroupUuid &&
                    filterState.includeChildGroups;
                if (emptyVault) {
                  return Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(16.0),
                        child: Text(str.noEntriesCreateNewInstruction, style: Theme.of(context).textTheme.bodyLarge),
                      ),
                      OutlinedButton(
                        child: Text(str.import),
                        onPressed: () async => await AppConfig.router.navigateTo(context, Routes.importExport),
                      ),
                    ],
                  );
                }

                final sortedEntries = entries.where((entry) => filterCubit.entryMatches(entry)).sorted(comparator);

                if (autofillState is AutofillRequested) {
                  listItems.addAll(_buildAutofillSections(context, str, autofillState, sortedEntries));
                } else {
                  // Normal mode - just show all entries
                  if (wide) {
                    RepositoryProvider.of<VaultLayoutController>(context).visibleEntryUuids = [
                      for (final e in sortedEntries) e.uuid.uuid,
                    ];
                  }
                  listItems.addAll(sortedEntries.map((e) => EntryListItemWidget(uuid: e.uuid.uuid, wide: wide)));
                }
              }
              if (wide) return _WideEntryListView(children: listItems);
              return ListView(keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag, children: listItems);
            },
          );
        },
      ),
    );
  }

  List<Widget> _buildAutofillSections(
    BuildContext context,
    S str,
    AutofillRequested autofillState,
    List<KdbxEntry> sortedEntries,
  ) {
    final theme = Theme.of(context);
    final target = autofillState.target;
    final matches = autofillState.matches ?? AutofillMatches.empty;
    final targetName = target.displayName ?? str.autofillUnknownTarget;

    // Entries arrive in the user's sort order. Matches are then ordered by tier, keeping that order within a tier.
    final matchedEntries = sortedEntries.where((e) => matches[e.uuid.uuid] != null).toList();
    mergeSort(
      matchedEntries,
      compare: (a, b) => matches[a.uuid.uuid]!.tier.index.compareTo(matches[b.uuid.uuid]!.tier.index),
    );
    final otherEntries = sortedEntries.where((e) => matches[e.uuid.uuid] == null).toList();

    // Matched entries sit on a subtle accent tint; a Material (not a ColoredBox) keeps the tile's ink splash visible
    final matchTint = theme.colorScheme.primaryContainer.withValues(alpha: 0.25);

    final items = <Widget>[];
    if (matchedEntries.isNotEmpty) {
      items.add(
        _buildSectionHeader(
          theme,
          str.autofillMatchesHeader(targetName, matchedEntries.length),
          background: theme.colorScheme.primaryContainer,
          foreground: theme.colorScheme.onPrimaryContainer,
        ),
      );
      items.addAll(
        matchedEntries.map(
          (e) => Material(
            color: matchTint,
            child: EntryListItemWidget(uuid: e.uuid.uuid),
          ),
        ),
      );
      items.add(_buildSectionSeparator(theme));
    } else if (!matches.isEmpty) {
      items.add(_buildMutedLine(theme, str.autofillMatchesHiddenBySearch));
    } else {
      items.add(_buildMutedLine(theme, str.autofillNoMatches(targetName)));
      // e.g. a sign-in or payment frame inside the page the user thinks they are on
      final surroundingSite = target.surroundingSite;
      if (surroundingSite != null) {
        items.add(_buildMutedLine(theme, str.autofillEmbeddedSiteHint(targetName, surroundingSite)));
      }
    }

    if (otherEntries.isNotEmpty) {
      items.add(
        _buildSectionHeader(
          theme,
          str.autofillOtherEntries,
          helper: target.hasVerifiedSignal
              ? str.autofillOtherEntriesLinkedHint(targetName)
              : str.autofillOtherEntriesCautionHint(targetName),
          background: theme.colorScheme.surfaceContainerHighest,
          foreground: theme.colorScheme.onSurface,
        ),
      );
      items.addAll(otherEntries.map((e) => EntryListItemWidget(uuid: e.uuid.uuid)));
    }
    return items;
  }

  /// A full-width band that divides the autofill sections: [background] and [foreground] pick the accent
  Widget _buildSectionHeader(
    ThemeData theme,
    String title, {
    String? helper,
    required Color background,
    required Color foreground,
  }) {
    return Container(
      width: double.infinity,
      color: background,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700, color: foreground),
          ),
          if (helper != null)
            Text(helper, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ],
      ),
    );
  }

  Widget _buildMutedLine(ThemeData theme, String text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Text(text, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
    );
  }

  Widget _buildSectionSeparator(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Divider(thickness: 3, height: 1, color: theme.colorScheme.outline),
    );
  }
}

/// The target card and any warnings about it, shown above the list while choosing an entry to autofill
class EntryListHeaderWidget extends StatelessWidget {
  const EntryListHeaderWidget({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AutofillCubit, AutofillState>(
      builder: (context, state) {
        if (state is! AutofillRequested) return const SizedBox.shrink();
        return Column(
          children: [
            if (state.replyRefused)
              const AutofillReplyRefusedBanner(padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8)),
            AutofillTargetCard(state: state),
            AutofillConcernBanners(
              target: state.target,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
            ),
          ],
        );
      },
    );
  }
}

/// Why we are asking before filling [match] (a short name for analytics, then the dialog title and body): nothing
/// identified at all, a match only through a website the verified app hasn't been shown to own, or a target we
/// identified but couldn't verify.
(String, String, String) _fillConfirmation(S str, AutofillTarget target, AutofillMatch? match) {
  final app = target.app;
  if (app == null && target.web == null) {
    return ('noIdentity', str.autofillConfirmUnverifiedTitle, str.autofillConfirmUnverifiedBody);
  }
  if (target.hasVerifiedSignal && app != null) {
    final host = match?.matchedUrlHost ?? target.web?.domain.domain ?? '';
    return (
      'unverifiedSiteMatch',
      str.autofillConfirmUnverifiedTargetTitle,
      str.autofillConfirmUnverifiedSiteMatchBody(host, app.appId),
    );
  }
  return (
    'unverifiedTarget',
    str.autofillConfirmUnverifiedTargetTitle,
    str.autofillConfirmUnverifiedTargetBody(target.displayName ?? str.autofillUnknownTarget),
  );
}

/// A list with a scrollbar that is always visible, as mouse users expect
class _WideEntryListView extends StatefulWidget {
  const _WideEntryListView({required this.children});

  final List<Widget> children;

  @override
  State<_WideEntryListView> createState() => _WideEntryListViewState();
}

class _WideEntryListViewState extends State<_WideEntryListView> {
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scrollbar(
      controller: _scrollController,
      thumbVisibility: true,
      // Room to scroll the last entries clear of the new entry button that floats over the bottom of the list
      child: ListView(
        controller: _scrollController,
        padding: const EdgeInsets.only(bottom: 88),
        children: widget.children,
      ),
    );
  }
}

class EntryListItemWidget extends StatelessWidget {
  final String uuid;
  final bool wide;
  const EntryListItemWidget({super.key, required this.uuid, this.wide = false});

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    return BlocBuilder<VaultCubit, VaultState>(
      builder: (context, vaultState) {
        final loadedState = vaultState;
        if (loadedState is VaultLoaded) {
          final vaultCubit = BlocProvider.of<VaultCubit>(context);

          // Although we might move it to other groups, the reference to the underlying
          // kdbxentry never changes so we don't have to track it as state
          final entry = vaultCubit.findEntryByUuid(uuid);

          if (entry != null && vaultCubit.currentVaultFile != null) {
            var entryListItemVM = EntryListItemViewModel(entry);
            return BlocBuilder<AutofillCubit, AutofillState>(
              buildWhen: _autofillListNeedsRebuild,
              builder: (context, autoFillState) {
                if (autoFillState is AutofillRequested) {
                  final match = autoFillState.matches?[uuid];
                  return ListTile(
                    key: ValueKey('autofill$uuid'),
                    title: Text(entryListItemVM.label),
                    isThreeLine: true,
                    subtitle: Text('${entryListItemVM.username}\n${entryListItemVM.domain ?? ''}'),
                    leading: entryListItemVM.getIcon(32, Theme.of(context).brightness == Brightness.dark),
                    trailing: match != null ? AutofillMatchBadge(match: match, target: autoFillState.target) : null,
                    onTap: () async {
                      final navigator = Navigator.of(context);
                      final autofillCubit = BlocProvider.of<AutofillCubit>(context);
                      final target = autoFillState.target;
                      if (target.requiresConfirmationFor(match)) {
                        final (kind, title, body) = _fillConfirmation(str, target, match);
                        final confirmed = await DialogUtils.showConfirmDialog(
                          context: context,
                          params: ConfirmDialogParams(
                            title: title,
                            content: body,
                            details: AutofillConcernBanners(target: target),
                            positiveButtonText: str.alertOk,
                            negativeButtonText: str.alertCancel,
                          ),
                        );
                        autofillCubit.trackConfirmation(kind, confirmed);
                        if (!confirmed || !context.mounted) return;
                      }

                      // We may display a loading spinner if the autofill process takes
                      // long enough for the dialog to render but in many cases we'll
                      // be fast enough that it's won't finish animating in to view.
                      unawaited(
                        showDialog(
                          context: context,
                          barrierDismissible: false,
                          builder: (context) => PopScope(
                            canPop: false,
                            child: Center(
                              child: SizedBox(width: 48, height: 48, child: LoadingSpinner(tooltip: str.autofilling)),
                            ),
                          ),
                        ),
                      );

                      try {
                        // The switch can change after this tile was built so read the latest value
                        final latest = autofillCubit.state;
                        await autofillCubit.fillWithEntry(
                          entry,
                          vaultCubit,
                          linkUnverifiedDomain: latest is AutofillRequested && latest.linkUnverifiedDomain,
                        );
                      } finally {
                        // The plugin finishes the activity so this only clears the spinner if it is still alive
                        navigator.pop();
                      }
                    },
                  );
                } else if (wide) {
                  return _WideEntryTile(entry: entry, viewModel: entryListItemVM);
                } else {
                  return OpenContainer<bool>(
                    key: ValueKey(uuid),
                    tappable: false,
                    closedShape: RoundedRectangleBorder(),
                    closedElevation: 0,
                    closedColor: Colors.transparent,
                    transitionType: ContainerTransitionType.fade,
                    transitionDuration: const Duration(milliseconds: 300),
                    openBuilder: (context, close) => entryEditorPage(context, entry, close: close),
                    onClosed: (bool? keepChanges) => unawaited(finishEntryEditing(context, entry, keepChanges)),
                    closedBuilder: (context, open) {
                      final url = entryListItemVM.website;
                      return ListTile(
                        key: ValueKey('summary$uuid'),
                        title: Text(entryListItemVM.label),
                        isThreeLine: true,
                        subtitle: Text('${entryListItemVM.username}\n${entryListItemVM.domain ?? ''}'),
                        leading: entryListItemVM.getIcon(32, Theme.of(context).brightness == Brightness.dark),
                        trailing: url != null
                            ? IconButton(
                                icon: Icon(Icons.open_in_new),
                                onPressed: () async {
                                  await DialogUtils.openUrl(url);
                                },
                              )
                            : null,
                        onTap: () {
                          FocusScope.of(context).unfocus();
                          BlocProvider.of<EntryCubit>(context).startEditing(entry);
                          open();
                        },
                      );
                    },
                  );
                }
              },
            );
          }
        }
        return ListTile(
          title: Text(str.openError),
          subtitle: Text('Entry missing. Please close and re-launch the app.'),
        );
      },
    );
  }
}

/// A row of the list in the wide layouts: tapping selects it, right-clicking offers the common actions
class _WideEntryTile extends StatelessWidget {
  const _WideEntryTile({required this.entry, required this.viewModel});

  final KdbxEntry entry;
  final EntryListItemViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final url = viewModel.website;
    return BlocBuilder<EntryCubit, EntryState>(
      buildWhen: (previous, current) {
        String? uuidOf(EntryState s) => s is EntryLoaded ? s.entry.uuid?.uuid : null;
        return uuidOf(previous) != uuidOf(current);
      },
      builder: (context, entryState) {
        final selected = entryState is EntryLoaded && entryState.entry.uuid?.uuid == entry.uuid.uuid;
        return GestureDetector(
          onSecondaryTapDown: (details) =>
              unawaited(EntryActions.showContextMenu(context, entry, details.globalPosition)),
          child: ListTile(
            key: ValueKey('summary${entry.uuid.uuid}'),
            selected: selected,
            selectedTileColor: Theme.of(context).colorScheme.secondaryContainer,
            title: Text(viewModel.label),
            isThreeLine: true,
            subtitle: Text('${viewModel.username}\n${viewModel.domain ?? ''}'),
            leading: viewModel.getIcon(32, Theme.of(context).brightness == Brightness.dark),
            trailing: url != null
                ? IconButton(
                    icon: Icon(Icons.open_in_new),
                    tooltip: S.of(context).openInBrowser,
                    onPressed: () async => await DialogUtils.openUrl(url),
                  )
                : null,
            onTap: () => unawaited(EntrySelection(context).select(entry)),
          ),
        );
      },
    );
  }
}

/// The full screen entry editor. The compact vault list opens it on a tap (through an `OpenContainer`), and Kee's
/// `openEntry` opens it the same way, so the editor and its closing behaviour are defined once here.
Widget entryEditorPage(BuildContext context, KdbxEntry opened, {required CloseContainerActionCallback<bool> close}) {
  final vaultCubit = BlocProvider.of<VaultCubit>(context);
  // The entry as it is in the open vault now: a save while the editor is open can replace the vault with a merged copy
  KdbxEntry? current() => vaultCubit.currentVaultFile == null ? null : vaultCubit.findEntryByUuid(opened.uuid.uuid);
  return EntryWidget(
    savingViaAutofill: false,
    key: ValueKey('details'),
    endEditing: (bool keepChanges) {
      close(returnValue: keepChanges);
    },
    onDelete: () async {
      final entry = current();
      if (entry == null) {
        close(returnValue: false);
        return;
      }
      final permanent = entry.isDeletedPermanently;
      if (permanent) {
        // Moving to the bin can be reversed but this cannot, so make sure it was intended
        final str = S.of(context);
        final confirmed = await DialogUtils.showConfirmDialog(
          context: context,
          params: ConfirmDialogParams(
            content: str.confirmDeleteEntryPermanently,
            negativeButtonText: str.alertCancel,
            positiveButtonText: str.detDelEntryPerm,
          ),
        );
        if (!confirmed) return;
      }
      close(returnValue: false);
      entry.file!.deleteEntry(entry, permanent);
      vaultCubit.reemitLoadedState();
    },
    allCustomIcons: opened.file!.body.meta.customIcons.map(
      (key, value) => MapEntry(value, Image.memory(value.data, fit: BoxFit.contain, filterQuality: FilterQuality.low)),
    ),
    revertTo: (int index) {
      final entry = current();
      if (entry == null) {
        close(returnValue: false);
        return;
      }
      final entryCubit = BlocProvider.of<EntryCubit>(context);
      entryCubit.revertToHistoryEntry(entry, index);
      final filterCubit = BlocProvider.of<FilterCubit>(context);
      filterCubit.reFilter(entry.file!.trimmedTags, entry.file!.body.rootGroup);
      close(returnValue: false);
      //TODO:f: Maybe one day we can automatically reopen the container with the updated information?
      //   BlocProvider.of<EntryCubit>(context).startEditing(entry);
      // open();
    },
    deleteAt: (int index) {
      final entry = current() ?? opened;
      final entryCubit = BlocProvider.of<EntryCubit>(context);
      entryCubit.removeHistoryEntry(entry, index);
      final filterCubit = BlocProvider.of<FilterCubit>(context);
      filterCubit.reFilter(entry.file!.trimmedTags, entry.file!.body.rootGroup);
      close(returnValue: false);
    },
  );
}

/// What happens when the full screen entry editor closes. [keepChanges] is null when it was dismissed some other way
/// (the system back button), which keeps the changes like a save does.
Future<void> finishEntryEditing(BuildContext context, KdbxEntry opened, bool? keepChanges) async {
  if (!context.mounted) {
    l.e(
      "context not mounted so we can't tidy up or save the entry. Presumably something happened to make the underlying Vault go away, such as autofill save entry screen replacing the main vault.",
    );
    return;
  }
  final vaultCubit = BlocProvider.of<VaultCubit>(context);
  final entryCubit = BlocProvider.of<EntryCubit>(context);
  final iam = InAppMessengerWidget.of(context);
  final entryState = entryCubit.state;
  if (entryState is! EntryLoaded) {
    // The vault was closed (locked or signed out) while the editor was open, which discarded the entry
    l.d('Entry editor closed after its vault was closed');
    return;
  }
  // [opened] is the entry the editor was opened with. A save since then can have replaced the vault with a merged copy,
  // and if that deleted the entry its changes have nowhere to go.
  final entry = vaultCubit.currentVaultFile == null ? null : vaultCubit.findEntryByUuid(opened.uuid.uuid);
  if ((keepChanges == null || keepChanges) && entryState.entry.isDirty && entry != null) {
    entryCubit.endEditing(entry);
    final filterCubit = BlocProvider.of<FilterCubit>(context);
    final autocompleteCubit = BlocProvider.of<AutocompleteCubit>(context);
    await BlocProvider.of<InteractionCubit>(context).entrySaved();
    autocompleteCubit.addUsername(entry.getString(KdbxKeyCommon.USER_NAME)?.getText().trim() ?? '');
    await iam.showIfAppropriate(InAppMessageTrigger.entryChanged);
    filterCubit.reFilter(entry.file!.trimmedTags, entry.file!.body.rootGroup);
    //TODO:f: A separate cubit to track state of ELIVMs might provide better performance and scroll position stability than recreating them all from scratch every time we re-filter?
  } else {
    entryCubit.endEditing(null);
    await vaultCubit.applyPendingChangesIfSafe(BlocProvider.of<AccountCubit>(context).currentUserIfKnown);
    await iam.showIfAppropriate(InAppMessageTrigger.entryUnchanged);
  }
}
