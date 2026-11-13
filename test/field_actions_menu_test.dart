import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/widgets/field_actions_menu.dart';
import 'package:material_ui/material_ui.dart';

const _copy = FieldAction<String>(value: 'copy', icon: Icons.content_copy, label: 'Copy');
const _rename = FieldAction<String>(value: 'rename', icon: Icons.edit, label: 'Rename');
const _delete = FieldAction<String>(value: 'delete', icon: Icons.delete, label: 'Delete');
const _protect = FieldAction<String>(value: 'protect', icon: Icons.enhanced_encryption, label: 'Protect');

/// The narrowest width at which the field editor keeps 400px after the two 48px action slots.
const _wideWidth = kFieldActionsMinEditorWidth + 2 * kFieldActionSlotWidth;

/// Inline action buttons. [PopupMenuButton] builds its own keyed [IconButton] (tooltip "Show menu"), and inline buttons
/// are unkeyed, so this separates the two.
Finder get _inlineButtons => find.byWidgetPredicate((w) => w is IconButton && w.key == null);

Future<List<String>> _pumpRow(
  WidgetTester tester, {
  required double width,
  required List<FieldAction<String>> actions,
  required List<String> selected,
  EdgeInsetsGeometry padding = EdgeInsets.zero,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            child: ResponsiveFieldRow<String>(
              editor: const SizedBox(key: ValueKey('editor'), height: 48),
              actions: actions,
              padding: padding,
              onSelected: selected.add,
            ),
          ),
        ),
      ),
    ),
  );
  return selected;
}

void main() {
  group('narrow layout', () {
    testWidgets('shows a single 3-dot menu holding every action', (tester) async {
      final selected = await _pumpRow(tester, width: _wideWidth - 1, actions: [_copy, _rename, _delete], selected: []);

      expect(_inlineButtons, findsNothing);
      expect(find.byType(PopupMenuButton<String>), findsOneWidget);

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Rename'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);

      await tester.tap(find.text('Rename'));
      await tester.pumpAndSettle();
      expect(selected, ['rename']);
    });

    testWidgets('no actions gives an empty slot and no popup', (tester) async {
      await _pumpRow(tester, width: _wideWidth - 1, actions: const [], selected: []);

      expect(find.byType(PopupMenuButton<String>), findsNothing);
      expect(_inlineButtons, findsNothing);
    });

    testWidgets('the threshold counts horizontal padding of the row', (tester) async {
      const padding = EdgeInsets.symmetric(horizontal: 16);

      await _pumpRow(tester, width: _wideWidth + 32 - 1, padding: padding, actions: [_copy, _rename], selected: []);
      expect(_inlineButtons, findsNothing);
      expect(find.byType(PopupMenuButton<String>), findsOneWidget);

      await _pumpRow(tester, width: _wideWidth + 32, padding: padding, actions: [_copy, _rename], selected: []);
      expect(_inlineButtons, findsNWidgets(2));
      expect(find.byType(PopupMenuButton<String>), findsNothing);
    });
  });

  group('wide layout', () {
    testWidgets('one action: one inline button and an empty slot, no popup', (tester) async {
      final selected = await _pumpRow(tester, width: _wideWidth, actions: [_copy], selected: []);

      expect(_inlineButtons, findsOneWidget);
      expect(find.byType(PopupMenuButton<String>), findsNothing);
      expect(find.byIcon(Icons.content_copy), findsOneWidget);
      expect(find.byTooltip('Copy'), findsOneWidget);

      // The editor keeps its width and the slots are 48px each.
      expect(tester.getSize(find.byKey(const ValueKey('editor'))).width, kFieldActionsMinEditorWidth);

      await tester.tap(_inlineButtons);
      expect(selected, ['copy']);
    });

    testWidgets('two actions: two inline buttons, no popup', (tester) async {
      final selected = await _pumpRow(tester, width: _wideWidth, actions: [_copy, _rename], selected: []);

      expect(_inlineButtons, findsNWidgets(2));
      expect(find.byType(PopupMenuButton<String>), findsNothing);
      expect(find.byTooltip('Rename'), findsOneWidget);

      await tester.tap(find.byTooltip('Rename'));
      expect(selected, ['rename']);
    });

    testWidgets('three actions: first inline, popup holds the remaining two', (tester) async {
      final selected = await _pumpRow(tester, width: _wideWidth, actions: [_copy, _rename, _delete], selected: []);

      expect(_inlineButtons, findsOneWidget);
      expect(find.byTooltip('Copy'), findsOneWidget);
      expect(find.byType(PopupMenuButton<String>), findsOneWidget);

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      expect(find.text('Rename'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
      expect(find.text('Copy'), findsNothing);

      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(selected, ['delete']);
    });

    testWidgets('the popup has no leading divider and keeps inner dividers', (tester) async {
      await _pumpRow(
        tester,
        width: _wideWidth,
        actions: [_copy, _rename.copyWith(dividerBefore: true), _protect, _delete.copyWith(dividerBefore: true)],
        selected: [],
      );

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      // Remaining after the inline copy: rename (leading divider dropped), protect, divider, delete.
      expect(find.byType(PopupMenuDivider), findsOneWidget);
      expect(find.text('Rename'), findsOneWidget);
      expect(find.text('Protect'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
    });

    testWidgets('disabled actions have no inline callback', (tester) async {
      final selected = await _pumpRow(
        tester,
        width: _wideWidth,
        actions: [_copy, _rename.copyWith(enabled: false)],
        selected: [],
      );

      final button = tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.edit));
      expect(button.onPressed, isNull);
      expect(selected, isEmpty);
    });
  });

  group('fieldActionPopupEntries', () {
    test('omits leading dividers and emits one per flagged action otherwise', () {
      final entries = fieldActionPopupEntries<String>([
        _rename.copyWith(dividerBefore: true),
        _protect.copyWith(dividerBefore: true),
        _delete,
      ]);
      expect(entries.whereType<PopupMenuDivider>(), hasLength(1));
      expect(entries.first, isNot(isA<PopupMenuDivider>()));
      expect(entries.whereType<PopupMenuItem<String>>(), hasLength(3));
    });
  });
}
