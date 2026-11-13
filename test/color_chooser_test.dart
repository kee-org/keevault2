import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/widgets/color_chooser.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('wraps onto more lines instead of overflowing when there is little room', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: Row(
            children: [
              const Text('Color'),
              Expanded(child: ColorChooser(onChangeColor: (_) {})),
            ],
          ),
        ),
      ),
    );
    final wide = tester.getSize(find.byType(ColorChooser)).height;
    tester.view.physicalSize = const Size(200, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(ColorChooser)).height, greaterThan(wide));
  });
}
