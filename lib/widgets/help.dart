import 'dart:async';

import 'package:fluro/fluro.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:keevault/widgets/bottom.dart';
import 'package:matomo_tracker/matomo_tracker.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../app_package_info.dart';
import '../config/app.dart';
import '../config/environment_config.dart';
import '../config/routes.dart';
import '../cubit/account_cubit.dart';
import '../cubit/vault_cubit.dart';
import '../developer_mode.dart';
import '../generated/l10n.dart';

import 'coloured_safe_area_widget.dart';
import 'dialog_utils.dart';
import '../logging/logger.dart';

class HelpWidget extends StatefulWidget {
  const HelpWidget({super.key});

  @override
  State<HelpWidget> createState() => _HelpWidgetState();
}

class _HelpWidgetState extends State<HelpWidget> with TraceableClientMixin {
  @override
  String get actionName => widget.toStringShort();

  PackageInfo _packageInfo = PackageInfo(
    appName: 'Unknown',
    packageName: 'Unknown',
    version: 'Unknown',
    buildNumber: 'Unknown',
    buildSignature: 'Unknown',
  );

  @override
  void initState() {
    super.initState();
    unawaited(_initPackageInfo());
  }

  Future<void> _initPackageInfo() async {
    final info = await loadAppPackageInfo();
    if (mounted) {
      setState(() {
        _packageInfo = info;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final str = S.of(context);
    final lead = wideAppBarLeading(context);
    return ColouredSafeArea(
      child: Scaffold(
        key: widget.key,
        appBar: AppBar(leading: lead.leading, leadingWidth: lead.leadingWidth, title: Text(str.help)),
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
                    padding: const EdgeInsets.only(top: 8.0, bottom: 16.0),
                    child: Text('Documentation', style: theme.textTheme.titleLarge),
                  ),
                  Text(
                    "We have carefully designed Kee Vault so that the fastest way for you to work out how to use it should be discoverable directly within the app itself so don't be afraid to try ideas out yourself - you're probably right! For some of the more complex aspects of the app or Kee Vault service, we maintain a set of documents on our community forum.",
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8.0),
                    child: OutlinedButton(
                      onPressed: () async =>
                          await DialogUtils.openUrl('https://forum.kee.pm/tags/c/kee-vault/9/documentation'),
                      child: Text(str.viewDocumentation),
                    ),
                  ),
                  Divider(),
                  Padding(
                    padding: const EdgeInsets.only(top: 8.0, bottom: 16.0),
                    child: Text('Feedback and other support', style: theme.textTheme.titleLarge),
                  ),
                  Text(
                    "Something not quite right? Don't worry, our community forum will help you and you can start your own topic if you can't find what you need already.",
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8.0),
                    child: OutlinedButton(
                      onPressed: () async => await DialogUtils.openUrl('https://forum.kee.pm'),
                      child: Text(str.visitTheForum),
                    ),
                  ),
                  Divider(),
                  Padding(
                    padding: const EdgeInsets.only(top: 8.0, bottom: 16.0),
                    child: Text('Diagnostics', style: theme.textTheme.titleLarge),
                  ),
                  Text('Application name: ${EnvironmentConfig.diagnosticsAppName}'),
                  Text('Application version: ${_packageInfo.version}'),
                  BuildNumberText(buildNumber: _packageInfo.buildNumber),
                  Text('Package ID: ${_packageInfo.packageName}'),
                  if (EnvironmentConfig.webCompiler != null) Text('Web app mode: ${EnvironmentConfig.webCompiler}'),
                  Padding(
                    padding: const EdgeInsets.all(16.0),
                    child: OutlinedButton(
                      onPressed: () async =>
                          await AppConfig.router.navigateTo(AppConfig.navigatorKey.currentContext!, Routes.logger),
                      child: Text('Share / view logs'),
                    ),
                  ),
                  PendingUpdateErrorRecoveryWidget(theme: theme),
                  const _SupportMessagesSection(),
                ],
              ),
            ),
          ),
        ),
        bottomNavigationBar: mainBottomBar(context),
      ),
    );
  }
}

/// The build number in the diagnostics. Tapping it repeatedly turns on [DeveloperMode].
class BuildNumberText extends StatefulWidget {
  const BuildNumberText({super.key, required this.buildNumber});

  final String buildNumber;

  @override
  State<BuildNumberText> createState() => _BuildNumberTextState();
}

class _BuildNumberTextState extends State<BuildNumberText> {
  // Leaving the Help screen starts the count again
  int _taps = 0;

  void _onTap() {
    if (DeveloperMode.enabled.value) return;
    _taps++;
    if (_taps <= DeveloperMode.silentTaps) return;
    final str = S.of(context);
    final remaining = DeveloperMode.tapsToEnable - _taps;
    if (remaining == 0) {
      l.i('Developer mode enabled');
      DeveloperMode.enabled.value = true;
    }
    // Replaces the previous count at once, rather than queueing a message for every tap
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(remaining == 0 ? str.developerModeEnabled : str.developerModeTapsRemaining(remaining)),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(onTap: _onTap, child: Text('Build number: ${widget.buildNumber}'));
  }
}

class PendingUpdateErrorRecoveryWidget extends StatefulWidget {
  const PendingUpdateErrorRecoveryWidget({super.key, required this.theme});

  final ThemeData theme;

  @override
  State<PendingUpdateErrorRecoveryWidget> createState() => _PendingUpdateErrorRecoveryWidgetState();
}

class _PendingUpdateErrorRecoveryWidgetState extends State<PendingUpdateErrorRecoveryWidget> {
  bool? _errorAndPendingUpdateKdbxExists;

  @override
  void initState() {
    super.initState();
    unawaited(_detectPendingUpdateKdbx());
  }

  Future<void> _detectPendingUpdateKdbx() async {
    final accountCubit = BlocProvider.of<AccountCubit>(context);
    final currentUser = accountCubit.currentUserIfKnown;
    // Only bother if user is signed in account holder, not a free local only user
    // and if we might care whether the file exists or not
    final vaultCubit = BlocProvider.of<VaultCubit>(context);
    if (vaultCubit.state is! VaultError || accountCubit.state is AccountLocalOnly || currentUser == null) {
      setState(() {
        _errorAndPendingUpdateKdbxExists = false;
      });
      return;
    }
    final pendingUpdateKdbxExists = await vaultCubit.hasPendingUpdateFile(currentUser);
    setState(() {
      _errorAndPendingUpdateKdbxExists = pendingUpdateKdbxExists;
    });
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<VaultCubit, VaultState>(
      builder: (context, state) {
        final vc = BlocProvider.of<VaultCubit>(context);
        final ac = BlocProvider.of<AccountCubit>(context);
        final currentUser = ac.currentUserIfKnown;
        return Visibility(
          visible: _errorAndPendingUpdateKdbxExists ?? false,
          child: Column(
            children: [
              Divider(),
              Padding(
                padding: const EdgeInsets.only(top: 8.0, bottom: 16.0),
                child: Text('Error recovery', style: widget.theme.textTheme.titleLarge),
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 8.0),
                child: Text(
                  'There is a version of your Kee Vault pending merge with your current local version. This is a rare but expected behaviour in some cases of a failed download from the internet but once any fault with your device has been resolved, Kee Vault should automatically complete the merge when you sign-in to your Kee Vault.',
                ),
              ),
              Text(
                'If you are experiencing an error that prevents the opening of your Kee Vault because this downloaded data is in some way corrupt or incompatible with your Kee Vault on this device, the button below may help. If the underlying fault with the previous download attempt has not been resolved, the error may re-appear and in very rare circumstances you may lose data (e.g. during certain offline modifications across multiple devices).',
              ),
              Text(
                'Ensure you understand the cause of your error situation and the implications of clicking the button - we recommend discussing the problem in the community forum before taking any action.',
              ),
              Padding(
                padding: const EdgeInsets.all(16.0),
                child: FilledButton(
                  onPressed: () async {
                    final proceed = await DialogUtils.showConfirmDialog(
                      context: context,
                      params: ConfirmDialogParams(
                        content: 'If you delete this data we will attempt to re-download the latest version shortly after you next sign-in. After deleting this data, you must use your task manager to kill Kee Vault and then start it again (or restart your device if you are unsure how to do this). Ensure that you have resolved the underlying fault before proceeding (e.g. made more disk space available on your device or repaired the hardware fault on the device) and that you have a good network connection. Are you sure you want to delete the data?',
                        negativeButtonText: 'Keep',
                        positiveButtonText: 'Delete',
                        title: 'Delete version of your Kee Vault data that is pending merge',
                      ),
                    );
                    if (proceed) {
                      l.w('deletePendingUpdateFile');
                      await vc.deletePendingUpdateFile(currentUser!);
                      await _detectPendingUpdateKdbx();
                    }
                    l.i('deletePendingUpdateFile skipped by user');
                  },
                  style: FilledButton.styleFrom(backgroundColor: widget.theme.buttonTheme.colorScheme!.error),
                  child: Text('Delete pending Kee Vault data'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

enum _SupportGateChoice { forum, subscription, message }

class _SupportMessagesSection extends StatelessWidget {
  const _SupportMessagesSection();

  Future<void> _openGate(BuildContext context) async {
    final choice = await showDialog<_SupportGateChoice>(
      context: context,
      routeSettings: const RouteSettings(name: '/dialog/supportGate'),
      builder: (dialogContext) {
        final dialogStr = S.of(dialogContext);
        return AlertDialog(
          scrollable: true,
          title: Text(dialogStr.supportGateTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(dialogStr.supportGateForum),
              SizedBox(height: 12),
              Text(dialogStr.supportGateSubscription),
              SizedBox(height: 12),
              Text(dialogStr.supportGatePrivate),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(_SupportGateChoice.message),
              child: Text(dialogStr.supportGateContinue),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(_SupportGateChoice.subscription),
              child: Text(dialogStr.supportGateManageSubscription),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(_SupportGateChoice.forum),
              child: Text(dialogStr.visitTheForum),
            ),
          ],
        );
      },
    );
    if (choice == null || !context.mounted) {
      return;
    }
    switch (choice) {
      case _SupportGateChoice.forum:
        await DialogUtils.openUrl('https://forum.kee.pm');
      case _SupportGateChoice.subscription:
        await AppConfig.router.navigateTo(context, Routes.changeSubscription, transition: TransitionType.inFromRight);
      case _SupportGateChoice.message:
        await AppConfig.router.navigateTo(context, Routes.supportMessages, transition: TransitionType.inFromRight);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final str = S.of(context);
    // Locking the vault leaves the account signed in, so the messages are hidden while the vault is locked too
    final vaultState = context.watch<VaultCubit>().state;
    return BlocBuilder<AccountCubit, AccountState>(
      builder: (context, state) {
        if (!(state is AccountAuthenticated && state is! AccountEmailNotVerified) ||
            VaultCubit.isLockedState(vaultState)) {
          return const SizedBox.shrink();
        }
        return Column(
          children: [
            Divider(),
            Padding(
              padding: const EdgeInsets.only(top: 8.0, bottom: 16.0),
              child: Text(str.supportMessagesTitle, style: theme.textTheme.titleLarge),
            ),
            Text(str.supportMessagesHelpIntro),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8.0),
              child: OutlinedButton(
                onPressed: () async => await _openGate(context),
                child: Text(str.supportMessagesOpen),
              ),
            ),
          ],
        );
      },
    );
  }
}
