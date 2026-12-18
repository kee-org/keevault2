import 'dart:async';

import 'package:fluro/fluro.dart';
import 'package:keevault/widgets/vault_loader.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/app.dart';
import '../config/routes.dart';
import '../cubit/account_cubit.dart';
import '../logging/logger.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../cubit/vault_cubit.dart';
import 'account_email_change.dart';
import 'account_email_not_verified.dart';
import 'account_expired.dart';
import 'kv1_welcome.dart';
import 'loading_spinner.dart';
import 'reset_account_prompt_dialog.dart';
import 'vault_account_credentials.dart';
import 'vault_local_password_create.dart';
import 'vault_password_credentials.dart';
import '../generated/l10n.dart';

/// "Use for free": opens the free vault on this device if there is one, otherwise asks for a password for a new one
Future<void> requestLocalOnlyUse(AccountCubit accountCubit, VaultCubit vaultCubit) async {
  if (await vaultCubit.localFreeKdbxExists()) {
    await accountCubit.confirmLocalOnly();
    await vaultCubit.startupFreeMode(null);
  } else {
    accountCubit.requestLocalOnly();
  }
}

class AccountWrapperWidget extends StatefulWidget {
  const AccountWrapperWidget({super.key});

  @override
  AccountWrapperState createState() => AccountWrapperState();
}

class AccountWrapperState extends State<AccountWrapperWidget> {
  /// The password last submitted on this page's password screen or on the vault loader's, which shares it
  final _passwordAttempt = PasswordAttempt();

  @override
  void dispose() {
    _passwordAttempt.forget();
    super.dispose();
  }

  Future<void> _initVault(String password) async {
    final accountCubit = BlocProvider.of<AccountCubit>(context);
    final vaultCubit = BlocProvider.of<VaultCubit>(context);
    if (accountCubit.state is AccountAuthenticating) {
      // A submit from a password screen that is about to be replaced by the progress indicator: the password
      // submitted first is already being checked.
      l.d('ignoring a password submitted while one is already being checked');
      return;
    }
    _passwordAttempt.remember(password);
    if (accountCubit.state is AccountIdentified) {
      final user = await accountCubit.finishSignin(password);

      if ((accountCubit.state is AccountAuthenticated &&
              accountCubit.state is! AccountEmailChangeRequested &&
              accountCubit.state is! AccountEmailNotVerified &&
              accountCubit.state is! AccountExpired) ||
          accountCubit.state is AccountAuthenticationBypassed) {
        // No point going through the startup process if the user has just ended up
        // back in Accountidentified state due to an incorrect password or their
        // account is expired, unverified or going through an email address change.
        await vaultCubit.startup(user, password);
      }
    } else {
      throw Exception('Account not identified yet');
    }
  }

  Future<void> _startSignin(String email) async {
    await BlocProvider.of<AccountCubit>(context).startSignin(email);
  }

  Future<void> _startRegistration(String email) async {
    await BlocProvider.of<AccountCubit>(context).startRegistration(email);
  }

  void _requestAccountReset(String? email) {
    unawaited(
      AppConfig.router.navigateTo(
        context,
        Routes.accountReset,
        routeSettings: RouteSettings(name: Routes.accountReset, arguments: email),
        transition: TransitionType.inFromRight,
      ),
    );
  }

  Future<void> _requestLocalOnly() =>
      requestLocalOnlyUse(BlocProvider.of<AccountCubit>(context), BlocProvider.of<VaultCubit>(context));

  void _cancelLocalOnlyRequest() {
    BlocProvider.of<AccountCubit>(context).cancelLocalOnlyRequest();
  }

  Future<void> _createLocalOnlyVault(String newPassword) async {
    final vaultCubit = BlocProvider.of<VaultCubit>(context);
    await BlocProvider.of<AccountCubit>(context).confirmLocalOnly();
    await vaultCubit.create(newPassword);
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('user.current.freeImportedAt');
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    return Column(
      children: [
        BlocConsumer<AccountCubit, AccountState>(
          builder: (context, state) {
            if (state is AccountInitial) {
              return LoadingSpinner(tooltip: str.loading);
            } else if (state is AccountUnknown) {
              return Column(
                children: [
                  const Kv1WelcomeSignInNotice(),
                  VaultAccountCredentialsWidget(
                    // A new widget when the preferred tab changes, so that it starts on that tab
                    key: ValueKey(state.preferSignIn),
                    preferSignIn: state.preferSignIn,
                    onSignInRequest: _startSignin,
                    onLocalOnlyRequested: _requestLocalOnly,
                    onRegisterRequest: _startRegistration,
                    onResetRequest: _requestAccountReset,
                  ),
                ],
              );
            } else if (state is AccountLocalOnlyRequested) {
              // System back (Android back gesture, browser back) returns to the sign in / free choice
              // instead of leaving the app, the same as the Back button.
              return PopScope(
                canPop: false,
                onPopInvokedWithResult: (bool didPop, Object? result) {
                  if (!didPop) _cancelLocalOnlyRequest();
                },
                child: VaultLocalOnlyCreateWidget(
                  onSubmit: _createLocalOnlyVault,
                  onCancel: _cancelLocalOnlyRequest,
                  showError: false,
                ),
              );
            } else if (state is AccountIdentifying) {
              return LoadingSpinner(tooltip: str.identifying);
            } else if (state is AccountIdentified) {
              return Column(
                children: [
                  const Kv1WelcomeSignInNotice(),
                  VaultPasswordCredentialsWidget(
                    reason: str.welcome_message(state.user.email ?? ''),
                    onSubmit: _initVault,
                    showError: state.causedByInteraction,
                    failedPassword: _passwordAttempt.retryValue(failed: state.causedByInteraction),
                  ),
                  Visibility(
                    visible: state.user.email?.isNotEmpty ?? false,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24.0),
                      child: TextButton(
                        onPressed: () async =>
                            await ResetAccountPromptDialog(emailAddress: state.user.email!).show(context),
                        child: Text(str.forgotPasswordOrCheckAccount, textAlign: TextAlign.center),
                      ),
                    ),
                  ),
                ],
              );
            } else if (state is AccountAuthenticating) {
              return LoadingSpinner(tooltip: str.authenticating);
            } else if (state is AccountExpired) {
              return AccountExpiredWidget(trialAvailable: state.trialAvailable);
            } else if (state is AccountEmailChangeRequested) {
              return AccountEmailChangeWidget();
            } else if (state is AccountEmailNotVerified) {
              return AccountEmailNotVerifiedWidget();
            } else if (state is AccountChosen || state is AccountLocalOnly) {
              return VaultLoaderWidget(passwordAttempt: _passwordAttempt);
            }
            return Text(str.vaultStatusUnknownState);
          },
          listenWhen: (prev, current) {
            if (current is AccountAuthenticated && prev is! AccountEmailNotVerified && prev is! AccountExpired) {
              return false;
            }
            return true;
          },
          listener: (context, state) async {
            // A different account, or a fresh sign in: an earlier attempt is not this one's
            if (state is AccountUnknown ||
                state is AccountLocalOnlyRequested ||
                (state is AccountIdentified && !state.causedByInteraction)) {
              _passwordAttempt.forget();
            }
            if (state is AccountError) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('account error')));
            } else if (state is AccountCreateRequested) {
              await AppConfig.router.navigateTo(
                context,
                Routes.createAccount,
                routeSettings: RouteSettings(name: Routes.createAccount, arguments: state.user.email ?? ''),
                transition: TransitionType.inFromRight,
              );
            } else if (state is AccountAuthenticated && state is! AccountEmailChangeRequested) {
              final vaultCubit = BlocProvider.of<VaultCubit>(context);
              await vaultCubit.startup(state.user, null);
            }
          },
        ),
      ],
    );
  }
}
