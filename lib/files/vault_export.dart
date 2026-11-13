import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:keevault/config/platform.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/logging/logger.dart';
import 'package:keevault/widgets/dialog_utils.dart';
import 'package:material_ui/material_ui.dart';

import '../cubit/account_cubit.dart';
import '../cubit/app_settings_cubit.dart';
import '../generated/l10n.dart';
import '../permissions.dart';
import 'file_exporter.dart';

/// Exports the open vault as a KDBX file, after confirming if there are unsaved changes. Used by the import/export
/// screen, the settings screen and the free vault backup reminder. Returns true if a file was written or a download started.
Future<bool> exportOpenVault(BuildContext context, VaultLoaded state) async {
  final str = S.of(context);
  final sm = ScaffoldMessenger.of(context);

  final EntryState entryState = BlocProvider.of<EntryCubit>(context).state;
  final loadedState = entryState is EntryLoaded ? entryState : null;
  final bool entryBeingEdited = loadedState?.entry.isDirty ?? false;
  if (state.vault.files.current.isDirty || entryBeingEdited) {
    l.i('Vault is dirty before an export');
    if (!await DialogUtils.showConfirmDialog(
      context: context,
      params: ConfirmDialogParams(
        title: str.export,
        content: str.exportDirtyFileWarning,
        negativeButtonText: str.cancelExportOrImport(str.export.toLowerCase()),
        positiveButtonText: str.exportAnyway,
      ),
    )) {
      return false;
    }
  }
  if (!context.mounted) {
    return false;
  }
  try {
    final outputFilename = await FileExporter.instance.saveFile(
      data: state.vault.files.remoteMergeTargetLocked.kdbxBytes,
      fileName: 'kee-vault-export-${DateTime.now().millisecondsSinceEpoch}.kdbx',
    );
    if (outputFilename == null) {
      l.d('File system integration reports that the export was cancelled.');
      return false;
    }
    l.i('Exported vault to $outputFilename');
    if (KeeVaultPlatform.isWeb && context.mounted && BlocProvider.of<AccountCubit>(context).state is AccountLocalOnly) {
      await BlocProvider.of<AppSettingsCubit>(context).freeVaultExported();
    }
    sm.showSnackBar(
      SnackBar(
        content: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [Text(FileExporter.instance.isDownload ? str.downloadStarted : str.exported)],
        ),
        duration: Duration(seconds: 3),
      ),
    );
    return true;
  } on Exception catch (e, st) {
    l.e('Export failed', error: e, stackTrace: st);
    if (e is PlatformException) {
      if (e.code == 'read_external_storage_denied' && context.mounted) {
        alertUserToPermissionsProblem(context, 'export');
        return false;
      }
    }
    if (context.mounted) {
      await DialogUtils.showErrorDialog(context, str.exportError, str.exportErrorDetails);
    } else {
      l.w('context was destroyed so could not notify user of previous error');
    }
    return false;
  }
}
