// The SSH helpers where there is no file system or process (web). Nothing can be written or run.
import 'package:keevault/ssh_agent/app/ssh_helpers_base.dart';

/// The helpers for this platform. Here they report that nothing is available.
SshHelpers createSshHelpers() => const UnavailableSshHelpers();

/// Reports no home directory and refuses every write and command.
final class UnavailableSshHelpers implements SshHelpers {
  const UnavailableSshHelpers();

  @override
  Future<SshHelperEnvironment> environment() async => const SshHelperEnvironment();

  @override
  Future<int?> run(String executable, List<String> arguments) async => null;

  @override
  Future<OwnedFileState> environmentDState(String home) async => OwnedFileState.absent;

  @override
  Future<OwnedFileOutcome> writeEnvironmentD(String home, String socketPath) async => OwnedFileOutcome.failed;

  @override
  Future<OwnedFileOutcome> removeEnvironmentD(String home) async => OwnedFileOutcome.absent;

  @override
  Future<OwnedFileState> launchAgentState(String home) async => OwnedFileState.absent;

  @override
  Future<OwnedFileOutcome> writeLaunchAgent(String home, String socketPath) async => OwnedFileOutcome.failed;

  @override
  Future<OwnedFileOutcome> removeLaunchAgent(String home) async => OwnedFileOutcome.absent;
}
