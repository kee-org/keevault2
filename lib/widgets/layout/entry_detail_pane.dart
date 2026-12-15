import 'package:flutter/semantics.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';

import '../../cubit/entry_cubit.dart';
import '../../cubit/filter_cubit.dart';
import '../../cubit/vault_cubit.dart';
import '../../extension_methods.dart';
import '../../generated/l10n.dart';
import '../entry.dart';
import 'entry_selection.dart';
import 'vault_layout_controller.dart';

/// The right-hand pane of the wide vault layout: the entry that is selected in the list, or a hint to select one.
class EntryDetailPane extends StatelessWidget {
  const EntryDetailPane({super.key});

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final controller = RepositoryProvider.of<VaultLayoutController>(context);
    return Semantics(
      container: true,
      label: str.entryDetailPane,
      sortKey: const OrdinalSortKey(2),
      child: FocusScope(
        node: controller.detailScope,
        child: BlocBuilder<EntryCubit, EntryState>(
          builder: (context, state) {
            if (state is! EntryLoaded) return const _EmptyDetail();
            final vaultCubit = BlocProvider.of<VaultCubit>(context);
            final file = vaultCubit.currentVaultFile?.files.current;
            if (file == null) return const _EmptyDetail();
            final uuid = state.entry.uuid?.uuid;
            final existing = uuid == null ? null : vaultCubit.findEntryByUuid(uuid);
            // Never show an entry from another vault (closing a vault clears the entry, so this is a second guard). The
            // file can be a newer copy of the same vault after a save, so vaults are compared by their root group.
            if (uuid != null && existing == null) return const _EmptyDetail();
            if (state.entry.group.file?.body.rootGroup.uuid != file.body.rootGroup.uuid) return const _EmptyDetail();
            return EntryWidget(
              embedded: true,
              // A different entry gets fresh widget state (scroll position, focus, controllers)
              key: ValueKey(uuid ?? 'new entry'),
              savingViaAutofill: false,
              endEditing: (bool keepChanges, {bool close = false}) =>
                  EntrySelection(context).finish(keepChanges, close: close),
              onDelete: existing == null ? null : () => EntrySelection(context).delete(existing),
              allCustomIcons: file.body.meta.customIcons.map(
                (key, value) =>
                    MapEntry(value, Image.memory(value.data, fit: BoxFit.contain, filterQuality: FilterQuality.low)),
              ),
              revertTo: (int index) {
                if (existing == null) return;
                BlocProvider.of<EntryCubit>(context).revertToHistoryEntry(existing, index);
                BlocProvider.of<FilterCubit>(context).reFilter(file.trimmedTags, file.body.rootGroup);
              },
              deleteAt: (int index) {},
            );
          },
        ),
      ),
    );
  }
}

class _EmptyDetail extends StatelessWidget {
  const _EmptyDetail();

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Image(image: const AssetImage('assets/vault_v.png'), excludeFromSemantics: true, height: 72),
            const SizedBox(height: 16),
            Text(str.selectAnEntry, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              str.selectAnEntryHint,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
