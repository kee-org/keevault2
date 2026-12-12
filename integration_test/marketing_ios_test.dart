import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:flutter_test/flutter_test.dart';
// Added to dev_dependencies only while tool/marketing/ios_native.sh runs this test.
// ignore: depend_on_referenced_packages
import 'package:integration_test/integration_test.dart';
import 'package:keevault/widgets/kee_vault_app.dart';
import 'package:material_ui/material_ui.dart';

import 'marketing_setup.dart';

// Native marketing captures on the iOS simulator: the scenes that show something iOS draws, not the app (the software
// keyboard). Everything else is rendered in-process (test/marketing). Patrol 4 cannot take iOS screenshots, so the
// screenshot is taken by the host: run through tool/marketing/ios_native.sh, which boots the simulator, sets its status
// bar and appearance, and runs `xcrun simctl io <device> screenshot` each time this test asks for a capture.
//
// Plain integration_test (no Patrol): the host script adds integration_test to dev_dependencies for the run only.

/// The folder the host script watches. The simulator shares the Mac's file system, so the app writes there directly.
const _captureDir = String.fromEnvironment('MARKETING_CAPTURE_DIR');

/// The scenes to take, comma separated (the script passes them). Empty means all.
const _scenes = String.fromEnvironment('MARKETING_SCENES');

bool _wanted(String scene) => _scenes.isEmpty || _scenes.split(',').map((s) => s.trim()).contains(scene);

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // Frames are drawn as they are on a device, so the screenshot shows what the app shows (not only pumped frames).
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('search', skip: !_wanted('search'), (tester) async {
    await _launchAndUnlock(tester);

    // A real keyboard: flutter_test's fake text input is taken away, so the tap on the field shows iOS's own keyboard.
    tester.testTextInput.unregister();
    await tester.tap(find.byType(TextField).first);
    await _pumpFor(tester, const Duration(milliseconds: 500));
    // The term is given to the field as the keyboard would give it. "north" matches the two Northwind Mail entries.
    final editable = tester.state<EditableTextState>(find.byType(EditableText).first);
    editable.userUpdateTextEditingValue(
      const TextEditingValue(text: 'north', selection: TextSelection.collapsed(offset: 5)),
      SelectionChangedCause.keyboard,
    );
    await _pumpUntil(tester, find.text('Northwind Mail (work)'));
    expect(find.text('Harbor Bank'), findsNothing, reason: 'the list is filtered');
    // The keyboard slides up natively; let it finish.
    await _pumpFor(tester, const Duration(seconds: 2));

    await _capture(tester, 'search');
  });
}

/// Starts the app with the demo vault and unlocks it. Leaves the entry list on screen.
Future<void> _launchAndUnlock(WidgetTester tester) async {
  await prepareMarketingApp();
  await tester.pumpWidget(KeeVaultApp(navigatorKey: GlobalKey<NavigatorState>()));
  // The first launch after the simulator starts can be slow
  await _pumpUntil(tester, find.text('Unlock'), timeout: const Duration(minutes: 3));
  await tester.enterText(find.byType(TextField).first, marketingDemoPassword);
  await tester.tap(find.text('Unlock'));
  await _pumpUntil(tester, find.text('Northwind Mail (personal)'), timeout: const Duration(minutes: 2));
  // Turned on only after unlocking, so the unlock screen never shows the biometric prompt.
  await Settings.setValue('biometrics-enabled', true);
  await _pumpFor(tester, const Duration(seconds: 1));
}

/// Asks the host for a screenshot named [scene] and waits until it has been taken.
Future<void> _capture(WidgetTester tester, String scene) async {
  if (_captureDir.isEmpty)
    throw StateError('MARKETING_CAPTURE_DIR is not set: run through tool/marketing/ios_native.sh');
  final done = File('$_captureDir/$scene.done');
  if (done.existsSync()) done.deleteSync();
  File('$_captureDir/$scene.request').writeAsStringSync(scene, flush: true);
  final deadline = DateTime.now().add(const Duration(seconds: 60));
  while (!done.existsSync()) {
    if (DateTime.now().isAfter(deadline)) throw TimeoutException('the host did not take the $scene screenshot');
    await _pumpFor(tester, const Duration(milliseconds: 200));
  }
}

/// Pumps frames in real time until [finder] finds something.
Future<void> _pumpUntil(WidgetTester tester, Finder finder, {Duration timeout = const Duration(seconds: 60)}) async {
  final deadline = DateTime.now().add(timeout);
  while (finder.evaluate().isEmpty) {
    if (DateTime.now().isAfter(deadline)) {
      final onScreen = find.byType(Text).evaluate().map((e) => (e.widget as Text).data).whereType<String>().toList();
      final types = tester.allWidgets.map((w) => w.runtimeType.toString()).toSet().take(80).toList();
      // A screenshot of what is on screen instead, kept in the sync folder (debug-*.png)
      await _capture(tester, 'debug-timeout');
      throw TimeoutException('not found: $finder. Texts on screen: $onScreen. Widgets: $types');
    }
    await _pumpFor(tester, const Duration(milliseconds: 100));
  }
}

/// Lets [duration] pass in real time, drawing frames as they are scheduled. (pumpAndSettle would never settle while a
/// text cursor blinks.)
Future<void> _pumpFor(WidgetTester tester, Duration duration) async {
  await tester.runAsync(() => Future<void>.delayed(duration));
  await tester.pump();
}
