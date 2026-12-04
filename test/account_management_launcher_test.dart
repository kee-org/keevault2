import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/account/account_management_launcher.dart';
import 'package:keevault/account/portal_window.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/vault_backend/exceptions.dart';
import 'package:keevault/vault_backend/tokens.dart';
import 'package:keevault/vault_backend/user.dart';

class _FakeWindow implements PortalWindow {
  _FakeWindow({this.blocked = false, this.canNavigate = true});
  final bool blocked;
  final bool canNavigate;
  Uri? navigatedTo;
  bool closed = false;

  @override
  bool get isBlocked => blocked;

  @override
  Future<bool> navigate(Uri url) async {
    navigatedTo = url;
    return canNavigate;
  }

  @override
  void close() => closed = true;
}

void main() {
  const sso = 'aaa.bbb.ccc';
  User makeUser() => User()..tokens = (Tokens()..sso = sso);

  group('buildUri', () {
    test('matches the format that Kee Vault 1 sends to account.kee.pm', () {
      final uri = AccountManagementLauncher.buildUri(
        stage: 'beta',
        destination: AccountManagementDestination.managePayment,
        ssoToken: sso,
      );
      expect(uri.toString(), 'https://account.kee.pm/#stage=beta,dest=managePayment,id=$sso');
      expect(uri.fragment, 'stage=beta,dest=managePayment,id=$sso');
    });

    test('includes the return origin when there is one', () {
      final uri = AccountManagementLauncher.buildUri(
        stage: 'prod',
        destination: AccountManagementDestination.manageAccount,
        ssoToken: sso,
        returnOrigin: 'https://app2-beta.kee.pm',
      );
      expect(uri.fragment, 'stage=prod,dest=manageAccount,id=$sso,ret=https://app2-beta.kee.pm');
    });
  });

  group('open', () {
    late _FakeWindow window;
    late int refreshes;
    var sameTabRequested = false;

    AccountManagementLauncher launcher({
      String stage = 'beta',
      Future<Object?> Function(User)? refresh,
      _FakeWindow? win,
      String? origin,
    }) {
      window = win ?? _FakeWindow();
      refreshes = 0;
      return AccountManagementLauncher.custom(
        stage: stage,
        refreshTokens: (user) async {
          refreshes++;
          return refresh == null ? null : await refresh(user);
        },
        openWindow: ({bool sameTab = false}) {
          sameTabRequested = sameTab;
          return window;
        },
        returnOrigin: () => origin,
        now: () => DateTime.utc(2026, 11, 2, 12),
      );
    }

    test('refreshes the tokens, then shows the portal with the SSO token', () async {
      final l = launcher(origin: 'https://app2-beta.kee.pm');
      final outcome = await l.open(makeUser(), AccountManagementDestination.manageAccount);
      expect(outcome, AccountManagementOutcome.opened);
      expect(refreshes, 1);
      expect(
        window.navigatedTo.toString(),
        'https://account.kee.pm/#stage=beta,dest=manageAccount,id=$sso,ret=https://app2-beta.kee.pm',
      );
      expect(window.closed, isFalse);
      expect(l.lastOpenedAt, DateTime.utc(2026, 11, 2, 12));
      expect(l.portalRecentlyOpened, isTrue);
    });

    test('uses the token that the refresh produced, not the one the user had', () async {
      final user = makeUser();
      final l = launcher(refresh: (u) async => u.tokens = (Tokens()..sso = 'fresh.sso.token'));
      await l.open(user, AccountManagementDestination.manageAccount);
      expect(window.navigatedTo!.fragment, contains('id=fresh.sso.token'));
    });

    test('prod stage', () async {
      await launcher(stage: 'prod').open(makeUser(), AccountManagementDestination.manageAccount);
      expect(window.navigatedTo!.fragment, startsWith('stage=prod,'));
    });

    test('same tab request is passed to the window opener', () async {
      await launcher().open(makeUser(), AccountManagementDestination.manageAccount, sameTab: true);
      expect(sameTabRequested, isTrue);
    });

    test('dev has no Chargebee so nothing is opened or refreshed', () async {
      final l = launcher(stage: 'dev');
      final outcome = await l.open(makeUser(), AccountManagementDestination.manageAccount);
      expect(outcome, AccountManagementOutcome.notAvailableOnDev);
      expect(refreshes, 0);
      expect(window.navigatedTo, isNull);
      expect(l.lastOpenedAt, isNull);
    });

    test('offline closes the pre-opened tab and reports that a connection is needed', () async {
      final l = launcher(refresh: (_) async => throw KeeServerUnreachableException());
      final outcome = await l.open(makeUser(), AccountManagementDestination.manageAccount);
      expect(outcome, AccountManagementOutcome.needsNetwork);
      expect(window.closed, isTrue);
      expect(window.navigatedTo, isNull);
      expect(l.portalRecentlyOpened, isFalse);
    });

    test('a refresh failure that is not a network problem is a plain failure', () async {
      final l = launcher(refresh: (_) async => throw KeeLoginRequiredException());
      expect(await l.open(makeUser(), AccountManagementDestination.manageAccount), AccountManagementOutcome.failed);
      expect(window.closed, isTrue);
    });

    test('no SSO token available is a failure', () async {
      final l = launcher();
      expect(await l.open(User(), AccountManagementDestination.manageAccount), AccountManagementOutcome.failed);
      expect(window.closed, isTrue);
    });

    test('a blocked pop-up is reported before any network request', () async {
      final l = launcher(win: _FakeWindow(blocked: true));
      expect(
        await l.open(makeUser(), AccountManagementDestination.manageAccount),
        AccountManagementOutcome.popupBlocked,
      );
      expect(refreshes, 0);
    });

    test('a locked vault stops it before any tab is opened or token requested', () async {
      window = _FakeWindow();
      var opened = false;
      final l = AccountManagementLauncher.custom(
        stage: 'beta',
        refreshTokens: (_) async => refreshes++,
        openWindow: ({bool sameTab = false}) {
          opened = true;
          return window;
        },
      )..isVaultLocked = () => true;
      refreshes = 0;
      expect(
        await l.open(makeUser(), AccountManagementDestination.manageAccount),
        AccountManagementOutcome.vaultLocked,
      );
      expect(opened, isFalse);
      expect(refreshes, 0);
      expect(l.lastOpenedAt, isNull);
    });

    test('a vault locked while the tokens are refreshed closes the tab without showing the portal', () async {
      var locked = false;
      final l = launcher(refresh: (_) async => locked = true)..isVaultLocked = () => locked;
      expect(
        await l.open(makeUser(), AccountManagementDestination.manageAccount),
        AccountManagementOutcome.vaultLocked,
      );
      expect(window.closed, isTrue);
      expect(window.navigatedTo, isNull);
      expect(l.lastOpenedAt, isNull);
    });

    test('a window that cannot show the URL is a failure and is closed', () async {
      final l = launcher(win: _FakeWindow(canNavigate: false));
      expect(await l.open(makeUser(), AccountManagementDestination.manageAccount), AccountManagementOutcome.failed);
      expect(window.closed, isTrue);
    });

    test('the portal counts as recently opened for two hours only', () async {
      var now = DateTime.utc(2026, 11, 2, 12);
      final l = AccountManagementLauncher.custom(
        stage: 'beta',
        refreshTokens: (_) async => null,
        openWindow: ({bool sameTab = false}) => _FakeWindow(),
        returnOrigin: () => null,
        now: () => now,
      );
      await l.open(makeUser(), AccountManagementDestination.manageAccount);
      now = now.add(const Duration(hours: 1, minutes: 59));
      expect(l.portalRecentlyOpened, isTrue);
      now = now.add(const Duration(minutes: 2));
      expect(l.portalRecentlyOpened, isFalse);
    });
  });

  group('managesSubscriptionInPortal', () {
    late PlatformCapabilities original;
    setUp(() => original = PlatformCapabilities.current);
    tearDown(() => PlatformCapabilities.current = original);

    User withSubscription(String? id) => User()..subscriptionId = id;

    test('Chargebee users on every platform', () {
      for (final caps in [
        PlatformCapabilities.forPlatform(isAndroid: true, iapGooglePlay: true),
        PlatformCapabilities.forPlatform(isIOS: true, iapAppleAppStore: true),
        PlatformCapabilities.forPlatform(isWeb: true),
      ]) {
        PlatformCapabilities.current = caps;
        expect(managesSubscriptionInPortal(withSubscription('cb_123')), isTrue);
      }
    });

    test('store subscribers keep the store guidance', () {
      PlatformCapabilities.current = PlatformCapabilities.forPlatform(isWeb: true);
      expect(managesSubscriptionInPortal(withSubscription('gp_abc')), isFalse);
      expect(managesSubscriptionInPortal(withSubscription('ap_')), isFalse);
      expect(managesSubscriptionInPortal(withSubscription('adhoc_1')), isFalse);
    });

    test('a new trial with no provider recorded yet is a Chargebee user only where there is no store', () {
      PlatformCapabilities.current = PlatformCapabilities.forPlatform(isWeb: true);
      expect(managesSubscriptionInPortal(withSubscription(null)), isTrue);
      PlatformCapabilities.current = PlatformCapabilities.forPlatform(isAndroid: true, iapGooglePlay: true);
      expect(managesSubscriptionInPortal(withSubscription(null)), isFalse);
    });
  });
}
