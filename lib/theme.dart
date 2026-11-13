import 'package:flex_color_scheme/flex_color_scheme.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'config/platform.dart';

/// The [AppTheme] defines light and dark themes for the app.
///
/// Theme setup for FlexColorScheme package v8.
/// Use same major flex_color_scheme package version. If you use a
/// lower minor version, some properties may not be supported.
/// In that case, remove them after copying this theme to your
/// app or upgrade the package to version 8.2.0.
///
/// Use it in a [MaterialApp] like this:
///
/// MaterialApp(
///   theme: AppTheme.light,
///   darkTheme: AppTheme.dark,
/// );
abstract final class AppTheme {
  /// Material's typeface on every platform where Flutter would otherwise use a platform design language's own (San
  /// Francisco on Apple platforms, Segoe UI on Windows). Android already resolves to the system Roboto and iOS keeps San
  /// Francisco, so neither gets a font family. The fonts are bundled (assets/fonts) so that this works offline.
  static String? get platformFontFamily => KeeVaultPlatform.isWeb || KeeVaultPlatform.isDesktop ? 'Roboto' : null;

  // The FlexColorScheme defined light mode ThemeData.
  static ThemeData light = buildLight(fontFamily: platformFontFamily);

  // The FlexColorScheme defined dark mode ThemeData.
  static ThemeData dark = buildDark(fontFamily: platformFontFamily);

  // ThemeData.platform is deliberately left at Flutter's default (the real platform) so that page transitions, text
  // selection, scrolling and similar behaviours stay native. Only the visual appearance is Material everywhere.
  @visibleForTesting
  static ThemeData buildLight({String? fontFamily}) => FlexThemeData.light(
    // User defined custom colors made with FlexSchemeColor() API.
    colors: const FlexSchemeColor(
      primary: Color(0xFF1A466B),
      primaryContainer: Color(0xFFD0E4FF),
      secondary: Color(0xFFAC3306),
      secondaryContainer: Color(0xFFFFDBCF),
      tertiary: Color(0xFF006875),
      tertiaryContainer: Color(0xFF95F0FF),
      appBarColor: Color(0xFFFFDBCF),
      error: Color(0xFFBA1A1A),
      errorContainer: Color(0xFFFFDAD6),
    ),
    // Input color modifiers.
    usedColors: 1,
    // Component theme configurations for light mode.
    subThemesData: const FlexSubThemesData(
      interactionEffects: true,
      tintedDisabledControls: true,
      useM2StyleDividerInM3: true,
      inputDecoratorIsFilled: true,
      inputDecoratorBorderType: FlexInputBorderType.outline,
      alignedDropdown: true,
      bottomAppBarHeight: 48,
      navigationRailUseIndicator: true,
    ),
    // Direct ThemeData properties.
    visualDensity: FlexColorScheme.comfortablePlatformDensity,
    fontFamily: fontFamily,
    cupertinoOverrideTheme: const CupertinoThemeData(applyThemeToAll: true),
  );

  @visibleForTesting
  static ThemeData buildDark({String? fontFamily}) => FlexThemeData.dark(
    // User defined custom colors made with FlexSchemeColor() API.
    colors: const FlexSchemeColor(
      primary: Color(0xFF9FC9FF),
      primaryContainer: Color(0xFF00325B),
      primaryLightRef: Color(0xFF1A466B), // The color of light mode primary
      secondary: Color(0xFFFFB59D),
      secondaryContainer: Color(0xFF872100),
      secondaryLightRef: Color(0xFFAC3306), // The color of light mode secondary
      tertiary: Color(0xFF86D2E1),
      tertiaryContainer: Color(0xFF004E59),
      tertiaryLightRef: Color(0xFF006875), // The color of light mode tertiary
      appBarColor: Color(0xFFFFDBCF),
      error: Color(0xFFFFB4AB),
      errorContainer: Color(0xFF93000A),
    ),
    // Input color modifiers.
    usedColors: 1,
    // Component theme configurations for dark mode.
    subThemesData: const FlexSubThemesData(
      interactionEffects: true,
      tintedDisabledControls: true,
      blendOnColors: true,
      useM2StyleDividerInM3: true,
      inputDecoratorIsFilled: true,
      inputDecoratorBorderType: FlexInputBorderType.outline,
      alignedDropdown: true,
      bottomAppBarHeight: 48,
      navigationRailUseIndicator: true,
    ),
    // Direct ThemeData properties.
    visualDensity: FlexColorScheme.comfortablePlatformDensity,
    fontFamily: fontFamily,
    cupertinoOverrideTheme: const CupertinoThemeData(applyThemeToAll: true),
  );
}
