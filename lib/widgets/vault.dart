import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:keevault/config/app.dart';
import 'package:keevault/config/routes.dart';
import 'package:keevault/cubit/account_cubit.dart';
import 'package:keevault/cubit/app_settings_cubit.dart';
import 'package:keevault/cubit/autofill_cubit.dart';
import 'package:keevault/cubit/filter_cubit.dart';
import 'package:keevault/password_mismatch_recovery_situation.dart';
import 'package:keevault/vault_backend/exceptions.dart';
import 'package:keevault/widgets/vault_password_credentials.dart';

import '../config/platform.dart';
import '../cubit/kv1_welcome_cubit.dart';
import '../cubit/vault_cubit.dart';
import '../generated/l10n.dart';
import '../logging/logger.dart';
import 'coloured_safe_area_widget.dart';
import 'autofill_help_overlay.dart';
import 'autofill_save.dart';
import 'bottom.dart';
import 'entry_filters.dart';
import 'entry_list.dart';
import 'free_vault_backup_reminder.dart';
import 'kv1_recovery.dart';
import 'kv1_welcome.dart';
import 'intro_vault_summary.dart';
import 'layout/adaptive_vault_layout.dart';
import 'new_entry_button.dart';
import 'vault_top.dart';

class VaultWidget extends StatefulWidget {
  const VaultWidget({super.key});

  @override
  State<VaultWidget> createState() => _VaultWidgetState();
}

class _VaultWidgetState extends State<VaultWidget> with WidgetsBindingObserver {
  late Timer _timer;

  Future<void> _refresh() async {
    final user = BlocProvider.of<AccountCubit>(context).currentUserIfKnown;
    if (user == null) {
      return;
    }
    final AutofillState autofillState = BlocProvider.of<AutofillCubit>(context).state;
    if (autofillState is AutofillModeActive) {
      l.t('Skip refresh due to state: ${autofillState.runtimeType}');
      return;
    }
    await BlocProvider.of<VaultCubit>(context).refresh(user);
  }

  Future<void> _refreshAuthenticate(String password) async {
    final user = BlocProvider.of<AccountCubit>(context).currentUser;
    final VaultState vaultState = BlocProvider.of<VaultCubit>(context).state;
    PasswordMismatchRecoverySituation recovery = PasswordMismatchRecoverySituation.none;
    if (vaultState is VaultRefreshCredentialsRequired) {
      recovery = vaultState.recovery;
    }
    await BlocProvider.of<VaultCubit>(context).refresh(user, overridePasswordRemote: password, recovery: recovery);
  }

  Future<void> _uploadAuthenticate(String password) async {
    final user = BlocProvider.of<AccountCubit>(context).currentUser;
    final VaultState vaultState = BlocProvider.of<VaultCubit>(context).state;
    if (vaultState is VaultUploadCredentialsRequired) {
      await BlocProvider.of<VaultCubit>(context)
          .upload(user, vaultState.vault, overridePasswordRemote: password, recovery: vaultState.recovery);
    }
  }

  @override
  void initState() {
    _timer = Timer.periodic(Duration(minutes: 1), (timer) async {
      await _refresh();
    });

    WidgetsBinding.instance.addObserver(this);
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) async => await autofillMergeIfRequired(onlyIfAttemptAlreadyDue: true),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);

    if (state == AppLifecycleState.resumed) {
      unawaited(autofillMergeIfRequired(onlyIfAttemptAlreadyDue: false));
    }
  }

  Future<void> autofillMergeIfRequired({required bool onlyIfAttemptAlreadyDue}) async {
    if (KeeVaultPlatform.isIOS) {
      l.t('checking if autofill merge required. $onlyIfAttemptAlreadyDue');
      final user = BlocProvider.of<AccountCubit>(context).currentUserIfKnown;
      await BlocProvider.of<VaultCubit>(context).autofillMerge(user, onlyIfAttemptAlreadyDue: onlyIfAttemptAlreadyDue);
    }
  }

  @override
  void deactivate() {
    super.deactivate();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer.cancel();
    super.dispose();
  }

  Widget buildAuthRequest(VaultState state, S str) {
    if (state is VaultUploadCredentialsRequired) {
      return VaultPasswordCredentialsWidget(
        reason: str.reenterYourPassword,
        onSubmit: _uploadAuthenticate,
        showError: state.causedByInteraction,
      );
    } else if (state is VaultRefreshCredentialsRequired) {
      return VaultPasswordCredentialsWidget(
        reason: str.reenterYourPassword,
        onSubmit: _refreshAuthenticate,
        showError: state.causedByInteraction,
      );
    }
    throw KeeException('Invalid buildAuthRequest state: ${state.runtimeType}');
  }

  @override
  Widget build(BuildContext context) => Kv1WelcomeListener(child: Kv1RecoveryListener(child: _buildVault(context)));

  Widget _buildVault(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    return BlocConsumer<AutofillCubit, AutofillState>(
      builder: (context, autofillState) {
        return BlocConsumer<VaultCubit, VaultState>(
          buildWhen: (previous, current) => current is VaultLoaded,
          builder: (context, state) {
            if (state is VaultRefreshCredentialsRequired || state is VaultUploadCredentialsRequired) {
              return ColouredSafeArea(
                child: Scaffold(
                  appBar: AppBar(
                    backgroundColor: theme.scaffoldBackgroundColor,
                    title: vaultLogo(context),
                    centerTitle: true,
                    toolbarHeight: vaultLogoToolbarHeight(context),
                  ),
                  body: Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[buildAuthRequest(state, str)],
                    ),
                  ),
                ),
              );
            } else if (state is VaultLoaded) {
              if (autofillState is AutofillSaving) {
                // A new request always gets a new screen (and so new values) even if the previous one is still showing
                return AutofillSaveWidget(key: ValueKey(autofillState.requestId));
              } else {
                final scaffold = Scaffold(
                  appBar: vaultTopBarWidget(context),
                  body: Column(
                    children: [
                      Expanded(child: _MainLayer(child: EntryListWidget())),
                      // With the keyboard up (searching, say) the bottom bar and its Save Vault button are hidden
                      SaveVaultAboveKeyboard(keyboardVisible: MediaQuery.of(context).viewInsets.bottom > 0),
                    ],
                  ),
                  drawer: Drawer(
                    width: MediaQuery.of(context).size.width * 0.88,
                    child: SafeArea(child: EntryFilters()),
                  ),
                  bottomNavigationBar: BottomBarWidget(
                    () => toggleBottomDrawerVisibility(context),
                    fabLabel: autofillState is AutofillRequested ? null : S.of(context).newEntryShort,
                  ),
                  floatingActionButton: NewEntryButton(currentFile: state.vault.files.current),
                  floatingActionButtonLocation: FloatingActionButtonLocation.endDocked,
                );
                if (autofillState is AutofillRequested) {
                  // System back declines the request explicitly, in the same way as the Cancel button
                  return PopScope(
                    canPop: false,
                    onPopInvokedWithResult: (didPop, _) {
                      if (!didPop) unawaited(BlocProvider.of<AutofillCubit>(context).cancelFill());
                    },
                    child: AutofillHelpOverlay(child: scaffold),
                  );
                }
                // Narrow windows get exactly the screen above; wider ones get the list and the entry side by side
                return AdaptiveVaultLayout(
                  compact: scaffold,
                  // The wide layouts have their own introduction (WideVaultIntro) that points at their own arrangement
                  listPane: _MainLayer(showIntro: false, child: EntryListWidget(wide: true)),
                );
              }
            } else {
              return Text('Invalid Vault state');
            }
          },
          listener: (context, state) async {
            if (state is! VaultLoaded && state is! VaultImporting) {
              BlocProvider.of<FilterCubit>(context).reset();
              await AppConfig.router.navigateTo(context, Routes.root, clearStack: true);
            } else if (state is VaultBackgroundError) {
              if (state.toast) {
                final vaultCubit = BlocProvider.of<VaultCubit>(context);
                final accountCubit = BlocProvider.of<AccountCubit>(context);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(state.message),
                    duration: Duration(seconds: state.retryable ? 20 : 8),
                    action: state.retryable
                        ? SnackBarAction(
                            label: str.tryAgain,
                            onPressed: () => unawaited(vaultCubit.retrySync(accountCubit.currentUserIfKnown)),
                          )
                        : null,
                  ),
                );
              }
            }
          },
        );
      },
      listener: (BuildContext context, AutofillState state) {
        if (state is AutofillSaving) {
          l.d('Popping until top level reached');
          AppConfig.navigatorKey.currentState?.popUntil((r) {
            return r.isFirst;
          });
        }
      },
    );
  }
}

class _MainLayer extends StatelessWidget {
  const _MainLayer({required this.child, this.showIntro = true});

  final Widget child;

  /// Whether to show the introduction to the phone screen above the list
  final bool showIntro;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AppSettingsCubit, AppSettingsState>(
      builder: (context, appSettingsState) {
        final theme = Theme.of(context);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (KeeVaultPlatform.isWeb) const FreeVaultBackupReminder(),
            const Kv1RecoveryBanner(),
            if (showIntro && !(appSettingsState as AppSettingsBasic).introShownVaultSummary)
              // Waits for the welcome that a returning Kee Vault 1 user sees first (Kv1WelcomeListener)
              BlocBuilder<Kv1WelcomeCubit, Kv1WelcomeState>(
                builder: (context, welcome) =>
                    kv1WelcomeBlocksIntro(welcome) ? const SizedBox.shrink() : IntroVaultSummaryWidget(theme: theme),
              ),
            Expanded(child: child),
          ],
        );
      },
    );
  }
}
