import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/widgets/in_app_messenger.dart';
import 'package:keevault/widgets/layout/toast_width.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> pump(WidgetTester tester, double width) async {
    tester.view.physicalSize = Size(width, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        // As in KeeVaultApp
        builder: (context, child) =>
            Theme(data: withCappedToastWidth(Theme.of(context), MediaQuery.sizeOf(context).width), child: child!),
        home: Builder(
          builder: (context) => Scaffold(
            appBar: AppBar(title: const Text('page')),
            body: Center(
              child: TextButton(
                onPressed: () {
                  ScaffoldMessenger.of(context)
                    ..showSnackBar(const SnackBar(content: Text('Copied'), duration: Duration(minutes: 1)))
                    ..showMaterialBanner(
                      InAppMessengerWidget.buildInAppBanner(
                        context,
                        content: const Text('Entry updated'),
                        actions: [TextButton(onPressed: () {}, child: const Text('GOT IT'))],
                      ),
                    );
                },
                child: const Text('show'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('show'));
    await tester.pumpAndSettle();
  }

  Rect snackBar(WidgetTester tester) =>
      tester.getRect(find.descendant(of: find.byType(SnackBar), matching: find.byType(Material)).first);

  Rect bannerCard(WidgetTester tester) => tester.getRect(
    find.descendant(
      of: find.byType(MaterialBanner),
      matching: find.byWidgetPredicate((w) => w is Material && w.elevation == 3),
    ),
  );

  testWidgets('in a wide window the toast and the banner are at most 1000 wide, centred, also after a resize', (
    tester,
  ) async {
    await pump(tester, 1800);
    expect(snackBar(tester), const Rect.fromLTRB(400, 836, 1400, 884));
    expect(bannerCard(tester).width, 1000);
    expect(bannerCard(tester).center.dx, 900);
    expect(tester.getRect(find.text('GOT IT')).right, lessThanOrEqualTo(1400));

    tester.view.physicalSize = const Size(1200, 900);
    await tester.pumpAndSettle();
    expect(snackBar(tester).width, 1000);
    expect(snackBar(tester).center.dx, 600);
    expect(bannerCard(tester).width, 1000);
    expect(bannerCard(tester).center.dx, 600);

    tester.view.physicalSize = const Size(600, 900);
    await tester.pumpAndSettle();
    expect(snackBar(tester).width, 600); // the default snack bar, across the window
    expect(bannerCard(tester).width, 568); // 16 either side
  });
}
