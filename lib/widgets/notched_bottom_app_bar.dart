import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// A [BottomAppBar] with a notch for a docked floating action button, minus a debug-mode crash.
///
/// The stock bar clips itself with a clipper that reads [Scaffold.geometryOf], which asserts that it is only read during
/// the paint phase. But a clip is also needed to hit test the bar, and that happens outside painting (the mouse tracker
/// after each frame, pointer events), whenever the cached clip has been invalidated since it was last painted, which the
/// scaffold does at every layout. The assertion then throws from inside the mouse tracker's device update, which leaves its
/// "update in progress" flag set, so every later frame fails another assertion and the app is unusable (debug and profile
/// builds only; release builds have no such assertion and this class behaves like the stock bar there too).
///
/// Outside painting this uses the notch of the last clip instead, and asks for a new clip, which the next paint makes
/// from the real geometry.
///
/// Colours, height and elevation follow the Material 3 defaults and the [BottomAppBarTheme].
class NotchedBottomAppBar extends StatefulWidget {
  const NotchedBottomAppBar({super.key, required this.shape, this.notchMargin = 4.0, this.padding, this.child});

  final NotchedShape shape;
  final double notchMargin;

  /// Space around the child. Overrides the theme's padding, which is 12 above and below by default.
  final EdgeInsetsGeometry? padding;
  final Widget? child;

  @override
  State<NotchedBottomAppBar> createState() => _NotchedBottomAppBarState();
}

class _NotchedBottomAppBarState extends State<NotchedBottomAppBar> {
  late ValueListenable<ScaffoldGeometry> _geometry;
  final GlobalKey _materialKey = GlobalKey();
  final _reclip = _Reclip();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _geometry = Scaffold.geometryOf(context);
  }

  @override
  void dispose() {
    _reclip.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final babTheme = BottomAppBarTheme.of(context);
    final scheme = theme.colorScheme;
    final hasFab = Scaffold.of(context).hasFloatingActionButton;
    final CustomClipper<Path> clipper = hasFab
        ? _NotchClipper(
            geometry: _geometry,
            reclip: _reclip,
            shape: widget.shape,
            materialKey: _materialKey,
            notchMargin: widget.notchMargin,
          )
        : const ShapeBorderClipper(shape: RoundedRectangleBorder());
    final elevation = babTheme.elevation ?? 3.0;
    final color = babTheme.color ?? scheme.surfaceContainer;
    final effectiveColor = ElevationOverlay.applySurfaceTint(
      color,
      babTheme.surfaceTintColor ?? Colors.transparent,
      elevation,
    );
    return PhysicalShape(
      clipper: clipper,
      elevation: elevation,
      shadowColor: babTheme.shadowColor ?? Colors.transparent,
      color: effectiveColor,
      child: Material(
        key: _materialKey,
        type: MaterialType.transparency,
        child: SafeArea(
          child: SizedBox(
            height: babTheme.height ?? 80.0,
            child: Padding(
              padding:
                  widget.padding ?? babTheme.padding ?? const EdgeInsets.symmetric(vertical: 12.0, horizontal: 16.0),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Per bar: asks the clip to be made again, and remembers the last notch made from real geometry
class _Reclip extends ChangeNotifier {
  Path? lastPath;
  Size? lastSize;
  bool _disposed = false;

  void request() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class _NotchClipper extends CustomClipper<Path> {
  _NotchClipper({
    required this.geometry,
    required this.reclip,
    required this.shape,
    required this.materialKey,
    required this.notchMargin,
  }) : super(reclip: Listenable.merge([geometry, reclip]));

  final ValueListenable<ScaffoldGeometry> geometry;
  final _Reclip reclip;
  final NotchedShape shape;
  final GlobalKey materialKey;
  final double notchMargin;

  double _barTop(ScaffoldGeometry g) {
    final top = g.bottomNavigationBarTop;
    if (top != null) return top;
    final box = materialKey.currentContext?.findRenderObject() as RenderBox?;
    return box?.localToGlobal(Offset.zero).dy ?? 0;
  }

  @override
  Path getClip(Size size) {
    final ScaffoldGeometry g;
    try {
      g = geometry.value;
    } on FlutterError {
      return _outsidePaint(size);
    } on TypeError {
      return _outsidePaint(size);
    }
    // The button's bounding rectangle in the coordinate system whose origin is the bar's top left corner
    final button = g.floatingActionButtonArea?.translate(0.0, _barTop(g) * -1.0);
    final path = shape.getOuterPath(Offset.zero & size, button?.inflate(notchMargin));
    reclip.lastPath = path;
    reclip.lastSize = size;
    return path;
  }

  Path _outsidePaint(Size size) {
    // Cannot notify now: this is inside a hit test
    scheduleMicrotask(reclip.request);
    final last = reclip.lastPath;
    return reclip.lastSize == size && last != null ? last : (Path()..addRect(Offset.zero & size));
  }

  @override
  bool shouldReclip(_NotchClipper oldClipper) {
    return oldClipper.geometry != geometry || oldClipper.shape != shape || oldClipper.notchMargin != notchMargin;
  }
}
