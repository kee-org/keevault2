import 'dart:async';

import 'package:fluro/fluro.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/config/app.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/config/router.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/widgets/bottom.dart';
import 'package:material_ui/material_ui.dart';

// The parts of the wide layouts that are shared by the pages outside the vault screen: where the main menu button is,
// the side sheet, and how pages arrive.
void main() {
  final navigatorKey = GlobalKey<NavigatorState>();
  final original = PlatformCapabilities.current;

  setUp(() async {
    await CurrentStrings.load(const Locale('en'));
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isWeb: true);
  });
  tearDown(() => PlatformCapabilities.current = original);

  Future<void> pumpApp(WidgetTester tester, double width, Widget home) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: S.supportedLocales,
        home: home,
      ),
    );
    await tester.pumpAndSettle();
  }

  Widget page({required double toolbarHeight, bool withBack = false}) => Builder(
    builder: (context) {
      final lead = wideAppBarLeading(context);
      return Scaffold(
        appBar: AppBar(leading: lead.leading, leadingWidth: lead.leadingWidth, toolbarHeight: toolbarHeight),
        body: withBack ? null : const SizedBox(),
      );
    },
  );

  testWidgets('the menu button is at the same place whatever the height of the app bar', (tester) async {
    await pumpApp(tester, 1200, page(toolbarHeight: 56));
    final normal = tester.getCenter(find.byTooltip('Main menu'));
    await pumpApp(tester, 1200, page(toolbarHeight: 144));
    expect(tester.getCenter(find.byTooltip('Main menu')), normal);
    expect(normal.dy, lessThan(56));
  });

  testWidgets('phones and narrow windows get no top left menu button and keep the bottom bar', (tester) async {
    await pumpApp(tester, 400, page(toolbarHeight: 56));
    expect(find.byTooltip('Main menu'), findsNothing);
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isAndroid: true, iapGooglePlay: true);
    await pumpApp(tester, 1200, page(toolbarHeight: 56));
    expect(find.byTooltip('Main menu'), findsNothing);
  });

  testWidgets('a page reached from the menu has only the back button, not the menu button', (tester) async {
    await pumpApp(tester, 1200, page(toolbarHeight: 56));
    expect(find.byType(BackButton), findsNothing);
    expect(find.byTooltip('Main menu'), findsOneWidget);
    // something above the first page in the stack (the menu sheet) does not make it look like it can go back
    unawaited(
      navigatorKey.currentState!.push(
        PageRouteBuilder<void>(opaque: false, pageBuilder: (_, _, _) => const SizedBox()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BackButton), findsNothing);
    expect(find.byTooltip('Main menu'), findsOneWidget);
    navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();
    unawaited(navigatorKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => page(toolbarHeight: 56))));
    await tester.pumpAndSettle();
    expect(find.byType(BackButton), findsOneWidget);
    expect(find.byTooltip('Main menu'), findsNothing);
  });

  group('router', () {
    late KeeVaultRouter router;
    setUp(() {
      router = KeeVaultRouter();
      router.define('/page', handler: Handler(handlerFunc: (context, params) => const Text('the page')));
      AppConfig.router = router;
      AppConfig.navigatorKey = navigatorKey;
    });

    Future<double> leftEdgeMidTransition(WidgetTester tester, double width, {bool clearStack = false}) async {
      await pumpApp(tester, width, const Scaffold(body: Text('first')));
      unawaited(router.navigateTo(navigatorKey.currentContext!, '/page', clearStack: clearStack));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final left = tester.getTopLeft(find.text('the page')).dx;
      await tester.pumpAndSettle();
      return left;
    }

    testWidgets('in the wide layout a page slides in from the left', (tester) async {
      expect(await leftEdgeMidTransition(tester, 1200), lessThan(0));
    });

    testWidgets('a page that replaces the stack (locking, unlocking) does not', (tester) async {
      expect(await leftEdgeMidTransition(tester, 1200, clearStack: true), greaterThanOrEqualTo(0));
    });

    testWidgets('the phone layouts keep the platform transition', (tester) async {
      PlatformCapabilities.current = PlatformCapabilities.forPlatform(isAndroid: true, iapGooglePlay: true);
      expect(await leftEdgeMidTransition(tester, 1200), greaterThanOrEqualTo(0));
    });
  });
}
