import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import '../../cubit/account_cubit.dart';
import '../../cubit/autocomplete_cubit.dart';
import '../../cubit/entry_cubit.dart';
import '../../cubit/filter_cubit.dart';
import '../../cubit/interaction_cubit.dart';
import '../../cubit/vault_cubit.dart';
import '../../extension_methods.dart';
import '../../generated/l10n.dart';
import '../dialog_utils.dart';
import '../in_app_messenger.dart';

/// Which entry the detail pane of the wide layout shows, and what happens to it when that changes.
///
/// The entry being shown is the one in [EntryCubit] (which already holds a single entry for editing), so there is no
/// separate selection state: selecting means starting to edit. Whatever was being edited is committed first, with the
/// same effects as closing the full-screen editor with the changes kept in the compact layout (`entry_list.dart` and
/// `new_entry_button.dart` `onClosed`).
class EntrySelection {
  EntrySelection(BuildContext context)
    : _context = context,
      _entryCubit = BlocProvider.of<EntryCubit>(context),
      _vaultCubit = BlocProvider.of<VaultCubit>(context),
      _filterCubit = BlocProvider.of<FilterCubit>(context),
      _autocompleteCubit = BlocProvider.of<AutocompleteCubit>(context),
      _interactionCubit = BlocProvider.of<InteractionCubit>(context),
      _accountCubit = BlocProvider.of<AccountCubit>(context),
      _iam = InAppMessengerWidget.of(context);

  final BuildContext _context;
  final EntryCubit _entryCubit;
  final VaultCubit _vaultCubit;
  final FilterCubit _filterCubit;
  final AutocompleteCubit _autocompleteCubit;
  final InteractionCubit _interactionCubit;
  final AccountCubit _accountCubit;
  final InAppMessengerWidget _iam;

  /// uuid of the entry in the detail pane, null when none or when it is a new entry that is not in the vault yet
  String? get selectedUuid {
    final state = _entryCubit.state;
    return state is EntryLoaded ? state.entry.uuid?.uuid : null;
  }

  bool get hasOpenEntry => _entryCubit.state is EntryLoaded;

  KdbxFile get _file => _vaultCubit.currentVaultFile!.files.current;

  /// Shows [entry] in the detail pane, committing changes to whatever was there before.
  Future<void> select(KdbxEntry entry) async {
    if (selectedUuid == entry.uuid.uuid) return;
    await commit();
    _entryCubit.startEditing(entry);
  }

  /// Shows an empty new entry
  Future<void> startNew() async {
    await commit();
    _entryCubit.startCreating(_file);
  }

  /// Applies the changes in the open entry (if any) and closes it. Returns the committed entry, if there was one.
  Future<KdbxEntry?> commit() async {
    final state = _entryCubit.state;
    if (state is! EntryLoaded) return null;
    final editing = state.entry;
    KdbxEntry? committed;
    if (editing.uuid == null) {
      if (editing.isDirty) {
        committed = _entryCubit.endCreating(_file);
      } else {
        _entryCubit.endCreating(null);
      }
    } else {
      final existing = _vaultCubit.findEntryByUuid(editing.uuid!.uuid);
      if (existing != null && editing.isDirty) {
        _entryCubit.endEditing(existing);
        committed = existing;
      } else {
        _entryCubit.endEditing(null);
      }
    }
    if (committed != null) {
      await _afterSaved(committed);
    } else {
      await _afterUnchanged();
    }
    return committed;
  }

  /// The detail pane's "end editing": [keepChanges] saves what was typed, otherwise it is thrown away. The entry stays in
  /// the pane after saving unless [close] is set.
  Future<void> finish(bool keepChanges, {bool close = false}) async {
    if (!keepChanges) {
      final state = _entryCubit.state;
      if (state is EntryLoaded && state.entry.uuid == null) {
        _entryCubit.endCreating(null);
      } else {
        _entryCubit.endEditing(null);
      }
      await _afterUnchanged();
      return;
    }
    final committed = await commit();
    if (committed != null && !close) _entryCubit.startEditing(committed);
  }

  /// Closes the open entry, first asking whether to keep unsaved changes
  Future<void> requestClose() async {
    final state = _entryCubit.state;
    if (state is! EntryLoaded) return;
    if (!state.entry.isDirty) {
      await finish(false);
      return;
    }
    final str = S.of(_context);
    final keep = await showDialog<bool>(
      routeSettings: const RouteSettings(),
      context: _context,
      builder: (context) => AlertDialog(
        title: Text(str.keep_your_changes_question),
        actions: <Widget>[
          OutlinedButton(onPressed: () => Navigator.of(context).pop(true), child: Text(str.keep.toUpperCase())),
          OutlinedButton(onPressed: () => Navigator.of(context).pop(false), child: Text(str.discard.toUpperCase())),
        ],
      ),
    );
    if (keep != null) await finish(keep, close: true);
  }

  /// Deletes [entry] after asking. Deleting what is open clears the detail pane.
  Future<void> delete(KdbxEntry entry) async {
    final str = S.of(_context);
    final permanent = entry.isDeletedPermanently;
    final confirmed = await DialogUtils.showConfirmDialog(
      context: _context,
      params: ConfirmDialogParams(
        content: permanent ? str.confirmDeleteEntryPermanently : str.confirmDeleteEntry,
        negativeButtonText: str.alertCancel,
        positiveButtonText: str.delete,
      ),
    );
    if (!confirmed) return;
    if (selectedUuid == entry.uuid.uuid) _entryCubit.endEditing(null);
    entry.file!.deleteEntry(entry, permanent);
    _vaultCubit.reemitLoadedState();
  }

  /// Discards an open entry that has not been added to the vault yet
  void discardNew() => _entryCubit.endCreating(null);

  Future<void> _afterSaved(KdbxEntry entry) async {
    await _interactionCubit.entrySaved();
    _autocompleteCubit.addUsername(entry.getString(KdbxKeyCommon.USER_NAME)?.getText().trim() ?? '');
    await _iam.showIfAppropriate(InAppMessageTrigger.entryChanged);
    _filterCubit.reFilter(entry.file!.trimmedTags, entry.file!.body.rootGroup);
  }

  Future<void> _afterUnchanged() async {
    await _vaultCubit.applyPendingChangesIfSafe(_accountCubit.currentUserIfKnown);
    await _iam.showIfAppropriate(InAppMessageTrigger.entryUnchanged);
  }
}
