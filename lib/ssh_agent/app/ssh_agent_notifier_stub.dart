// Platforms without the platform notifier (web, and any platform the io file does not cover): nothing is shown.
import 'package:keevault/ssh_agent/app/ssh_agent_notifier.dart';

/// The notifier for this platform. Here it does nothing.
SshAgentNotifier createSshAgentNotifier({Future<void> Function()? focusWindow}) => const SshAgentNoopNotifier();
