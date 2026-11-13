import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/widgets/vault_account_credentials.dart';
import 'package:material_ui/material_ui.dart';

const _forgotPassword = 'Forgot password';
const _existingUserTab = 'Existing User';
const _newUserTab = 'New User';

Future<void> _pump(
  WidgetTester tester, {
  required void Function(String? email)? onResetRequest,
  bool preferSignIn = false,
}) async {
  // A narrow window. The tab bar needs about 480 px at this text size (it overflows at 360 px, which is not
  // covered here), so the tab tests use this width.
  tester.view.physicalSize = const Size(480, 1000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
      supportedLocales: S.delegate.supportedLocales,
      home: Scaffold(
        body: SingleChildScrollView(
          child: VaultAccountCredentialsWidget(
            onSignInRequest: (_) async {},
            onLocalOnlyRequested: () {},
            onRegisterRequest: (_) async {},
            preferSignIn: preferSignIn,
            onResetRequest: onResetRequest,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _forgotButton() => find.widgetWithText(TextButton, _forgotPassword);

void main() {
  final originalCapabilities = PlatformCapabilities.current;

  // Linux (desktop) registration is enabled through Chargebee, Android without a store purchase is not.
  final registrationEnabledCapabilities = PlatformCapabilities.forPlatform(isLinux: true);
  final registrationDisabledCapabilities = PlatformCapabilities.forPlatform(isAndroid: true);

  tearDown(() {
    PlatformCapabilities.current = originalCapabilities;
  });

  group('Forgot password button', () {
    testWidgets('is not shown on the New user tab, but is shown after the Existing user tab is tapped', (tester) async {
      PlatformCapabilities.current = registrationEnabledCapabilities;
      await _pump(tester, onResetRequest: (_) {});

      expect(registrationEnabledCapabilities.registrationEnabled, isTrue);
      expect(_forgotButton(), findsNothing);

      await tester.tap(find.text(_existingUserTab));
      await tester.pumpAndSettle();

      expect(_forgotButton(), findsOneWidget);
    });

    testWidgets('is hidden again on the New user tab', (tester) async {
      PlatformCapabilities.current = registrationEnabledCapabilities;
      await _pump(tester, onResetRequest: (_) {}, preferSignIn: true);
      expect(_forgotButton(), findsOneWidget);

      await tester.tap(find.text(_newUserTab));
      await tester.pumpAndSettle();

      expect(_forgotButton(), findsNothing);
    });

    testWidgets('passes the typed email trimmed and lower-cased', (tester) async {
      PlatformCapabilities.current = registrationEnabledCapabilities;
      String? received = 'not called';
      await _pump(tester, onResetRequest: (email) => received = email);
      await tester.tap(find.text(_existingUserTab));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField), '  User.Name@Example.COM ');
      await tester.tap(_forgotButton());
      await tester.pumpAndSettle();

      expect(received, 'user.name@example.com');
    });

    testWidgets('passes null when the email field is empty', (tester) async {
      PlatformCapabilities.current = registrationEnabledCapabilities;
      String? received = 'not called';
      await _pump(tester, onResetRequest: (email) => received = email);
      await tester.tap(find.text(_existingUserTab));
      await tester.pumpAndSettle();

      await tester.tap(_forgotButton());
      await tester.pumpAndSettle();

      expect(received, isNull);
    });

    testWidgets('passes null when the email field is not a valid address', (tester) async {
      PlatformCapabilities.current = registrationEnabledCapabilities;
      String? received = 'not called';
      await _pump(tester, onResetRequest: (email) => received = email);
      await tester.tap(find.text(_existingUserTab));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField), 'not-an-email');
      await tester.tap(_forgotButton());
      await tester.pumpAndSettle();

      expect(received, isNull);
    });

    testWidgets('is shown straight away when registration is disabled', (tester) async {
      PlatformCapabilities.current = registrationDisabledCapabilities;
      await _pump(tester, onResetRequest: (_) {});

      expect(registrationDisabledCapabilities.registrationEnabled, isFalse);
      expect(_forgotButton(), findsOneWidget);
    });

    testWidgets('is not shown when no reset callback is given', (tester) async {
      PlatformCapabilities.current = registrationDisabledCapabilities;
      await _pump(tester, onResetRequest: null);

      expect(_forgotButton(), findsNothing);
    });
  });
}
