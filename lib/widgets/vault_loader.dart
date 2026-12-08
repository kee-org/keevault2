import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:keevault/config/app.dart';
import 'package:keevault/config/routes.dart';
import 'package:keevault/credentials/quick_unlocker.dart';
import 'package:keevault/cubit/autofill_cubit.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/cubit/filter_cubit.dart';
import 'package:keevault/device_approval/device_approval_payload.dart';
import 'package:keevault/device_approval/device_approval_relays.dart';
import 'package:keevault/vault_backend/user.dart';
import 'package:keevault/widgets/device_approval/device_approval_request_dialog.dart';
import 'package:keevault/widgets/vault_imported.dart';

import '../cubit/account_cubit.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../cubit/interaction_cubit.dart';
import '../cubit/vault_cubit.dart';

import 'package:kdbx/kdbx.dart';

import '../password_strength.dart';
import 'import_credentials.dart';
import 'layout/layout_class.dart';
import 'loading_spinner.dart';
import 'vault_work_indicator.dart';
import 'vault_password_credentials.dart';
import '../generated/l10n.dart';
import '../logging/logger.dart';

/// The heading above the password field of the locked vault. Wide windows (web and desktop) have room to say which
/// account's vault it is, so it includes the signed-in user's email address. Phones and narrow windows, and users with no
/// account (the free vault), keep the plain text. The address is shown only, never logged.
String unlockReason(BuildContext context) {
  final str = S.of(context);
  final email = BlocProvider.of<AccountCubit>(context).currentUserIfKnown?.email;
  return useWideChrome(context) && email != null && email.isNotEmpty
      ? str.unlockRequiredForAccount(email)
      : str.unlockRequired;
}

class VaultLoaderWidget extends StatefulWidget {
  const VaultLoaderWidget({super.key, this.passwordAttempt});

  /// Where the password last submitted here is kept, so that it is offered again if it is not accepted. The account
  /// page passes its own: a wrong password on the download screen goes back to that page's password screen, which
  /// offers it there. Without one, this widget keeps its own until it goes away.
  final PasswordAttempt? passwordAttempt;

  @override
  VaultLoaderState createState() => VaultLoaderState();
}

class VaultLoaderState extends State<VaultLoaderWidget> {
  late final PasswordAttempt _attempt = widget.passwordAttempt ?? PasswordAttempt();

  /// Whether this screen has already sent the user to the vault for the vault now loaded
  bool _navigatedToVault = false;

  @override
  void dispose() {
    // A shared attempt stays with its owner, who may need it next
    if (widget.passwordAttempt == null) _attempt.forget();
    super.dispose();
  }

  Future<void> _downloadAuthenticate(String password) async {
    _attempt.remember(password);
    final accountCubit = BlocProvider.of<AccountCubit>(context);
    final vaultCubit = BlocProvider.of<VaultCubit>(context);
    final AccountState state = accountCubit.state;
    User user;
    if (state is AccountIdentified) {
      user = await accountCubit.finishSignin(password);
    } else if (state is AccountChosen) {
      user = await accountCubit.fullSignin(password);
    } else {
      throw Exception('Account not chosen yet');
    }
    final latestState = accountCubit.state;

    if ((latestState is AccountAuthenticated &&
            latestState is! AccountEmailChangeRequested &&
            latestState is! AccountEmailNotVerified &&
            latestState is! AccountExpired) ||
        latestState is AccountAuthenticationBypassed) {
      // If user enters incorrect password when prompted after resubscribing following account expiry,
      // an error saying their account password is out of sync with the Kdbx may get thrown by download().
      // If they follow the suggested resolution of signing in again or kill the app first to do that,
      // it seems to resolve itself. In future would be good to get to the bottom of why that happens
      // and maybe workaround the issue in a neater way for the user.
      await vaultCubit.download(
        user,
        credentialsWithStrength: StrengthAssessedCredentials(ProtectedValue.fromString(password), user.emailParts),
      );
    }
  }

  Future<void> _localAuthenticate(String password) async {
    _attempt.remember(password);
    final AccountState state = BlocProvider.of<AccountCubit>(context).state;
    if (state is AccountChosen) {
      final protectedValue = ProtectedValue.fromString(password);
      await BlocProvider.of<VaultCubit>(context).openLocal(state.user, protectedValue);
    } else if (state is AccountLocalOnly) {
      final protectedValue = ProtectedValue.fromString(password);
      await BlocProvider.of<VaultCubit>(context).openLocal(null, protectedValue);
    }
  }

  Future<bool> _localAuthenticateWithStoredCreds() async {
    final AccountState state = BlocProvider.of<AccountCubit>(context).state;
    if (state is AccountChosen) {
      return await BlocProvider.of<VaultCubit>(context).openLocalWithQuickUnlock(state.user);
    } else if (state is AccountLocalOnly) {
      return await BlocProvider.of<VaultCubit>(context).openLocalWithQuickUnlock(null);
    }
    return false;
  }

  /// "Approve from your phone" for the locked vault of the signed-in account, or null where it is not offered.
  Future<void> Function()? _approveFromPhoneFor(AccountState state) {
    if (!PlatformCapabilities.current.supportsDeviceApprovalRequest || !DeviceApprovalRelays.instance.isEnabled) {
      return null;
    }
    if (state is! AccountChosen) return null;
    final user = state.user;
    final userId = user.id;
    final emailHashed = user.emailHashed;
    if (userId == null || userId.isEmpty || emailHashed == null || emailHashed.isEmpty) return null;
    return () => _approveFromPhone(user, userId, emailHashed);
  }

  /// Asks the phone for the sign-in and, if it approves, opens the local vault with the credentials it sends.
  Future<void> _approveFromPhone(User user, String userId, String emailHashed) async {
    final vaultCubit = BlocProvider.of<VaultCubit>(context);
    final payload = await showDialog<DeviceApprovalPayload>(
      context: context,
      barrierDismissible: false,
      builder: (_) => DeviceApprovalRequestDialog(emailHashed: emailHashed, expectedUserId: userId),
    );
    if (payload == null || !mounted) return;
    await vaultCubit.openLocalWithApprovedCredentials(user, payload);
  }

  Future<void> _remoteAuthenticate(String password) async {
    _attempt.remember(password);
    final AccountState accountState = BlocProvider.of<AccountCubit>(context).state;
    final VaultState vaultState = BlocProvider.of<VaultCubit>(context).state;
    if (accountState is AccountAuthenticated && vaultState is VaultRemoteFileCredentialsRequired) {
      await BlocProvider.of<VaultCubit>(context).changeLocalPasswordFromRemote(accountState.user, password);
    }
  }

  Future<void> _importAuthenticate(String password) async {
    _attempt.remember(password);
    final VaultState vaultState = BlocProvider.of<VaultCubit>(context).state;
    if (vaultState is VaultImportingCredentialsRequired) {
      await BlocProvider.of<VaultCubit>(context).importKdbx(
        vaultState.destination,
        vaultState.source,
        Credentials(ProtectedValue.fromString(password)),
        true,
        vaultState.manual,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final str = S.of(context);
    final theme = Theme.of(context);
    return BlocConsumer<VaultCubit, VaultState>(
      builder: (context, state) {
        if (state is VaultInitial || state is VaultLoaded) {
          // Initial rendering of Vault contents can take more than one frame so keep the
          // spinner until this wrapper widget is destroyed by navigation
          return LoadingSpinner(tooltip: str.loading);
        } else if (state is VaultDownloadCredentialsRequired) {
          return VaultPasswordCredentialsWidget(
            reason: unlockReason(context),
            onSubmit: _downloadAuthenticate,
            showError: state.causedByInteraction,
            failedPassword: _attempt.retryValue(failed: state.causedByInteraction),
          );
        } else if (state is VaultLocalFileCredentialsRequired) {
          return VaultPasswordCredentialsWidget(
            reason: unlockReason(context),
            onSubmit: _localAuthenticate,
            forceBiometric: _localAuthenticateWithStoredCreds,
            showError: state.causedByInteraction || state.quStatus == QUStatus.mapAvailable,
            quStatus: state.quStatus,
            failedPassword: _attempt.retryValue(failed: state.causedByInteraction),
            onApproveFromPhone: _approveFromPhoneFor(BlocProvider.of<AccountCubit>(context).state),
          );
        } else if (state is VaultRemoteFileCredentialsRequired) {
          return VaultPasswordCredentialsWidget(
            reason: unlockReason(context),
            onSubmit: _remoteAuthenticate,
            showError: state.causedByInteraction,
            failedPassword: _attempt.retryValue(failed: state.causedByInteraction),
          );
        } else if (state is VaultImportingCredentialsRequired) {
          return ImportCredentialsWidget(
            vaultState: state,
            submitPassword: _importAuthenticate,
            failedPassword: _attempt.retryValue(failed: state.causedByInteraction),
          );
        } else if (state is VaultError) {
          return Padding(
            padding: const EdgeInsets.all(16.0),
            child: Text('Error: ${state.message}', style: theme.textTheme.bodyLarge),
          );
        } else if (state is VaultDownloading) {
          return LoadingSpinner(tooltip: str.downloading);
        } else if (state is VaultOpening) {
          // Fills as the vault is read
          return const VaultOpeningIndicator();
        } else if (state is VaultCreating) {
          return LoadingSpinner(tooltip: str.creating);
        } else if (state is VaultImported) {
          return VaultImportedWidget();
        }
        return LoadingSpinner(tooltip: 'Unknown app state: ${state.toString()}');
      },
      listener: (context, state) async {
        // Once a password has been accepted (or the attempt has ended), there is nothing to try again
        if (state is VaultLoaded || state is VaultImported || state is VaultError) {
          _attempt.forget();
        }
        // Once the state becomes VaultLoaded we want to redirect to the main vault widget
        // (and thus clear the loading spinner that is rendering in this widget). This
        // can take a moment to complete and in the mean time we will typically have
        // changed state to VaultRefreshing and thus entered this listener function a
        // second time. To prevent wasted effort and duplicated metrics being recorded,
        // we take no action when in VaultRefreshing state. Perhaps we should have
        // exceptions for other states too but I'm yet to find any real-world need.
        // Opening a vault starts a refresh straight away, which ends with VaultLoaded again: when the server answers
        // before this screen's route has finished leaving (a few hundred ms), this listener would otherwise open the
        // vault screen a second time (the main screen slides up twice). Only a state that is not loaded at all (a
        // lock, an error, a password prompt) allows another navigation from this screen.
        if (state is! VaultLoaded) {
          _navigatedToVault = false;
        } else if (state is! VaultRefreshing && !_navigatedToVault) {
          _navigatedToVault = true;
          final AutofillState autofillState = BlocProvider.of<AutofillCubit>(context).state;
          final filterContext = BlocProvider.of<FilterCubit>(context);
          final interactionContext = BlocProvider.of<InteractionCubit>(context);
          if (autofillState is AutofillRequested && autofillState.enabled) {
            final autofillCubit = BlocProvider.of<AutofillCubit>(context);
            if (autofillState.target.excluded) {
              l.i('Requesting app is on our exclude list. We will decline this autofill request.');
              await autofillCubit.cancelFill();
              return;
            }
            autofillCubit.prepareMatches(state.vault);
          }
          filterContext.start(
            state.vault.files.current.body.rootGroup.uuid.uuid,
            Settings.getValue<bool>('expandGroups') ?? true,
          );
          await interactionContext.databaseOpened();
          // context my have become detached from widget tree by this point
          // but router requires we have it so have to use this hack.
          // The vault replaces every page, not only the top one: a page opened over this one while the vault was
          // opening (from the menu, or the create account page) would otherwise be replaced instead, leaving this
          // screen under the vault, where going back finds it showing a spinner for good.
          await AppConfig.router.navigateTo(AppConfig.navigatorKey.currentContext!, Routes.vault, clearStack: true);
        }
      },
    );
  }
}
