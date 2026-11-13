import 'package:fluro/fluro.dart';
import 'package:material_ui/material_ui.dart';

import '../widgets/layout/layout_class.dart';
import 'app.dart';

/// Fluro's router, with pages in the wide layouts sliding in from the leading edge: the main menu is a side sheet that
/// slides in from there, and the screens it opens (help, settings, import and export and so on) continue that motion
/// instead of rising from the bottom as the phone layouts' pages do.
///
/// Everything that is not a plain push (replacing the stack when locking and unlocking, for example) and every caller
/// that asks for a particular transition is left alone.
class KeeVaultRouter extends FluroRouter {
  @override
  Future navigateTo(
    BuildContext context,
    String path, {
    bool replace = false,
    bool clearStack = false,
    bool maintainState = true,
    bool rootNavigator = false,
    TransitionType? transition,
    Duration? transitionDuration,
    RouteTransitionsBuilder? transitionBuilder,
    RouteSettings? routeSettings,
    bool? opaque,
  }) {
    if (transition == null && transitionBuilder == null && !replace && !clearStack && _wide(context)) {
      transition = TransitionType.inFromLeft;
    }
    return super.navigateTo(
      context,
      path,
      replace: replace,
      clearStack: clearStack,
      maintainState: maintainState,
      rootNavigator: rootNavigator,
      transition: transition,
      transitionDuration: transitionDuration,
      transitionBuilder: transitionBuilder,
      routeSettings: routeSettings,
      opaque: opaque,
    );
  }

  /// The calling context may belong to a menu that is on its way out, so ask the app's own navigator
  bool _wide(BuildContext context) {
    final navigatorContext = AppConfig.navigatorKey.currentContext;
    final target = navigatorContext ?? (context.mounted ? context : null);
    return target != null && useWideChrome(target);
  }
}
