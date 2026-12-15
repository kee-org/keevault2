import 'package:animations/animations.dart';
import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/cubit/autocomplete_cubit.dart';
import 'package:keevault/cubit/autofill_cubit.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/filter_cubit.dart';
import 'package:keevault/extension_methods.dart';
import 'package:keevault/widgets/in_app_messenger.dart';

import '../cubit/account_cubit.dart';
import '../cubit/interaction_cubit.dart';
import '../cubit/vault_cubit.dart';
import '../generated/l10n.dart';

import 'entry.dart';

class NewEntryButton extends StatelessWidget {
  final KdbxFile currentFile;

  const NewEntryButton({super.key, required this.currentFile});
  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    return BlocBuilder<AutofillCubit, AutofillState>(
      builder: (context, autoFillState) {
        if (autoFillState is! AutofillRequested) {
          return Visibility(
            visible: MediaQuery.of(context).viewInsets.bottom <= 0.0,
            child: OpenContainer<bool>(
              key: ValueKey('new entry screen'),
              tappable: false,
              closedShape: StadiumBorder(),
              closedElevation: 0,
              closedColor: Colors.transparent,
              transitionType: ContainerTransitionType.fade,
              transitionDuration: const Duration(milliseconds: 300),
              openBuilder: (context, close) {
                return EntryWidget(
                  savingViaAutofill: false,
                  key: ValueKey('details'),
                  endEditing: (bool keepChanges) {
                    close(returnValue: keepChanges);
                  },
                  allCustomIcons: currentFile.body.meta.customIcons.map(
                    (key, value) => MapEntry(
                      value,
                      Image.memory(value.data, fit: BoxFit.contain, filterQuality: FilterQuality.low),
                    ),
                  ),
                  revertTo: (int index) {},
                  deleteAt: (int index) {},
                );
              },
              onClosed: (bool? keepChanges) async {
                final entryCubit = BlocProvider.of<EntryCubit>(context);
                final iam = InAppMessengerWidget.of(context);
                final entryState = entryCubit.state;
                // The vault was closed (locked or signed out) while the editor was open, which discarded the entry
                if (entryState is! EntryLoaded) return;
                final entry = entryState.entry;
                // Not [currentFile]: a save while the editor was open can have replaced the vault with a merged copy
                final file = BlocProvider.of<VaultCubit>(context).currentVaultFile?.files.current ?? currentFile;
                if ((keepChanges == null || keepChanges) && entry.isDirty) {
                  entryCubit.endCreating(file);
                  final filterCubit = BlocProvider.of<FilterCubit>(context);
                  final autocompleteCubit = BlocProvider.of<AutocompleteCubit>(context);
                  await BlocProvider.of<InteractionCubit>(context).entrySaved();
                  await iam.showIfAppropriate(InAppMessageTrigger.entryChanged);
                  autocompleteCubit.addUsername(
                    entry.fields.firstWhereOrNull((e) => e.key == KdbxKeyCommon.USER_NAME)?.textValue.trim() ?? '',
                  );
                  filterCubit.reFilter(file.trimmedTags, file.body.rootGroup);
                } else {
                  entryCubit.endCreating(null);
                  final vaultCubit = BlocProvider.of<VaultCubit>(context);
                  await vaultCubit.applyPendingChangesIfSafe(BlocProvider.of<AccountCubit>(context).currentUserIfKnown);
                  await iam.showIfAppropriate(InAppMessageTrigger.entryUnchanged);
                }
              },
              closedBuilder: (context, open) {
                return FloatingActionButton.extended(
                  tooltip: str.createNewEntry,
                  onPressed: () {
                    FocusScope.of(context).unfocus();
                    BlocProvider.of<EntryCubit>(context).startCreating(currentFile);
                    open();
                  },
                  icon: Icon(Icons.add),
                  label: Text(str.newEntryShort),
                );
              },
            ),
          );
        }
        return SizedBox();
      },
    );
  }
}
