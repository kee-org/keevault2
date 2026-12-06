// Text for the helpers that point ssh, git and the login session at the vault's agent: the `~/.ssh/config` block, the
// `git config` commands, the allowed signers line, and the files the environment helpers write. Pure Dart, no I/O, so
// the quoting and the file contents are unit tested, and the same text is shown and written.
library;

import 'package:path/path.dart' as p;

/// The first line of the environment.d file Kee Vault writes. Kee Vault removes only a file that starts with it.
const String sshEnvironmentDMarker = '# Kee Vault SSH agent';

/// The file name in `~/.config/environment.d/` (systemd user environment generators read every `*.conf` there).
const String sshEnvironmentDFileName = '60-keevault-ssh-agent.conf';

/// The comment in the LaunchAgent plist. Kee Vault removes only a plist that contains it.
const String sshLaunchAgentMarker = '<!-- Kee Vault SSH agent';

/// The launchd label of the LaunchAgent (the file is `<label>.plist` in `~/Library/LaunchAgents`).
const String sshLaunchAgentLabel = 'com.keevault.keevault.ssh-auth-sock';

/// The environment variable Kee Vault sets for other programs.
const String sshAuthSockVariable = 'SSH_AUTH_SOCK';

/// The Windows OpenSSH programs in System32. Git for Windows ships its own ssh, which does not reach the vault's pipe.
const String windowsSystemSshPath = 'C:/Windows/System32/OpenSSH/ssh.exe';
const String windowsSystemSshKeygenPath = 'C:/Windows/System32/OpenSSH/ssh-keygen.exe';

final RegExp _hostPatternForbidden = RegExp(r'''[\s"'\\#,=]''');
final RegExp _shellSafe = RegExp(r'^[A-Za-z0-9_./:@%+,=~-]+$');
final RegExp _signingEmail = RegExp(r'^[^\s@"*?!,\[\]\\]+@[^\s@"*?!,\[\]\\]+$');

/// True when [host] can be a `Host` pattern in `ssh_config`: not empty, and no whitespace, quotes, backslashes, `#`,
/// commas or `=` (which would end or change the line). Wildcards (`*`, `?`) and a leading `!` are allowed.
bool isValidSshHostPattern(String host) =>
    host.isNotEmpty &&
    host.length <= 255 &&
    !_hostPatternForbidden.hasMatch(host) &&
    !host.contains(RegExp(r'[\x00-\x1f\x7f]'));

/// True when [email] can be a principal in an allowed signers file (no whitespace, and none of the pattern characters
/// that ssh-keygen reads as wildcards or lists).
bool isValidSigningEmail(String email) => _signingEmail.hasMatch(email);

/// A value for `ssh_config`, in double quotes. OpenSSH reads `\\` and `\"` inside quotes, so those are escaped.
String sshConfigValue(String value) => '"${value.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';

/// The agent path as `ssh_config` and Windows programs take it: a named pipe `\\.\pipe\name` becomes `//./pipe/name`.
String sshAgentPathForConfig(String path) => path.startsWith(r'\\.\pipe\') ? path.replaceAll(r'\', '/') : path;

/// A `~/.ssh/config` block for one key: the [hosts] it is offered to, the public key file ssh reads for its name
/// ([publicKeyPath], for example `~/.ssh/id_ed25519.pub`), `IdentitiesOnly yes` so that ssh offers only this key to
/// those hosts, and `IdentityAgent` with [agentPath] when the agent is running. [user] adds `User`.
///
/// Throws [ArgumentError] when [hosts] is empty or a host is not a valid pattern (see [isValidSshHostPattern]).
String sshConfigBlockForKey({
  required List<String> hosts,
  required String publicKeyPath,
  String? agentPath,
  String? user,
}) {
  if (hosts.isEmpty) {
    throw ArgumentError.value(hosts, 'hosts', 'at least one host is needed');
  }
  for (final host in hosts) {
    if (!isValidSshHostPattern(host)) {
      throw ArgumentError.value(host, 'hosts', 'not a valid ssh_config host pattern');
    }
  }
  return [
    'Host ${hosts.join(' ')}',
    if (user != null && user.isNotEmpty) '  User ${sshConfigValue(user)}',
    '  IdentityFile ${sshConfigValue(publicKeyPath)}',
    '  IdentitiesOnly yes',
    if (agentPath != null) '  IdentityAgent ${sshConfigValue(sshAgentPathForConfig(agentPath))}',
  ].join('\n');
}

/// One `git config --global` command. [arguments] is what runs (no shell); [display] is the same command as text.
final class GitConfigCommand {
  const GitConfigCommand(this.key, this.value);

  final String key;
  final String value;

  List<String> get arguments => ['config', '--global', key, value];

  /// The command that undoes this one.
  List<String> get unsetArguments => ['config', '--global', '--unset', key];

  String get display => 'git config --global $key ${shellWord(value)}';

  String get unsetDisplay => 'git config --global --unset $key';
}

/// The commands that make Git sign with [publicKeyPath] (an absolute path, the `.pub` file the user saved) and verify
/// with [allowedSignersPath]. On Windows ([windowsSystemOpenSsh]) it also points `core.sshCommand` and `gpg.ssh.program`
/// at the System32 OpenSSH programs. `commit.gpgsign` is not here: see [gitCommitSignCommand].
List<GitConfigCommand> gitSigningCommands({
  required String publicKeyPath,
  required String allowedSignersPath,
  required bool windowsSystemOpenSsh,
}) => [
  const GitConfigCommand('gpg.format', 'ssh'),
  GitConfigCommand('user.signingkey', publicKeyPath),
  GitConfigCommand('gpg.ssh.allowedSignersFile', allowedSignersPath),
  if (windowsSystemOpenSsh) ...const [
    GitConfigCommand('core.sshCommand', windowsSystemSshPath),
    GitConfigCommand('gpg.ssh.program', windowsSystemSshKeygenPath),
  ],
];

/// Makes every commit signed. Off by default: the user chooses it separately.
GitConfigCommand gitCommitSignCommand() => const GitConfigCommand('commit.gpgsign', 'true');

/// One line of an allowed signers file: `<email> <authorized_keys line of the public key>` (Git 2.34+).
String allowedSignersLine({required String email, required String publicKeyLine}) => '$email ${publicKeyLine.trim()}';

/// The content of `~/.config/environment.d/60-keevault-ssh-agent.conf` for [socketPath] (absolute). The first line is
/// the marker that lets Kee Vault recognise its own file later.
String environmentDFile(String socketPath) =>
    '$sshEnvironmentDMarker: sets $sshAuthSockVariable for new login sessions. Remove it from Kee Vault settings.\n'
    '$sshAuthSockVariable=${_envValue(socketPath)}\n';

/// True when [content] is a file Kee Vault wrote as its environment.d file.
bool isKeeVaultEnvironmentDFile(String content) => content.startsWith(sshEnvironmentDMarker);

/// A LaunchAgent plist that runs `/bin/launchctl setenv SSH_AUTH_SOCK <socketPath>` at every login. [label] names the
/// job. The path is XML-escaped and passed as an argument, so no shell reads it.
String launchAgentPlist(String socketPath, String label) {
  final e = _xmlEscape;
  return '<?xml version="1.0" encoding="UTF-8"?>\n'
      '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n'
      '<!-- Kee Vault SSH agent: sets SSH_AUTH_SOCK at login. Safe to remove. -->\n'
      '<plist version="1.0">\n'
      '<dict>\n'
      '  <key>Label</key>\n'
      '  <string>${e(label)}</string>\n'
      '  <key>ProgramArguments</key>\n'
      '  <array>\n'
      '    <string>/bin/launchctl</string>\n'
      '    <string>setenv</string>\n'
      '    <string>$sshAuthSockVariable</string>\n'
      '    <string>${e(socketPath)}</string>\n'
      '  </array>\n'
      '  <key>RunAtLoad</key>\n'
      '  <true/>\n'
      '</dict>\n'
      '</plist>\n';
}

/// True when [content] is a LaunchAgent plist Kee Vault wrote.
bool isKeeVaultLaunchAgentPlist(String content) => content.contains(sshLaunchAgentMarker);

/// `<home>/.config/environment.d/60-keevault-ssh-agent.conf`, the file [environmentDFile] is written to.
String sshEnvironmentDPath(String home) => p.join(home, '.config', 'environment.d', sshEnvironmentDFileName);

/// `<home>/Library/LaunchAgents/<label>.plist`, where the LaunchAgent is installed.
String sshLaunchAgentPath(String home, {String label = sshLaunchAgentLabel}) =>
    p.join(home, 'Library', 'LaunchAgents', '$label.plist');

/// A word for a POSIX shell: plain when it has no special characters, otherwise in double quotes.
String shellWord(String value) {
  if (_shellSafe.hasMatch(value)) return value;
  return '"${value.replaceAllMapped(RegExp(r'[\\"$`]'), (m) => '\\${m[0]}')}"';
}

/// A value for environment.d (parsed like a shell word: double quotes, with `\`, `"`, `$` and backtick escaped).
String _envValue(String value) => shellWord(value);

String _xmlEscape(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');
