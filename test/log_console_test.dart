import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/logging/log_buffer.dart';
import 'package:keevault/logging/log_console.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final original = PlatformCapabilities.current;
  tearDown(() => PlatformCapabilities.current = original);

  Future<void> pump(WidgetTester tester, PlatformCapabilities capabilities) async {
    PlatformCapabilities.current = capabilities;
    LogBuffer.init();
    SharedPreferences.setMockInitialValues({});
    await Settings.init(cacheProvider: SharePreferenceCache());
    await CurrentStrings.load(const Locale('en'));
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: S.supportedLocales,
        home: LogConsole(),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('the Autofill logging option is only offered where there is autofill', (tester) async {
    await pump(tester, PlatformCapabilities.forPlatform(isAndroid: true, iapGooglePlay: true));
    expect(find.text('Enable Autofill logging'), findsOneWidget);
    await pump(tester, PlatformCapabilities.forPlatform(isIOS: true, iapAppleAppStore: true));
    expect(find.text('Enable Autofill logging'), findsOneWidget);
    for (final capabilities in [
      PlatformCapabilities.forPlatform(isWeb: true),
      PlatformCapabilities.forPlatform(isLinux: true),
      PlatformCapabilities.forPlatform(isWindows: true),
      PlatformCapabilities.forPlatform(isMacOS: true),
    ]) {
      await pump(tester, capabilities);
      expect(find.text('Enable Autofill logging'), findsNothing);
      expect(find.text('Delete'), findsOneWidget); // the rest of the screen is still there
    }
    // let the console's own timers finish
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}
