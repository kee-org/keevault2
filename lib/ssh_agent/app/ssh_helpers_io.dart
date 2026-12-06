// The SSH helpers on desktop: they write Kee Vault's own environment.d file and LaunchAgent plist, and run `launchctl`
// and `git`. Only a file whose content Kee Vault wrote is ever replaced or removed. Paths come from the home directory
// passed in, so tests run in a temporary home.
import 'dart:io';

import 'package:keevault/logging/logger.dart';
import 'package:keevault/ssh_agent/app/config_snippets.dart';
import 'package:keevault/ssh_agent/app/ssh_helpers_base.dart';

SshHelpers createSshHelpers() => const IoSshHelpers();

final class IoSshHelpers implements SshHelpers {
  const IoSshHelpers();

  @override
  Future<SshHelperEnvironment> environment() async {
    final env = Platform.environment;
    final home = Platform.isWindows ? env['USERPROFILE'] : env['HOME'];
    return SshHelperEnvironment(
      homeDirectory: home == null || home.isEmpty ? null : home,
      systemdUserSession: Platform.isLinux && Directory('/run/systemd/system').existsSync(),
      macOS: Platform.isMacOS,
      windows: Platform.isWindows,
    );
  }

  @override
  Future<int?> run(String executable, List<String> arguments) async {
    try {
      final result = await Process.run(executable, arguments);
      return result.exitCode;
    } on ProcessException catch (error) {
      l.w('ssh helper: $executable could not start (${error.runtimeType})');
      return null;
    }
  }

  @override
  Future<OwnedFileState> environmentDState(String home) =>
      _stateOf(File(sshEnvironmentDPath(home)), isKeeVaultEnvironmentDFile);

  @override
  Future<OwnedFileOutcome> writeEnvironmentD(String home, String socketPath) =>
      _writeOwned(File(sshEnvironmentDPath(home)), environmentDFile(socketPath), isKeeVaultEnvironmentDFile);

  @override
  Future<OwnedFileOutcome> removeEnvironmentD(String home) =>
      _removeOwned(File(sshEnvironmentDPath(home)), isKeeVaultEnvironmentDFile);

  @override
  Future<OwnedFileState> launchAgentState(String home) =>
      _stateOf(File(sshLaunchAgentPath(home)), isKeeVaultLaunchAgentPlist);

  @override
  Future<OwnedFileOutcome> writeLaunchAgent(String home, String socketPath) => _writeOwned(
    File(sshLaunchAgentPath(home)),
    launchAgentPlist(socketPath, sshLaunchAgentLabel),
    isKeeVaultLaunchAgentPlist,
  );

  @override
  Future<OwnedFileOutcome> removeLaunchAgent(String home) =>
      _removeOwned(File(sshLaunchAgentPath(home)), isKeeVaultLaunchAgentPlist);
}

Future<OwnedFileState> _stateOf(File file, bool Function(String) isOurs) async {
  try {
    if (!await file.exists()) return OwnedFileState.absent;
  } on FileSystemException {
    return OwnedFileState.notOurs;
  }
  final existing = await _readOrNull(file);
  return existing != null && isOurs(existing) ? OwnedFileState.ours : OwnedFileState.notOurs;
}

/// The text of [file], or null when it cannot be read as text (then it is not one of ours).
Future<String?> _readOrNull(File file) async {
  try {
    return await file.readAsString();
  } on FileSystemException {
    return null;
  } on FormatException {
    return null;
  }
}

/// Writes [content] to [file], unless the file exists and is not one Kee Vault wrote.
Future<OwnedFileOutcome> _writeOwned(File file, String content, bool Function(String) isOurs) async {
  try {
    if (await file.exists()) {
      final existing = await _readOrNull(file);
      if (existing == null || !isOurs(existing)) return OwnedFileOutcome.notOurs;
    }
    await file.parent.create(recursive: true);
    await file.writeAsString(content, flush: true);
    return OwnedFileOutcome.written;
  } on FileSystemException catch (error) {
    l.e('ssh helper: writing a helper file failed (${error.runtimeType})');
    return OwnedFileOutcome.failed;
  }
}

/// Deletes [file], only if it exists and Kee Vault wrote it.
Future<OwnedFileOutcome> _removeOwned(File file, bool Function(String) isOurs) async {
  try {
    if (!await file.exists()) return OwnedFileOutcome.absent;
    final existing = await _readOrNull(file);
    if (existing == null || !isOurs(existing)) return OwnedFileOutcome.notOurs;
    await file.delete();
    return OwnedFileOutcome.removed;
  } on FileSystemException catch (error) {
    l.e('ssh helper: removing a helper file failed (${error.runtimeType})');
    return OwnedFileOutcome.failed;
  }
}
