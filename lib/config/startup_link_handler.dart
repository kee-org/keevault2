import 'dart:async';

import '../account/account_management_launcher.dart';
import '../cubit/account_cubit.dart';
import '../logging/logger.dart';
import '../vault_backend/user.dart';
import 'platform_capabilities.dart';
import 'routes.dart';
import 'startup_link.dart';

/// Carries out what a [StartupLink] asks for once the app has worked out who the user is.
class StartupLinkHandler {
  StartupLinkHandler({
    required this.accountCubit,
    required this.navigate,
    required this.showMessage,
    required this.openAccountManagement,
    required this.requestLocalOnly,
    this.waitLimit = const Duration(seconds: 15),
    this.signInLimit = const Duration(minutes: 30),
  });

  final AccountCubit accountCubit;

  /// Shows a route. Arguments are passed through `RouteSettings.arguments`.
  final Future<void> Function(String path, {Object? arguments}) navigate;

  /// Shows a short message to the user. Takes a key rather than text because the localisations are not available
  /// until the app has been built.
  final void Function(StartupLinkMessage message) showMessage;

  /// Opens the Chargebee portal in the same tab. Receives a signed-in user.
  final Future<void> Function(User user, AccountManagementDestination destination) openAccountManagement;

  /// Starts using Kee Vault without an account, as the "Use for free" button of the sign-in screen does
  final Future<void> Function() requestLocalOnly;

  /// How long to wait for the stored account to be looked up at startup
  final Duration waitLimit;

  /// How long a request to open the portal waits for the user to finish signing in
  final Duration signInLimit;

  StreamSubscription<AccountState>? _signInWatcher;
  Timer? _signInTimeout;

  Future<void> handle(StartupLink link) async {
    l.d('Handling startup link: $link');
    switch (link.destination) {
      case StartupDestination.resetPassword:
        await navigate(Routes.accountReset, arguments: link.prefillEmail ?? link.resetEmail);
      case StartupDestination.resetPasswordConfirm:
        final email = link.resetEmail;
        final token = link.resetAuthToken;
        if (email == null || token == null) {
          // A link cut short by an email client cannot work, so send the user to the start of the same process
          await navigate(Routes.accountReset, arguments: email ?? link.prefillEmail);
        } else {
          await navigate(Routes.accountResetConfirm, arguments: AccountResetConfirmArguments(email, token));
        }
      case StartupDestination.register:
        if (!PlatformCapabilities.current.registrationEnabled) return;
        if (await _waitForUnknownAccount()) {
          await navigate(Routes.createAccount, arguments: link.prefillEmail ?? '');
        }
      case StartupDestination.signin:
        if (await _waitForUnknownAccount()) {
          if (link.prefillEmail != null) {
            await accountCubit.startSignin(link.prefillEmail!);
          } else {
            accountCubit.preferSignIn();
          }
        }
      case StartupDestination.useWithoutAccount:
        if (await _waitForUnknownAccount()) await requestLocalOnly();
      case StartupDestination.manageAccount:
        await _manage(link, AccountManagementDestination.manageAccount);
      case StartupDestination.managePayment:
        await _manage(link, AccountManagementDestination.managePayment);
      case StartupDestination.demo:
        showMessage(StartupLinkMessage.demoUnavailable);
      case StartupDestination.verificationSuccess:
        showMessage(StartupLinkMessage.verificationSuccess);
      case StartupDestination.verificationFailure:
        showMessage(StartupLinkMessage.verificationFailure);
      case null:
        // Only an email address to fill in, which is useful on the sign-in page
        if (link.prefillEmail != null && await _waitForUnknownAccount()) {
          await accountCubit.startSignin(link.prefillEmail!);
        }
    }
  }

  /// True once the account state is settled and nobody is signed in or chosen yet
  Future<bool> _waitForUnknownAccount() async {
    final settled = await _settledState();
    return settled is AccountUnknown;
  }

  Future<AccountState?> _settledState() async {
    if (accountCubit.state is! AccountInitial) return accountCubit.state;
    try {
      return await accountCubit.stream.firstWhere((s) => s is! AccountInitial).timeout(waitLimit);
    } on TimeoutException {
      return null;
    }
  }

  Future<void> _manage(StartupLink link, AccountManagementDestination destination) async {
    final settled = await _settledState();
    if (settled == null) return;
    if (_hasPortalToken(settled)) {
      await openAccountManagement((settled as AccountChosen).user, destination);
      return;
    }
    // Sign in first (the destination is remembered), filling in the address from the link when we can
    showMessage(StartupLinkMessage.pleaseSignIn);
    _signInWatcher?.cancel().ignore();
    _signInTimeout?.cancel();
    _signInWatcher = accountCubit.stream.listen((state) {
      if (_hasPortalToken(state)) {
        _stopWatching();
        unawaited(openAccountManagement((state as AccountChosen).user, destination));
      }
    });
    _signInTimeout = Timer(signInLimit, _stopWatching);
    if (settled is AccountUnknown && link.prefillEmail != null) {
      await accountCubit.startSignin(link.prefillEmail!);
    }
  }

  void _stopWatching() {
    _signInTimeout?.cancel();
    _signInTimeout = null;
    _signInWatcher?.cancel().ignore();
    _signInWatcher = null;
  }

  /// A signed-in user, online (an offline sign-in has no tokens) and not part-way through changing email address
  bool _hasPortalToken(AccountState state) =>
      state is AccountAuthenticated &&
      state is! AccountEmailChangeRequested &&
      state is! AccountEmailNotVerified &&
      (state.user.tokens?.identity?.isNotEmpty ?? false);

  void dispose() => _stopWatching();
}

enum StartupLinkMessage { demoUnavailable, verificationSuccess, verificationFailure, pleaseSignIn }

class AccountResetConfirmArguments {
  const AccountResetConfirmArguments(this.email, this.authToken);
  final String email;

  /// A secret. Never log it.
  final String authToken;
}
