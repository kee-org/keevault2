import 'package:material_ui/material_ui.dart';

import '../../config/platform_capabilities.dart';

/// How much room the app has, which decides how many panes the vault screen shows.
enum LayoutClass {
  /// Under 600 dp: the single pane layout that phones have always had
  compact,

  /// 600 to 1199 dp: entry list and entry details side by side, filters in a drawer
  medium,

  /// 1200 dp and over: filters, entry list and entry details side by side
  expanded;

  static LayoutClass forWidth(double width) {
    if (width < 600) return LayoutClass.compact;
    if (width < 1200) return LayoutClass.medium;
    return LayoutClass.expanded;
  }

  bool get isWide => this != LayoutClass.compact;
}

/// Widest the content of the full-screen pages (settings, import/export, ...) is allowed to be
const double maxPageContentWidth = 840;

/// Whether the screen is laid out for a wide window (web and desktop only). Full screen pages then have the main menu as a
/// button at the top left that opens a side sheet, instead of a button in a bar at the bottom that opens a bottom sheet.
bool useWideChrome(BuildContext context) =>
    PlatformCapabilities.current.usesWideLayouts && LayoutClass.forWidth(MediaQuery.sizeOf(context).width).isWide;
