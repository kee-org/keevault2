import 'package:material_ui/material_ui.dart';

/// The widest a toast (snack bar) or an in-app message banner is, so that a wide window does not stretch it across the
/// whole screen.
const double maxToastWidth = 1000;

/// The theme for a window [width] wide: from [maxToastWidth] + 32 up, snack bars float and are [maxToastWidth] wide,
/// centred. Narrower windows keep the default snack bar layout.
ThemeData withCappedToastWidth(ThemeData theme, double width) {
  if (width <= maxToastWidth + 32) return theme;
  return theme.copyWith(
    snackBarTheme: theme.snackBarTheme.copyWith(
      behavior: SnackBarBehavior.floating,
      insetPadding: EdgeInsets.symmetric(horizontal: (width - maxToastWidth) / 2, vertical: 16),
    ),
  );
}
