import 'package:fluro/fluro.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/config/app.dart';
import 'package:keevault/config/routes.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/widgets/reset_account_prompt_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matomo_tracker/matomo_tracker.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final navigatorKey = GlobalKey<NavigatorState>();
  late FluroRouter router;
  late List<Object?> resetScreenArguments;

  // The dialog reports its views to Matomo. Opted out so that nothing is ever sent.
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await MatomoTracker.instance.initialize(
      siteId: '1',
      url: 'https://matomo.invalid/js/',
      optOut: true,
      pingInterval: null,
      userAgent: 'test',
      packageInfo: PackageInfo(appName: 'test', packageName: 'test', version: '1', buildNumber: '1'),
    );
  });

  setUp(() async {
    await CurrentStrings.load(const Locale('en'));
    resetScreenArguments = [];
    router = FluroRouter();
    router.define(
      Routes.accountReset,
      handler: Handler(
        handlerFunc: (context, params) {
          resetScreenArguments.add(ModalRoute.of(context!)?.settings.arguments);
          return const Scaffold(body: Text('reset screen'));
        },
      ),
    );
    AppConfig.router = router;
    AppConfig.navigatorKey = navigatorKey;
  });

  Future<void> pumpOpener(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: S.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async => await ResetAccountPromptDialog(emailAddress: 'a@example.com').show(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('start account reset opens the in-app reset screen with the email and closes the dialog', (tester) async {
    await pumpOpener(tester);
    expect(find.byType(AlertDialog), findsOneWidget);

    await tester.tap(find.text('Start account reset'));
    await tester.pumpAndSettle();

    expect(resetScreenArguments, ['a@example.com']);
    expect(find.text('reset screen'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('the button has no external link icon', (tester) async {
    await pumpOpener(tester);
    expect(find.byIcon(Icons.open_in_new), findsNothing);
  });
}
