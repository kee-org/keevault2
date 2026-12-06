// The side effects behind the SSH helpers (environment.d, the LaunchAgent, `launchctl`, `git config`), as an interface.
// The io implementation is in ssh_helpers_io.dart; web and the other platforms get the stub. Every method that writes
// takes the home directory as a parameter, so tests write into a temporary home. Nothing here logs file content.
/// What this device offers the helpers. Asked of the implementation, so the UI shows only what can run here.
final class SshHelperEnvironment {
  const SshHelperEnvironment({
    this.homeDirectory,
    this.systemdUserSession = false,
    this.macOS = false,
    this.windows = false,
  });

  /// The absolute home directory, or null where there is no file system (web).
  final String? homeDirectory;

  /// `/run/systemd/system` exists (systemd is the init), so environment.d is read at login.
  final bool systemdUserSession;

  final bool macOS;
  final bool windows;
}

/// The result of writing or removing one of Kee Vault's own files.
enum OwnedFileOutcome {
  /// The file was written.
  written,

  /// The file was removed.
  removed,

  /// There was no file to remove.
  absent,

  /// A file is there that Kee Vault did not write, so it was left alone.
  notOurs,

  /// The file could not be written or removed.
  failed,
}

/// Whether a file at a helper's path is Kee Vault's own.
enum OwnedFileState { absent, ours, notOurs }

abstract class SshHelpers {
  /// What this device can do.
  Future<SshHelperEnvironment> environment();

  /// Runs [executable] with [arguments] directly (no shell). Returns the exit code, or null when it could not be started.
  Future<int?> run(String executable, List<String> arguments);

  /// The state of `<home>/.config/environment.d/60-keevault-ssh-agent.conf`.
  Future<OwnedFileState> environmentDState(String home);

  /// Writes the environment.d file for [socketPath]. Overwrites only a file that Kee Vault wrote before.
  Future<OwnedFileOutcome> writeEnvironmentD(String home, String socketPath);

  /// Removes the environment.d file, only if Kee Vault wrote it.
  Future<OwnedFileOutcome> removeEnvironmentD(String home);

  /// The state of `<home>/Library/LaunchAgents/<label>.plist`.
  Future<OwnedFileState> launchAgentState(String home);

  /// Writes the LaunchAgent plist for [socketPath]. Overwrites only a plist that Kee Vault wrote before.
  Future<OwnedFileOutcome> writeLaunchAgent(String home, String socketPath);

  /// Removes the LaunchAgent plist, only if Kee Vault wrote it.
  Future<OwnedFileOutcome> removeLaunchAgent(String home);
}
