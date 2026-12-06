import 'package:flutter/widgets.dart';
import 'package:keevault/ssh_agent/ssh_agent_controller.dart';

/// Gives the widgets below the app the SSH agent. The controller is created after the first frame (see
/// `KeeVaultAppState._initSshAgent`), so the app passes a holder that is filled in later, and the widgets that read the
/// controller rebuild when it arrives. Copies `KeeControllerScope`.
class SshAgentScope extends InheritedNotifier<ValueNotifier<SshAgentController?>> {
  const SshAgentScope({super.key, required ValueNotifier<SshAgentController?> holder, required super.child})
    : super(notifier: holder);

  /// The controller, or null before it has started, and on platforms without an agent. Registers the caller for
  /// changes.
  static SshAgentController? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SshAgentScope>()?.notifier?.value;

  /// The controller as it is now, for event handlers. Does not register the caller for changes.
  static SshAgentController? read(BuildContext context) =>
      context.findAncestorWidgetOfExactType<SshAgentScope>()?.notifier?.value;
}
