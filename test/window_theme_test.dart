import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/desktop/window_theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.keevault.keevault/window_theme');
  late List<MethodCall> calls;

  setUp(() {
    calls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  test('modes are sent under the names the native side expects', () async {
    await applyWindowTheme(ThemeMode.dark);
    await applyWindowTheme(ThemeMode.light);
    await applyWindowTheme(ThemeMode.system);
    expect(calls.map((c) => c.method).toSet(), {'setMode'});
    expect(calls.map((c) => c.arguments), ['dark', 'light', 'system']);
  });

  test('a platform without the channel is not an error', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    await applyWindowTheme(ThemeMode.dark);
  });

  testWidgets('the sync widget sends the mode at start and again only when it changes', (tester) async {
    Widget app(ThemeMode mode) => WindowThemeSync(
      mode: mode,
      enabled: true,
      child: const Directionality(textDirection: TextDirection.ltr, child: SizedBox()),
    );
    await tester.pumpWidget(app(ThemeMode.system));
    await tester.pumpWidget(app(ThemeMode.system));
    await tester.pumpWidget(app(ThemeMode.dark));
    await tester.pump();
    expect(calls.map((c) => c.arguments), ['system', 'dark']);
  });

  testWidgets('it does nothing where it is disabled (every platform but Windows)', (tester) async {
    await tester.pumpWidget(
      const WindowThemeSync(
        mode: ThemeMode.dark,
        enabled: false,
        child: Directionality(textDirection: TextDirection.ltr, child: SizedBox()),
      ),
    );
    expect(calls, isEmpty);
  });
}
