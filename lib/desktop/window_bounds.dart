import 'dart:math' as math;

/// Position and size of the desktop window in logical pixels. The position is absent where the platform does not let
/// applications place windows (Wayland) or the saved position is no longer on any screen.
class WindowBounds {
  const WindowBounds({this.x, this.y, required this.width, required this.height});

  final double? x;
  final double? y;
  final double width;
  final double height;

  bool get hasPosition => x != null && y != null;

  @override
  bool operator ==(Object other) =>
      other is WindowBounds && other.x == x && other.y == y && other.width == width && other.height == height;

  @override
  int get hashCode => Object.hash(x, y, width, height);

  @override
  String toString() => hasPosition ? '$x,$y,$width,$height' : ',,$width,$height';

  static WindowBounds? tryParse(String? text) {
    if (text == null) return null;
    final parts = text.split(',');
    if (parts.length != 4) return null;
    final width = double.tryParse(parts[2]);
    final height = double.tryParse(parts[3]);
    if (width == null || height == null || !width.isFinite || !height.isFinite || width <= 0 || height <= 0) {
      return null;
    }
    return WindowBounds(x: double.tryParse(parts[0]), y: double.tryParse(parts[1]), width: width, height: height);
  }

  /// Makes saved bounds safe to apply: not smaller than [minWidth] x [minHeight], not larger than the biggest screen, and
  /// with the position dropped unless the top left area of the window is on some screen (a monitor may have been
  /// unplugged since the bounds were saved). [screens] are the visible rectangles of the connected displays.
  WindowBounds sanitized({required double minWidth, required double minHeight, required List<ScreenArea> screens}) {
    var w = math.max(width, minWidth);
    var h = math.max(height, minHeight);
    if (screens.isNotEmpty) {
      final maxW = screens.map((s) => s.width).reduce(math.max);
      final maxH = screens.map((s) => s.height).reduce(math.max);
      w = math.min(w, math.max(maxW, minWidth));
      h = math.min(h, math.max(maxH, minHeight));
    }
    var px = x;
    var py = y;
    if (px != null && py != null) {
      // Require the title bar area (a strip at the top) to be reachable so that the window can always be moved
      final visible = screens.any((s) => s.containsPoint(px! + 100, py! + 10));
      if (!visible) {
        px = null;
        py = null;
      }
    }
    return WindowBounds(x: px, y: py, width: w, height: h);
  }
}

class ScreenArea {
  const ScreenArea(this.x, this.y, this.width, this.height);

  final double x;
  final double y;
  final double width;
  final double height;

  bool containsPoint(double px, double py) => px >= x && px < x + width && py >= y && py < y + height;
}
