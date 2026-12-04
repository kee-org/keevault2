import 'dart:async';

import 'package:fluro/fluro.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/config/app.dart';
import 'package:keevault/config/routes.dart';
import 'package:keevault/cubit/entry_cubit.dart';
import 'package:keevault/cubit/filter_cubit.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/desktop/window_controller.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/kprpc/kprpc_ui_delegate.dart';
import 'package:keevault/kprpc/service/vault_port.dart';
import 'package:keevault/kprpc/session/secure_session.dart';
import 'package:keevault/widgets/entry_list.dart';
import 'package:keevault/widgets/kee/kprpc_pairing_dialog.dart';
import 'package:keevault/widgets/layout/entry_selection.dart';
import 'package:keevault/widgets/layout/layout_class.dart';
import 'package:material_ui/material_ui.dart';

/// The user interface of the Kee connection (plan K2 step 4, K4 steps 3 and 5). The controller calls these methods
/// from whatever screen is showing, so they reach the app through [navigatorKey], as the update banner does.
///
/// Entries and groups are opened as the vault list opens them: a tap on the compact list opens the full screen editor,
/// and the wide layouts select the entry for the detail pane (see [useWideChrome]).
class KeeUiDelegate implements KprpcUiDelegate {
  KeeUiDelegate({required this.navigatorKey, this.window});

  final GlobalKey<NavigatorState> navigatorKey;

  /// The desktop window, brought to the front when Kee needs the user. Null on the web, where the controller asks the
  /// browser to bring the tab forward.
  final DesktopWindow? window;

  /// Entries whose problem has been shown this session. The service reports each problem once, so this only guards
  /// against a second report.
  final Set<String> _problemsShown = {};

  /// The full screen entry editor opened for Kee, while it is open (or still closing).
  Future<void>? _entryEditor;

  ScaffoldMessengerState? _bannerMessenger;
  StreamSubscription<VaultState>? _unlockWatch;

  /// The context below the app's navigator and scaffold messenger, or null when there is no screen.
  BuildContext? get _context {
    final context = navigatorKey.currentState?.overlay?.context;
    return context != null && context.mounted ? context : null;
  }

  @override
  void requestUnlock() {
    final context = _context;
    if (context == null) return;
    unawaited(window?.focus());
    final vault = BlocProvider.of<VaultCubit>(context);
    if (vault.state is VaultLoaded || _unlockWatch != null) return;
    final str = S.of(context);
    final messenger = _bannerMessenger = ScaffoldMessenger.of(context);
    messenger.showMaterialBanner(
      MaterialBanner(
        content: Text(str.keeUnlockBanner),
        actions: [TextButton(onPressed: _hideUnlockBanner, child: Text(str.alertOk.toUpperCase()))],
      ),
    );
    // The banner goes as soon as the vault is unlocked, however that happens.
    _unlockWatch = vault.stream.listen((state) {
      if (state is VaultLoaded) _hideUnlockBanner();
    });
  }

  void _hideUnlockBanner() {
    unawaited(_unlockWatch?.cancel());
    _unlockWatch = null;
    _bannerMessenger?.hideCurrentMaterialBanner();
    _bannerMessenger = null;
  }

  @override
  void focusApp() => unawaited(window?.focus());

  @override
  void openEntry(KdbxEntry entry) => unawaited(_openEntry(entry));

  Future<void> _openEntry(KdbxEntry entry) async {
    final context = _context;
    final navigator = navigatorKey.currentState;
    if (context == null || navigator == null) return;
    if (useWideChrome(context)) {
      _showVault(navigator);
      await EntrySelection(context).select(entry);
      return;
    }
    // Only one editor is open at a time. An open one is closed first, which saves its changes as closing it does.
    final previous = _entryEditor;
    if (previous != null) {
      _showVault(navigator);
      await previous;
    }
    if (!context.mounted) return;
    BlocProvider.of<EntryCubit>(context).startEditing(entry);
    final editor = _entryEditor = _runEntryEditor(navigator, context, entry);
    await editor;
  }

  Future<void> _runEntryEditor(NavigatorState navigator, BuildContext context, KdbxEntry entry) async {
    try {
      _showVault(navigator);
      final keepChanges = await navigator.push<bool>(
        MaterialPageRoute<bool>(
          builder: (routeContext) => entryEditorPage(
            routeContext,
            entry,
            close: ({bool? returnValue}) => Navigator.of(routeContext).pop(returnValue),
          ),
        ),
      );
      if (!context.mounted) return;
      await finishEntryEditing(context, entry, keepChanges);
    } finally {
      _entryEditor = null;
    }
  }

  @override
  void openGroup(KdbxGroup group) {
    final context = _context;
    final navigator = navigatorKey.currentState;
    if (context == null || navigator == null) return;
    final filterCubit = BlocProvider.of<FilterCubit>(context);
    if (filterCubit.state is! FilterActive) return;
    _showVault(navigator);
    filterCubit.changeGroup(group.uuid.uuid);
  }

  /// Closes the pages pushed over the vault screen (settings, the generator, ...), so that the list and the detail pane
  /// are what the user sees.
  void _showVault(NavigatorState navigator) => navigator.popUntil(ModalRoute.withName(Routes.vault));

  @override
  void notifyEntryProblem(String entryUuid, KprpcEntryProblem problem) {
    final context = _context;
    if (context == null || _problemsShown.contains(entryUuid)) return;
    final entry = BlocProvider.of<VaultCubit>(context).findEntryByUuid(entryUuid);
    if (entry == null) return;
    final str = S.of(context);
    final message = switch (problem) {
      KprpcEntryProblem.invalidRegex => str.keeProblemInvalidRegex(entry.label),
      KprpcEntryProblem.invalidConfiguration => str.keeProblemInvalidConfiguration(entry.label),
    };
    _problemsShown.add(entryUuid);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), duration: const Duration(seconds: 6)));
  }

  @override
  void showGenerator() {
    final context = _context;
    if (context == null) return;
    // The generator has a copy button when it is opened from the menu, which is what Kee asks for too.
    unawaited(AppConfig.router.navigateTo(context, Routes.passwordGenerator, transition: TransitionType.inFromRight));
  }

  @override
  Future<void> showPairing(KprpcPairingRequest request) {
    final context = _context;
    if (context == null || request.isFinished) {
      request.cancel();
      return request.done;
    }
    // The user has to type the code into Kee, so the window comes forward even when the vault is locked.
    unawaited(window?.focus());
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => KprpcPairingDialog(request: request),
    );
  }

  @override
  void reportPortConflict(int port) {
    final context = _context;
    if (context == null) return;
    final str = S.of(context);
    unawaited(
      showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(str.keePortConflictTitle),
          content: Text(str.keePortConflictBody(port)),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: Text(str.alertClose)),
            // The settings need an open vault, and this can be reported while it is locked
            if (BlocProvider.of<VaultCubit>(context).state is VaultLoaded)
              TextButton(
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                  if (BlocProvider.of<VaultCubit>(context).state is! VaultLoaded) return;
                  unawaited(AppConfig.router.navigateTo(context, Routes.settings));
                },
                child: Text(str.keeOpenSettings),
              ),
          ],
        ),
      ),
    );
  }

  @override
  void reportServerFailure() {
    final context = _context;
    if (context == null) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(S.of(context).keeServerFailed), duration: const Duration(seconds: 6)));
  }
}
