import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/widgets/web_status_overlay.dart';
import 'package:material_ui/material_ui.dart';

class _Counter extends StatefulWidget {
  const _Counter();

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int count = 0;

  @override
  Widget build(BuildContext context) =>
      TextButton(onPressed: () => setState(() => count++), child: Text('count $count'));
}

Widget _app(ValueListenable<bool> ready, Future<void> Function() onRestart) => MaterialApp(
  localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
  supportedLocales: S.supportedLocales,
  builder: (context, child) => AppUpdateBar(updateReady: ready, onRestart: onRestart, child: child!),
  home: Scaffold(
    appBar: AppBar(title: const Text('Page title')),
    body: const Center(child: _Counter()),
  ),
);

void main() {
  testWidgets('the bar is above the page app bar, at most 1000 wide, and keeps the page state', (tester) async {
    tester.view.physicalSize = const Size(1600, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ready = ValueNotifier(false);
    await tester.pumpWidget(_app(ready, () async {}));
    await tester.tap(find.text('count 0'));
    await tester.pump();

    ready.value = true;
    await tester.pump();
    final message = find.textContaining('An update is ready');
    expect(message, findsOneWidget);
    expect(find.text('count 1'), findsOneWidget, reason: 'the page was not rebuilt from scratch');
    expect(tester.getBottomLeft(message).dy, lessThan(tester.getTopLeft(find.byType(AppBar)).dy));
    final row = find.ancestor(of: message, matching: find.byType(Row)).first;
    expect(tester.getSize(row).width, lessThanOrEqualTo(1000));

    ready.value = false;
    await tester.pump();
    expect(message, findsNothing);
    expect(find.text('count 1'), findsOneWidget);
    expect(tester.getTopLeft(find.byType(AppBar)).dy, 0);
  });

  testWidgets('restart hides the bar and offers it again if the update was not applied', (tester) async {
    final ready = ValueNotifier(true);
    final restart = Completer<void>();
    var restarts = 0;
    await tester.pumpWidget(
      _app(ready, () {
        restarts++;
        return restart.future;
      }),
    );
    await tester.tap(find.text('RESTART'));
    await tester.pump();
    expect(restarts, 1);
    expect(find.text('RESTART'), findsNothing);

    restart.complete();
    await tester.pump();
    expect(find.text('RESTART'), findsOneWidget);
  });
}
