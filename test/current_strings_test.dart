// ignore_for_file: deprecated_member_use
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('the delegate loads synchronously', () {
    expect(CurrentStrings.delegate.load(const Locale('en')), isA<SynchronousFuture<S>>());
  });

  // A Localizations widget with a delegate that loads asynchronously builds nothing until it has loaded. The material_ui
  // compatibility bridge in the app's builder makes a new one whenever it moves in the tree, which recreated the
  // navigator: the app went back to its start screen, a spinner for ever with the vault open.
  testWidgets('the navigator and its pages survive a change of shape above them', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1400, 800);
    addTearDown(tester.view.reset);
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: key,
        localizationsDelegates: const [CurrentStrings.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: S.supportedLocales,
        onGenerateRoute: (settings) =>
            MaterialPageRoute(settings: settings, builder: (_) => Text('page ${settings.name}')),
        builder: (context, child) {
          final bridged = MaterialUiCompatibilityBridge(child: child!);
          return MediaQuery.sizeOf(context).width < 1000 ? bridged : Theme(data: Theme.of(context), child: bridged);
        },
      ),
    );
    await tester.pumpAndSettle();
    final navigator = key.currentState;
    navigator!.pushReplacementNamed('/vault').ignore();
    await tester.pumpAndSettle();
    expect(find.text('page /vault'), findsOneWidget);

    for (final width in [800.0, 1400.0]) {
      tester.view.physicalSize = Size(width, 800);
      await tester.pumpAndSettle();
      expect(identical(key.currentState, navigator), isTrue, reason: 'navigator recreated at width $width');
      expect(find.text('page /vault'), findsOneWidget, reason: 'width $width');
      expect(find.text('page /'), findsNothing, reason: 'width $width');
    }
  });
}
