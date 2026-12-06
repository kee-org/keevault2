// Shared access for the SSH config and Git signing helpers (plan "The six-key problem", "Discovery"). The helpers do
// their file and process work through [sshHelpers], which tests replace with a fake.
import 'package:flutter/widgets.dart';
import 'package:keevault/ssh_agent/app/ssh_helpers.dart';
import 'package:keevault/ssh_agent/ssh_agent_controller.dart';
import 'package:keevault/widgets/ssh_agent/ssh_agent_scope.dart';

/// The helpers for this platform. Replace in tests.
SshHelpers sshHelpers = createSshHelpers();

/// The agent's socket for `IdentityAgent` (with `~` for the home directory), or null when the agent is not listening.
String? runningAgentDisplayPath(BuildContext context) {
  final status = SshAgentScope.of(context)?.status.value;
  return status is SshAgentStatusRunning ? status.displayPath : null;
}

/// The agent's socket path as the program uses it, or null when the agent is not listening.
String? runningAgentPath(BuildContext context) {
  final status = SshAgentScope.of(context)?.status.value;
  return status is SshAgentStatusRunning ? status.path : null;
}

/// Turns a home directory's backslashes into slashes, so that a path shown to the user is the same on every platform.
String forwardSlashes(String path) => path.replaceAll(r'\', '/');
