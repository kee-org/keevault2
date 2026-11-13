import 'package:flutter/widgets.dart';
import 'package:keevault/kprpc/kprpc_controller.dart';

/// Gives the widgets below the app the Kee connection. The controller is created after the first frame (see
/// `KeeVaultAppState._initKprpc`), so the app passes a holder that is filled in later, and the widgets that read the
/// controller rebuild when it arrives.
class KeeControllerScope extends InheritedNotifier<ValueNotifier<KprpcController?>> {
  const KeeControllerScope({super.key, required ValueNotifier<KprpcController?> holder, required super.child})
    : super(notifier: holder);

  /// The controller, or null before it has started, and on platforms without Kee. Registers the caller for changes.
  static KprpcController? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<KeeControllerScope>()?.notifier?.value;

  /// The controller as it is now, for event handlers. Does not register the caller for changes.
  static KprpcController? read(BuildContext context) =>
      context.findAncestorWidgetOfExactType<KeeControllerScope>()?.notifier?.value;
}
