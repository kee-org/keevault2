// The read-only "Passkey" section of the entry editor. It shows the site, the username and the creation date of the
// passkey that the entry holds, and offers to remove it. The private key is never read here. Removing is an edit like
// any other: it is written when the entry is saved, and the history keeps the previous values.
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jiffy/jiffy.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/model/entry.dart';
import 'package:keevault/widgets/dialog_utils.dart';
import 'package:material_ui/material_ui.dart';

class EntryPasskeySection extends StatelessWidget {
  const EntryPasskeySection({super.key, required this.passkey});

  final PasskeySummary passkey;

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    final created = passkey.created;
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(str.passkeySectionTitle, style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(str.passkeyExplainer),
          const SizedBox(height: 8),
          _PasskeyRow(label: str.passkeyRelyingParty, value: passkey.rpId ?? str.passkeyNotSet),
          _PasskeyRow(
            label: str.passkeyUserName,
            value: passkey.userName.isEmpty ? str.passkeyNotSet : passkey.userName,
          ),
          if (created != null) _PasskeyRow(label: str.detCreated, value: Jiffy.parseFromDateTime(created).yMMMMEEEEd),
          const SizedBox(height: 8),
          if (passkey.siteUnknown) ...[
            Text(str.passkeySiteUnknownNotice, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 8),
          ],
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (passkey.siteUnknown)
                OutlinedButton.icon(
                  icon: const Icon(Icons.restore),
                  label: Text(str.passkeySiteUnknownRestore),
                  onPressed: () => BlocProvider.of<EntryCubit>(context).restorePasskeySiteMarker(),
                ),
              OutlinedButton.icon(
                icon: const Icon(Icons.key_off),
                label: Text(str.passkeyRemove),
                onPressed: () => _confirmRemove(context),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _confirmRemove(BuildContext context) async {
    final str = S.of(context);
    final confirmed = await DialogUtils.showConfirmDialog(
      context: context,
      params: ConfirmDialogParams(
        title: str.passkeyRemoveConfirmTitle,
        content: str.passkeyRemoveConfirmBody,
        positiveButtonText: str.passkeyRemoveAction,
        negativeButtonText: str.alertCancel,
      ),
    );
    if (confirmed && context.mounted) {
      BlocProvider.of<EntryCubit>(context).removePasskey();
    }
  }
}

class _PasskeyRow extends StatelessWidget {
  const _PasskeyRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.bodySmall),
          Text(value),
        ],
      ),
    );
  }
}
