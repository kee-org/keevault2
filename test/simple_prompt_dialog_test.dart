import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/widgets/dialog_utils.dart';

Widget _app(Widget Function(BuildContext) opener) => MaterialApp(
  localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
  supportedLocales: S.delegate.supportedLocales,
  home: Builder(
    builder: (context) => Scaffold(body: Center(child: opener(context))),
  ),
);

void main() {
  testWidgets('an extra action that returns a value closes the dialog with it', (tester) async {
    String? answer = 'unset';
    await tester.pumpWidget(
      _app(
        (context) => TextButton(
          onPressed: () async {
            answer = await SimplePromptDialog(
              title: 'Title',
              extraActions: [PromptAction(label: 'From image', icon: Icons.image, run: () async => 'decoded')],
            ).show(context);
          },
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('From image'));
    await tester.pumpAndSettle();
    expect(answer, 'decoded');
    expect(find.text('Title'), findsNothing);
  });

  testWidgets('an extra action that returns null leaves the dialog open', (tester) async {
    await tester.pumpWidget(
      _app(
        (context) => TextButton(
          onPressed: () async => await SimplePromptDialog(
            title: 'Title',
            extraActions: [PromptAction(label: 'From image', icon: Icons.image, run: () async => null)],
          ).show(context),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('From image'));
    await tester.pumpAndSettle();
    expect(find.text('Title'), findsOneWidget);
  });

  testWidgets('without extra actions the dialog is unchanged', (tester) async {
    await tester.pumpWidget(
      _app(
        (context) => TextButton(
          onPressed: () async => await const SimplePromptDialog(title: 'Title').show(context),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byType(OutlinedButton), findsNothing);
  });
}
