import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/model/field.dart';
import 'package:keevault/widgets/entry.dart';
import 'package:keevault/widgets/entry_history.dart';
import 'package:material_ui/material_ui.dart';

FieldViewModel _field({required bool protected}) => FieldViewModel(
  false,
  null,
  'Password',
  protected,
  TextInputType.text,
  false,
  false,
  TextCapitalization.none,
  null,
  false,
  null,
  protected ? ProtectedValue.fromString('secret') : PlainValue('secret'),
  null,
);

Future<void> _pump(WidgetTester tester, {required double width, required FieldViewModel field}) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
      supportedLocales: S.delegate.supportedLocales,
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            child: EntryHistoryFieldText(field: field),
          ),
        ),
      ),
    ),
  );
}

/// Inline action buttons. [PopupMenuButton] builds its own keyed [IconButton]; inline buttons are unkeyed.
Finder get _inlineButtons => find.byWidgetPredicate((w) => w is IconButton && w.key == null);

void main() {
  testWidgets('wide protected field: copy and show/hide inline, no popup', (tester) async {
    await _pump(tester, width: 1000, field: _field(protected: true));

    expect(find.byType(PopupMenuButton<EntryAction>), findsNothing);
    expect(_inlineButtons, findsNWidgets(2));
    expect(find.byIcon(Icons.content_copy), findsOneWidget);
    expect(find.byIcon(Icons.visibility), findsOneWidget);
  });

  testWidgets('wide protected field: show/hide toggles the value and its icon', (tester) async {
    await _pump(tester, width: 1000, field: _field(protected: true));

    expect(find.text('Password: Protected field'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.visibility));
    await tester.pumpAndSettle();

    expect(find.text('Password: secret'), findsOneWidget);
    expect(find.byIcon(Icons.visibility), findsNothing);
    expect(find.byIcon(Icons.visibility_off), findsOneWidget);
  });

  testWidgets('wide unprotected field: copy inline and an empty slot, no popup', (tester) async {
    await _pump(tester, width: 1000, field: _field(protected: false));

    expect(find.byType(PopupMenuButton<EntryAction>), findsNothing);
    expect(_inlineButtons, findsOneWidget);
    expect(find.byIcon(Icons.content_copy), findsOneWidget);
  });

  testWidgets('narrow field: a single 3-dot menu holding every action', (tester) async {
    await _pump(tester, width: 360, field: _field(protected: true));

    expect(_inlineButtons, findsNothing);
    expect(find.byType(PopupMenuButton<EntryAction>), findsOneWidget);

    await tester.tap(find.byType(PopupMenuButton<EntryAction>));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.content_copy), findsOneWidget);
    expect(find.byIcon(Icons.visibility), findsOneWidget);
  });
}
