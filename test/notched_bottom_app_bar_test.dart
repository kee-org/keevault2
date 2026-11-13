import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/widgets/bottom.dart' show fabNotchShape;
import 'package:keevault/widgets/notched_bottom_app_bar.dart';
import 'package:material_ui/material_ui.dart';

/// Set to true to run the same scenario against the stock bar, which fails it
const _stock = bool.fromEnvironment('STOCK_BAR');

void main() {
  Future<BuildContext> pumpScaffold(WidgetTester tester) async {
    late BuildContext inner;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              inner = context;
              return const SizedBox.expand();
            },
          ),
          bottomNavigationBar: _stock
              ? BottomAppBar(shape: fabNotchShape, child: const Text('bar'))
              : const NotchedBottomAppBar(shape: fabNotchShape, child: Text('bar')),
          floatingActionButton: FloatingActionButton.extended(onPressed: () {}, label: const Text('Entry')),
          floatingActionButtonLocation: FloatingActionButtonLocation.endDocked,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return inner;
  }

  testWidgets('hit testing the bar after its clip was invalidated outside painting does not throw', (tester) async {
    final context = await pumpScaffold(tester);
    final bar = tester.getRect(find.text('bar'));

    // What the scaffold does at every layout: tells the clipper that the geometry changed, so that the cached clip is
    // dropped. The next paint would make it again, but the mouse tracker hit tests before that.
    (Scaffold.geometryOf(context) as ChangeNotifier).notifyListeners();
    final result = HitTestResult();
    tester.binding.hitTestInView(result, bar.center, tester.view.viewId);
    expect(tester.takeException(), isNull);

    // and a paint makes the real clip again
    await tester.pump();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('the notch is still cut out around the docked button', (tester) async {
    await pumpScaffold(tester);
    final fab = tester.getRect(find.byType(FloatingActionButton));
    final shape = tester.renderObject<RenderPhysicalShape>(
      find.ancestor(of: find.text('bar'), matching: find.byType(PhysicalShape)),
    );
    // The path that was painted must not contain a point inside the button, but contains one at the bar's left
    final clip = shape.clipper!.getClip(shape.size);
    expect(clip.contains(shape.globalToLocal(fab.center)), isFalse);
    expect(clip.contains(const Offset(10, 70)), isTrue);
  }, skip: _stock);
}
