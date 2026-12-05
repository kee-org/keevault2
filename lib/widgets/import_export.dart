import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:jiffy/jiffy.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/config/app.dart';
import 'package:keevault/config/routes.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/locked_vault_file.dart';
import 'package:keevault/logging/logger.dart';
import 'package:keevault/config/platform.dart';
import 'package:keevault/widgets/bottom.dart';
import 'package:keevault/widgets/dialog_utils.dart';
import 'package:matomo_tracker/matomo_tracker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../cubit/account_cubit.dart';
import '../generated/l10n.dart';
import '../files/file_exporter.dart';
import '../files/vault_export.dart';
import '../permissions.dart';
import 'coloured_safe_area_widget.dart';
import 'import/import_sources.dart';
import 'vault_work_indicator.dart';

class ImportExportWidget extends StatefulWidget {
  const ImportExportWidget({super.key});

  @override
  State<ImportExportWidget> createState() => _ImportExportWidgetState();
}

class _ImportExportWidgetState extends State<ImportExportWidget> {
  bool? _localFreeKdbxExists;
  DateTime? _localFreeKdbxImportedAt;

  @override
  void initState() {
    super.initState();
    unawaited(_detectFreeKdbx());
  }

  Future<void> _detectFreeKdbx() async {
    // Only bother if user is signed in account holder, not a free local only user
    final vaultCubit = BlocProvider.of<VaultCubit>(context);
    if (BlocProvider.of<AccountCubit>(context).state is AccountLocalOnly) {
      setState(() {
        _localFreeKdbxExists = false;
      });
      return;
    }
    final localFreeKdbxExists = await vaultCubit.localFreeKdbxExists();
    final prefs = await SharedPreferences.getInstance();
    int? importedAt;
    DateTime? localFreeKdbxImportedAt;
    try {
      importedAt = prefs.getInt('user.current.freeImportedAt');
      localFreeKdbxImportedAt = importedAt != null ? DateTime.fromMillisecondsSinceEpoch(importedAt * 1000) : null;
    } on Exception {
      // no action required
    }
    setState(() {
      _localFreeKdbxExists = localFreeKdbxExists;
      _localFreeKdbxImportedAt = localFreeKdbxImportedAt;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final str = S.of(context);
    final timeOfDeath = (_localFreeKdbxImportedAt?.toLocal() ?? DateTime.now()).add(Duration(days: 90));
    final freeVaultWidgets = (_localFreeKdbxExists ?? false) && _localFreeKdbxImportedAt != null
        ? [
            Divider(),
            Padding(
              padding: const EdgeInsets.only(top: 8.0, bottom: 16.0),
              child: Text('Free Vault (local only)', style: theme.textTheme.headlineMedium),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 8.0, bottom: 16.0),
              child: Card(
                clipBehavior: Clip.antiAlias,
                elevation: 6,
                child: Column(
                  children: [
                    ListTile(
                      title: Text('We found an old Vault from the time when you were using Kee Vault as a free user.'),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(left: 16.0, right: 16.0, bottom: 16.0),
                      child: Text(
                        'It is due to be automatically destroyed soon after ${Jiffy.parseFromDateTime(timeOfDeath).yMMMMEEEEd} ${Jiffy.parseFromDateTime(timeOfDeath).jm}.',
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(left: 16.0, right: 16.0, bottom: 16.0),
                      child: Text(
                        'You can export it in KDBX format or force it to be destroyed immediately, only if you are certain that it contains no important information which has yet to be exported or imported into your current Vault.',
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(left: 16.0, right: 16.0, bottom: 16.0),
                      child: OverflowBar(
                        alignment: MainAxisAlignment.end,
                        spacing: 8.0,
                        children: [
                          FilledButton(onPressed: () => {_exportFreeKdbx(context)}, child: Text(str.export)),
                          FilledButton(
                            onPressed: () => {_deleteFreeKdbx(context)},
                            style: FilledButton.styleFrom(backgroundColor: theme.buttonTheme.colorScheme!.error),
                            child: Text(str.detDelEntryPerm),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ]
        : [];
    return TraceableWidget(
      actionName: 'ImportExport',
      child: BlocBuilder<VaultCubit, VaultState>(
        builder: (context, state) {
          final lead = wideAppBarLeading(context);
          return ColouredSafeArea(
            child: Scaffold(
              appBar: AppBar(leading: lead.leading, leadingWidth: lead.leadingWidth, title: Text(str.importExport)),
              body: SingleChildScrollView(
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: SafeArea(
                    top: false,
                    left: false,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8.0),
                          child: Text(str.keeVaultFormatExplainer),
                        ),
                        Divider(),
                        Padding(
                          padding: const EdgeInsets.only(top: 8.0, bottom: 16.0),
                          child: Text(str.import, style: theme.textTheme.headlineMedium),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 8.0, bottom: 16.0),
                          child: Card(
                            clipBehavior: Clip.antiAlias,
                            elevation: 6,
                            child: Column(
                              children: [
                                ListTile(title: Text(str.importKdbx)),
                                Padding(padding: const EdgeInsets.all(16.0), child: Text(str.willTrySamePasswordFirst)),
                                Padding(
                                  padding: const EdgeInsets.only(left: 16.0, right: 16.0, bottom: 16.0),
                                  child: OverflowBar(
                                    alignment: MainAxisAlignment.end,
                                    children: [
                                      FilledButton(
                                        onPressed: state is VaultLoaded ? () => {_import(context, state)} : null,
                                        child: Text(str.import),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Padding(padding: const EdgeInsets.only(bottom: 8.0), child: Text(str.importOtherInstructions1)),
                        Padding(
                          padding: const EdgeInsets.only(top: 8.0, bottom: 16.0),
                          child: Card(
                            clipBehavior: Clip.antiAlias,
                            elevation: 6,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                ListTile(
                                  title: Text(str.importFromAnotherApp),
                                  subtitle: Text(str.importFromAnotherAppSubtitle),
                                ),
                                for (final source in importSources)
                                  ListTile(
                                    title: Text(source.name(str)),
                                    subtitle: Text(source.subtitle(str)),
                                    trailing: FilledButton(
                                      onPressed: state is VaultLoaded ? () => _openImport(context, source) : null,
                                      child: Text(str.import),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        Padding(padding: const EdgeInsets.only(bottom: 8.0), child: Text(str.importOtherInstructions4)),
                        Divider(),
                        Padding(
                          padding: const EdgeInsets.only(top: 8.0, bottom: 16.0),
                          child: Text(str.export, style: theme.textTheme.headlineMedium),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(top: 8.0, bottom: 16.0),
                          child: Card(
                            clipBehavior: Clip.antiAlias,
                            elevation: 6,
                            child: Column(
                              children: [
                                ListTile(title: Text(str.importKdbx)),
                                Padding(
                                  padding: const EdgeInsets.all(16.0),
                                  child: Text(str.exportUsesCurrentPassword),
                                ),
                                Padding(
                                  padding: const EdgeInsets.only(left: 16.0, right: 16.0, bottom: 16.0),
                                  child: Text(str.rememberExportsDoNotUpdate),
                                ),
                                Padding(
                                  padding: const EdgeInsets.only(left: 16.0, right: 16.0, bottom: 16.0),
                                  child: OverflowBar(
                                    alignment: MainAxisAlignment.end,
                                    children: [
                                      FilledButton(
                                        onPressed: (state is VaultLoaded) ? () => {_export(context, state)} : null,
                                        child: Text(str.export),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        ...freeVaultWidgets,
                      ],
                    ),
                  ),
                ),
              ),
              bottomNavigationBar: mainBottomBar(context),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openImport(BuildContext context, ImportSource source) async {
    await AppConfig.router.navigateTo(context, Routes.importFormatPath(source.id));
  }

  Future<void> _import(BuildContext context, VaultLoaded vaultState) async {
    final str = S.of(context);
    final vaultCubit = BlocProvider.of<VaultCubit>(context);

    try {
      final result = await FilePicker.pickFile(
        type: FileType.any,
        //TODO:f: restrict to kdbx files when file picker library supports this
        //type: FileType.custom,
        //allowedExtensions: ['kdbx'],
      );
      final cleanupFuture = FilePicker.clearTemporaryFiles();

      final bytes = await result?.readAsBytes();
      if (bytes == null) {
        // User canceled the picker
        await cleanupFuture;
        return;
      }
      final extension = result?.extension;
      if (extension != 'kdbx') {
        l.w('${str.incorrectFile} ${str.selectKdbxFile}');
        if (context.mounted) {
          await DialogUtils.showErrorDialog(context, str.incorrectFile, str.selectKdbxFile);
        } else {
          l.w('context was destroyed so could not notify user of previous error');
        }
        await cleanupFuture;
        return;
      }
      final lockedSource = LockedVaultFile(
        bytes,
        DateTime.now(),
        vaultState.vault.files.current.credentials,
        null,
        null,
      );
      // The browser has no extra threads for the key derivation of older KDBX files so it can freeze the page for a
      // while. Make sure the user sees why before it starts.
      final navigator = KeeVaultPlatform.isWeb && context.mounted ? Navigator.of(context) : null;
      // The import ends by clearing the navigator's stack, which removes this dialog too, so a plain pop() afterwards
      // would pop a different route or fail an assertion. Remember the route and only remove it if it is still active.
      ModalRoute<void>? waitRoute;
      if (navigator != null && context.mounted) {
        unawaited(
          showDialog<void>(
            context: context,
            barrierDismissible: false,
            routeSettings: const RouteSettings(name: '/dialog/wait/import'),
            builder: (context) {
              waitRoute = ModalRoute.of(context) as ModalRoute<void>?;
              return PopScope(
                canPop: false,
                child: AlertDialog(
                  content: Row(
                    children: [
                      // Fills as the file is read and then imported
                      const SizedBox(width: 32, height: 32, child: VaultOpeningIndicator()),
                      const SizedBox(width: 24),
                      Flexible(child: Text(str.importMayTakeAWhile)),
                    ],
                  ),
                ),
              );
            },
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      try {
        await vaultCubit.importKdbx(
          vaultState.vault,
          lockedSource,
          vaultState.vault.files.current.credentials,
          false,
          true,
        );
      } finally {
        final route = waitRoute;
        if (navigator != null && navigator.mounted && route != null && route.isActive) {
          navigator.removeRoute(route);
        }
      }
      await cleanupFuture;
    } on KdbxUnsupportedException catch (e) {
      l.e('Import failed: $e');
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await DialogUtils.showErrorDialog(context, str.importError, str.importErrorKdbx + e.hint);
      });
    } on Exception catch (e, st) {
      l.e('Import failed: $e ; $st');
      if (e is PlatformException) {
        // Might not work for iOS since it's supposed to give implicit access
        // to storage without need for specific permissions
        if (e.code == 'read_external_storage_denied' && context.mounted) {
          alertUserToPermissionsProblem(context, 'import');
          return;
        }
      }
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await DialogUtils.showErrorDialog(context, str.importError, str.importErrorDetails);
      });
    }
  }

  Future<void> _export(BuildContext context, VaultLoaded state) => exportOpenVault(context, state);

  Future<void> _exportFreeKdbx(BuildContext context) async {
    final str = S.of(context);
    final sm = ScaffoldMessenger.of(context);
    final vaultCubit = BlocProvider.of<VaultCubit>(context);

    final bytes = await vaultCubit.loadFreeFileForExport();

    if (bytes == null) {
      sm.showSnackBar(
        SnackBar(
          content: Row(mainAxisAlignment: MainAxisAlignment.center, children: [Text(str.exportError)]),
          duration: Duration(seconds: 3),
        ),
      );
      return;
    }

    try {
      final outputFilename = await FileExporter.instance.saveFile(
        data: bytes,
        fileName: 'kee-vault-export-${DateTime.now().millisecondsSinceEpoch}.kdbx',
      );
      if (outputFilename == null) {
        l.d('File system integration reports that the export was cancelled.');
        return;
      }
      l.i('Exported vault to $outputFilename');
      sm.showSnackBar(
        SnackBar(
          content: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [Text(FileExporter.instance.isDownload ? str.downloadStarted : str.exported)],
          ),
          duration: Duration(seconds: 3),
        ),
      );
    } on Exception catch (e, st) {
      l.e('Export failed', error: e, stackTrace: st);
      if (e is PlatformException) {
        if (e.code == 'read_external_storage_denied' && context.mounted) {
          alertUserToPermissionsProblem(context, 'export');
          return;
        }
      }
      if (context.mounted) {
        await DialogUtils.showErrorDialog(context, str.exportError, str.exportErrorDetails);
      } else {
        l.w('context was destroyed so could not notify user of previous error');
      }
    }
  }

  Future<void> _deleteFreeKdbx(BuildContext context) async {
    final str = S.of(context);
    final sm = ScaffoldMessenger.of(context);
    final vaultCubit = BlocProvider.of<VaultCubit>(context);

    final deleted = await vaultCubit.forceLocalFreeFileDelete();

    if (!deleted) {
      sm.showSnackBar(
        SnackBar(
          content: Row(mainAxisAlignment: MainAxisAlignment.center, children: [Text(str.openError)]),
          duration: Duration(seconds: 3),
        ),
      );
      return;
    }
    sm.showSnackBar(
      SnackBar(
        content: Row(mainAxisAlignment: MainAxisAlignment.center, children: const [Text('Deleted')]),
        duration: Duration(seconds: 3),
      ),
    );
    setState(() {
      _localFreeKdbxExists = false;
      _localFreeKdbxImportedAt = null;
    });
  }
}
