import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
// Patrol is only enabled in pubspec.yaml while tool/marketing/patrol.sh runs it.
// ignore: depend_on_referenced_packages
import 'package:patrol/patrol.dart';

import 'marketing_harness.dart';

// Scenes for the marketing screenshots. Run with tool/marketing/patrol.sh run integration_test/marketing_test.dart
// Each patrolTest is one scene so that --record-video gives one clip per scene. Each one takes its screenshot with
// $.takeNativeScreenshot(<scene id>), with no pauses. See RELEASE.md "Updating screenshots".
//
// Scene ids match the plan (kee-marketing/MARKETING_SCREENSHOTS_PLAN.md, 3.1.3).

void main() {
  patrolTest(
    'vault_entry_list_after_unlock',
    config: marketingTesterConfig,
    platformAutomatorConfig: marketingPlatformConfig,
    timeout: Timeout(Duration(seconds: 600)),
    ($) async {
      await launchAndUnlockDemoVault($);
      await $.takeNativeScreenshot('vault');
    },
  );

  patrolTest(
    'search_dark_mode_filter_typed_with_keyboard_up',
    config: marketingTesterConfig,
    platformAutomatorConfig: marketingPlatformConfig,
    timeout: Timeout(Duration(seconds: 600)),
    ($) async {
      await launchAndUnlockDemoVault($);
      await $.platform.mobile.enableDarkMode();
      await $.pumpAndSettle();

      // Tapping the field gives it focus, which brings up the soft keyboard on Android. The keyboard stays up
      // for the screenshot. "north" matches the two Northwind Mail entries by title.
      // enterText() goes through flutter_test's fake text input, so the soft keyboard never opens. The tap sends
      // TextInput.show to the real IME; the native enterText then types into the focused field without tapping it
      // again or dismissing the keyboard.
      await $(TextField).tap();
      await $.platform.mobile.enterTextByIndex(
        'north',
        index: 0,
        keyboardBehavior: KeyboardBehavior.alternative,
      );
      await $.pumpAndSettle();
      // The keyboard slides up natively, so give its animation time before the capture. The field keeps focus.
      await Future<void>.delayed(const Duration(milliseconds: 1500));
      await $.pumpAndSettle();

      await $.takeNativeScreenshot('search');

      await $.platform.mobile.disableDarkMode();
    },
  );

  patrolTest(
    'entry_one_time_code_and_notes',
    config: marketingTesterConfig,
    platformAutomatorConfig: marketingPlatformConfig,
    timeout: Timeout(Duration(seconds: 600)),
    ($) async {
      await launchAndUnlockDemoVault($);
      await $('Harbor Bank').scrollTo().tap();
      await $.pumpAndSettle();

      await $.takeNativeScreenshot('entry');
    },
  );

  patrolTest(
    'generator_single_password_with_presets',
    config: marketingTesterConfig,
    platformAutomatorConfig: marketingPlatformConfig,
    timeout: Timeout(Duration(seconds: 600)),
    ($) async {
      await launchAndUnlockDemoVault($);
      await openGenerator($);

      await $.takeNativeScreenshot('generator');
    },
  );

  patrolTest(
    'security_settings_screen',
    config: marketingTesterConfig,
    platformAutomatorConfig: marketingPlatformConfig,
    timeout: Timeout(Duration(seconds: 600)),
    ($) async {
      await launchAndUnlockDemoVault($);
      await openSettings($);

      await $.takeNativeScreenshot('security');
    },
  );
}
