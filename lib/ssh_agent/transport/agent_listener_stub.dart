// Used where there is no socket transport (the web). Windows gets its own transport in stage 3A.
import 'package:keevault/ssh_agent/agent/request_handler.dart';
import 'package:keevault/ssh_agent/transport/agent_listener.dart';
import 'package:keevault/ssh_agent/transport/socket_paths.dart';

SshAgentListener createSshAgentListener({
  required String path,
  required SshAgentRequestHandler handler,
  required int maxConnections,
  void Function(String)? log,
  bool pageantPipe = false,
  bool pageantWindow = false,
}) => _UnsupportedSshAgentListener(path);

SshAgentSocketLocation? defaultSshAgentSocketLocation() => null;

final class _UnsupportedSshAgentListener implements SshAgentListener {
  const _UnsupportedSshAgentListener(this.path);

  @override
  final String path;

  @override
  Future<SshAgentListenerStartResult> start() async => const SshAgentListenerStartResult(
    SshAgentListenerStartStatus.unsupported,
    'The SSH agent is not available on this platform',
  );

  @override
  Future<void> stop() async {}

  @override
  bool get running => false;
}
