import 'dart:async';

import '../config/environment_config.dart';
import '../config/platform_capabilities.dart';
import '../logging/logger.dart';
import '../vault_backend/exceptions.dart';
import '../vault_backend/user.dart';
import '../vault_backend/user_service.dart';
import 'portal_window.dart';

enum AccountManagementDestination { manageAccount, managePayment }

enum AccountManagementOutcome {
  /// The portal was shown (in a tab or in the system browser)
  opened,

  /// Chargebee has no development environment
  notAvailableOnDev,

  /// The token refresh failed because the server could not be reached
  needsNetwork,

  /// The browser blocked the new tab
  popupBlocked,

  /// The vault is locked, so the portal is not opened even though the account may still be signed in
  vaultLocked,

  /// Anything else, including sign-in having expired
  failed,
}

/// Takes the user to the Chargebee customer portal at account.kee.pm, signed in with a single-use token from the
/// account service. This mirrors what the Kee Vault 1 web app does for its "manage account" action.
class AccountManagementLauncher {
  AccountManagementLauncher(UserService userService)
    : this.custom(refreshTokens: (user) => userService.refresh(user, false));

  AccountManagementLauncher.custom({
    required this.refreshTokens,
    String? stage,
    PortalWindow Function({bool sameTab})? openWindow,
    String? Function()? returnOrigin,
    DateTime Function()? now,
  }) : _stage = stage ?? EnvironmentConfig.stage,
       _openWindow = openWindow ?? PortalWindow.open,
       _returnOrigin = returnOrigin ?? (() => PortalWindow.returnOrigin),
       _now = now ?? DateTime.now;

  final Future<Object?> Function(User user) refreshTokens;
  final String _stage;
  final PortalWindow Function({bool sameTab}) _openWindow;
  final String? Function() _returnOrigin;
  final DateTime Function() _now;

  /// When the portal was last shown, so that the app can refresh the subscription once the user comes back.
  DateTime? lastOpenedAt;

  /// Whether the vault is locked. Locking leaves the account signed in, with tokens that could still get a portal
  /// token, so this is checked here, where every route to the portal ends, rather than only by hiding its buttons.
  /// Set once the vault exists (see `VaultCubit.isLocked`).
  bool Function() isVaultLocked = () => false;

  static const _destinationNames = {
    AccountManagementDestination.manageAccount: 'manageAccount',
    AccountManagementDestination.managePayment: 'managePayment',
  };

  /// The hash parameters are separated by commas and the token is a JWT, so no escaping is needed (or understood by the
  /// account site, which splits the hash on "," and "=").
  static Uri buildUri({
    required String stage,
    required AccountManagementDestination destination,
    required String ssoToken,
    String? returnOrigin,
    String baseUrl = EnvironmentConfig.accountManagementUrl,
  }) {
    final parts = [
      'stage=$stage',
      'dest=${_destinationNames[destination]}',
      'id=$ssoToken',
      if (returnOrigin != null) 'ret=$returnOrigin',
    ];
    return Uri.parse('$baseUrl/#${parts.join(',')}');
  }

  /// "prod" or "beta" as the account site expects, or null where Chargebee is not available.
  String? get portalStage => switch (_stage) {
    'prod' => 'prod',
    'beta' => 'beta',
    _ => null,
  };

  /// Must be called directly from the handler of the user's tap or click: on the web the new tab has to be opened
  /// before the first await or the browser will treat it as an unwanted pop-up.
  Future<AccountManagementOutcome> open(
    User user,
    AccountManagementDestination destination, {
    bool sameTab = false,
  }) async {
    final stage = portalStage;
    if (stage == null) return AccountManagementOutcome.notAvailableOnDev;
    if (isVaultLocked()) {
      l.w('Refusing to open the account management site while the vault is locked');
      return AccountManagementOutcome.vaultLocked;
    }

    final window = _openWindow(sameTab: sameTab);
    if (window.isBlocked) return AccountManagementOutcome.popupBlocked;
    try {
      await refreshTokens(user);
      // The vault may have been locked (by the idle timer, say) while the tokens were being refreshed
      if (isVaultLocked()) {
        window.close();
        return AccountManagementOutcome.vaultLocked;
      }
      final sso = user.tokens?.sso;
      if (sso == null || sso.isEmpty) {
        l.w('No SSO token available for the account management site');
        window.close();
        return AccountManagementOutcome.failed;
      }
      final uri = buildUri(stage: stage, destination: destination, ssoToken: sso, returnOrigin: _returnOrigin());
      final opened = await window.navigate(uri);
      if (!opened) {
        window.close();
        return AccountManagementOutcome.failed;
      }
      lastOpenedAt = _now();
      return AccountManagementOutcome.opened;
    } on KeeServiceTransportException {
      window.close();
      return AccountManagementOutcome.needsNetwork;
    } catch (e) {
      l.w('Failed to open the account management site', error: e);
      window.close();
      return AccountManagementOutcome.failed;
    }
  }

  /// The user has probably just finished in the portal so a subscription change is worth looking for.
  bool get portalRecentlyOpened {
    final opened = lastOpenedAt;
    return opened != null && _now().difference(opened) < const Duration(hours: 2);
  }
}

/// Whether the portal is the place where this user manages their subscription. Users of the store apps are sent to the
/// store instead. On platforms with no other way to subscribe (web and desktop) a user whose subscription has not yet
/// been synchronised from Chargebee, so has no provider recorded, is treated as a Chargebee user too.
bool managesSubscriptionInPortal(User user) =>
    user.subscriptionSource == AccountSubscriptionSource.chargeBee ||
    (user.subscriptionSource == AccountSubscriptionSource.unknown && PlatformCapabilities.current.usesChargebee);
