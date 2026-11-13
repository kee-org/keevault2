import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('typeface', () {
    test('Roboto is applied to every text style when requested (web and desktop)', () {
      for (final theme in [AppTheme.buildLight(fontFamily: 'Roboto'), AppTheme.buildDark(fontFamily: 'Roboto')]) {
        for (final style in [
          theme.textTheme.bodyMedium,
          theme.textTheme.titleLarge,
          theme.textTheme.labelSmall,
          theme.primaryTextTheme.bodyMedium,
        ]) {
          expect(style!.fontFamily, 'Roboto');
        }
      }
    });

    test('no font family is forced where the platform default should be kept (Android, iOS)', () {
      // Whatever Flutter would choose for the platform: San Francisco on Apple platforms, the system font elsewhere
      final platformDefault = ThemeData(platform: defaultTargetPlatform).textTheme.bodyMedium!.fontFamily;
      expect(AppTheme.buildLight().textTheme.bodyMedium!.fontFamily, platformDefault);
      expect(AppTheme.buildDark().textTheme.bodyMedium!.fontFamily, platformDefault);
    });

    test('the font family follows the platform, and the test host here is a desktop', () {
      // flutter test runs on the VM of a desktop OS. On mobile, platformFontFamily is null (covered by KeeVaultPlatform).
      expect(AppTheme.platformFontFamily, 'Roboto');
      expect(AppTheme.light.textTheme.bodyMedium!.fontFamily, 'Roboto');
      expect(AppTheme.dark.textTheme.bodyMedium!.fontFamily, 'Roboto');
    });
  });

  group('platform behaviour is left alone (spec 7.17)', () {
    test('ThemeData.platform is Flutter\'s default, not overridden', () {
      expect(AppTheme.buildLight().platform, defaultTargetPlatform);
      expect(AppTheme.buildDark().platform, defaultTargetPlatform);
    });

    test('no custom page transitions are installed', () {
      final defaults = ThemeData(platform: defaultTargetPlatform).pageTransitionsTheme;
      expect(AppTheme.buildLight().pageTransitionsTheme.builders.keys, defaults.builders.keys);
    });

    test('density follows the platform', () {
      expect(AppTheme.buildLight().visualDensity, FlexColorScheme.comfortablePlatformDensity);
    });

    test('Cupertino pieces take the Material colour scheme', () {
      final theme = AppTheme.buildLight();
      expect(theme.cupertinoOverrideTheme?.applyThemeToAll, isTrue);
    });
  });
}
