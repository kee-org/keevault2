import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/widgets/bottom.dart';
import 'package:material_ui/material_ui.dart';

/// Pumps a Scaffold whose bottom bar is laid out like the vault's, with an extended new-entry button docked at the end
Future<void> _pumpBar(
  WidgetTester tester, {
  required String label,
  required double textScale,
  required double width,
}) async {
  tester.view.physicalSize = Size(width, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 640), textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          body: const SizedBox.expand(),
          bottomNavigationBar: BottomAppBar(
            shape: fabNotchShape,
            notchMargin: 4,
            child: BottomBarContent(
              fabLabel: label,
              leading: [
                IconButton(icon: const Icon(Icons.menu), onPressed: () {}, visualDensity: VisualDensity.compact),
                const SizedBox(width: 40, height: 40),
              ],
              centre: FilledButton(onPressed: () {}, child: const Text('SAVE VAULT')),
            ),
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () {},
            icon: const Icon(Icons.add),
            label: Text(label),
          ),
          floatingActionButtonLocation: FloatingActionButtonLocation.endDocked,
        ),
      ),
    ),
  );
  // The Scaffold publishes the button's bounds after the first layout, so the notch and the reserved room settle on the
  // second frame
  await tester.pump();
  await tester.pump();
}

void main() {
  // The test font draws every glyph a full em wide, so these labels are wider than the same words in a real font
  const shortLabel = 'Entry';
  const longLabel = 'Neuer Eintrag';

  // A roomy case has room for the button, the leading buttons and the save button side by side, so nothing may overlap.
  // The narrow one does not: there the button takes precedence and only the absence of errors is asserted.
  final cases = <({String name, String label, double textScale, double width, bool roomy})>[
    (name: 'short label', label: shortLabel, textScale: 1, width: 360, roomy: true),
    (name: 'long label', label: longLabel, textScale: 1, width: 480, roomy: true),
    (name: 'short label at large text scale', label: shortLabel, textScale: 2, width: 480, roomy: true),
    (
      name: 'long label at large text scale on a narrow phone',
      label: longLabel,
      textScale: 2,
      width: 320,
      roomy: false,
    ),
  ];

  for (final c in cases) {
    testWidgets('extended new entry button fits the bottom bar: ${c.name}', (tester) async {
      await _pumpBar(tester, label: c.label, textScale: c.textScale, width: c.width);

      expect(tester.takeException(), isNull);

      final bar = tester.getRect(find.byType(BottomAppBar));
      final fab = tester.getRect(find.byType(FloatingActionButton));
      final save = tester.getRect(find.byType(FilledButton));

      // The button sits at the end of the screen, inside the bar's width
      expect(fab.right, lessThanOrEqualTo(bar.right));
      if (c.roomy) {
        expect(fab.left, greaterThanOrEqualTo(bar.left));
        // Nothing else in the bar is drawn under the button or its notch
        expect(save.right, lessThanOrEqualTo(fab.left), reason: 'save button must stay clear of the new entry button');
      }

      // The notch is a stadium around the button's actual bounds: the point just under the button's centre is cut out
      // of the bar, while the middle of the bar is not
      final barRect = bar.shift(-bar.topLeft);
      final fabInBar = fab.shift(-bar.topLeft);
      final outline = fabNotchShape.getOuterPath(barRect, fabInBar.inflate(4));
      expect(outline.contains(Offset(fabInBar.center.dx, fabInBar.center.dy + 16)), isFalse);
      expect(outline.contains(Offset(barRect.center.dx / 2, barRect.center.dy)), isTrue);
    });
  }
}
