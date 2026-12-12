import 'package:material_ui/material_ui.dart';

/// A plain status bar for the phone and tablet captures: the time at 9:41, full signal and battery, and nothing else.
/// Drawn by the renderer (not by the app), so the same bar appears on every target. It is only for the store images
/// and is never shown in the app.
class MarketingStatusBar extends StatelessWidget {
  const MarketingStatusBar({
    super.key,
    required this.height,
    required this.brightness,
    required this.fontFamily,
    this.sideInset = 0,
  });

  final double height;
  final Brightness brightness;
  final String fontFamily;

  /// Space on each side for the rounded corners of the screen (iPhone), so the time and icons do not sit in them.
  final double sideInset;

  static const timeText = '9:41';

  @override
  Widget build(BuildContext context) {
    final color = brightness == Brightness.dark ? const Color(0xFFFFFFFF) : const Color(0xFF000000);
    final style = TextStyle(
      color: color,
      fontFamily: fontFamily,
      fontSize: height * 0.5,
      fontWeight: FontWeight.w600,
      height: 1,
      decoration: TextDecoration.none,
    );
    final iconSize = height * 0.62;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: SizedBox(
        height: height,
        child: Padding(
          padding: EdgeInsets.fromLTRB(sideInset + 22, 0, sideInset + 16, 0),
          child: Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(timeText, style: style),
                ),
              ),
              Icon(Icons.signal_cellular_alt, size: iconSize, color: color),
              SizedBox(width: height * 0.22),
              Icon(Icons.wifi, size: iconSize, color: color),
              SizedBox(width: height * 0.22),
              Icon(Icons.battery_full, size: iconSize, color: color),
            ],
          ),
        ),
      ),
    );
  }
}
