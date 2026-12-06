// Where the Unix agent socket lives, and whether a path fits the kernel's sockaddr_un limit. Pure Dart and web-safe: the
// facts about the host (HOME, the real home directory, Flatpak) are passed in by the caller, who reads them in an *_io
// file (see agent_listener_io.dart).
import 'dart:convert';

/// `sizeof(sun_path)` on Linux, including the terminating NUL.
const int sshAgentSunPathLinux = 108;

/// `sizeof(sun_path)` on macOS, including the terminating NUL.
const int sshAgentSunPathMacOS = 104;

/// The application id without the stage suffix (`flatpak/app_id.txt`). The Flatpak id of a stage is this plus the
/// suffix, for example `com.keevault.keevault.dev`.
const String sshAgentFlatpakBaseAppId = 'com.keevault.keevault';

enum SshAgentPathOs { linux, macos }

/// The longest path that binds, in UTF-8 bytes, without the terminating NUL. Linux: 107 (0A measured that a 107-byte
/// path binds and a 108-byte path is refused). macOS: 103, the same rule applied to its 104-byte `sun_path`; this is
/// not measured on macOS (UNVERIFIED).
int sshAgentMaxPathBytes(SshAgentPathOs os) => switch (os) {
  SshAgentPathOs.linux => sshAgentSunPathLinux - 1,
  SshAgentPathOs.macos => sshAgentSunPathMacOS - 1,
};

/// Whether [path] fits in `sun_path` on [os], counted in UTF-8 bytes.
bool sshAgentPathFits(String path, SshAgentPathOs os) => utf8.encode(path).length <= sshAgentMaxPathBytes(os);

/// The host facts the socket location depends on. Read them with the platform's own tools; this class does no I/O.
final class SshAgentHostFacts {
  const SshAgentHostFacts({required this.os, required this.home, required this.realHome, this.flatpakAppId});

  final SshAgentPathOs os;

  /// The `HOME` the process sees. In a sandboxed macOS app this is the app container, which is where the socket must
  /// go. In a Flatpak it is the real home.
  final String home;

  /// The account's home directory (`getpwuid`), used for display only. It is not `HOME` because a sandboxed macOS app
  /// has a container as `HOME`, and the user needs the path an unsandboxed `ssh` would use.
  final String realHome;

  /// The Flatpak application id when the process runs inside Flatpak (`FLATPAK_ID`), otherwise null.
  final String? flatpakAppId;
}

/// Where the agent socket is, and how to show it.
final class SshAgentSocketLocation {
  const SshAgentSocketLocation({required this.path, required this.displayPath, required this.flatpak});

  /// The path the listener binds, as this process sees it.
  final String path;

  /// The same path with `~` for the real home, for `ssh_config` (`IdentityAgent "<displayPath>"`) and for display.
  final String displayPath;

  /// True when the location is inside a Flatpak app's data directory.
  final bool flatpak;
}

/// The default socket location for a host.
///
/// - Linux and macOS: `<HOME>/.keevault<idSuffix>/agent.sock`. The directory is created 0700 by the listener.
/// - Flatpak: `<HOME>/.var/app/<app id>/data/ssh-agent.sock`, the same path inside and outside the sandbox.
///
/// [idSuffix] is the stage suffix (`KEEVAULT_ID_SUFFIX`, for example `.dev`, or empty for production).
SshAgentSocketLocation sshAgentSocketLocation({required SshAgentHostFacts facts, required String idSuffix}) {
  final home = _withoutTrailingSlash(facts.home);
  if (!home.startsWith('/')) throw ArgumentError.value(facts.home, 'facts.home', 'must be an absolute path');
  final flatpakId = facts.flatpakAppId;
  final path = flatpakId != null
      ? '$home/.var/app/$flatpakId/data/ssh-agent.sock'
      : '$home/.keevault$idSuffix/agent.sock';
  return SshAgentSocketLocation(
    path: path,
    displayPath: sshAgentDisplayPath(path, facts.realHome),
    flatpak: flatpakId != null,
  );
}

/// [path] with the real home replaced by `~`. Returns [path] unchanged when it is not under [realHome].
String sshAgentDisplayPath(String path, String realHome) {
  final home = _withoutTrailingSlash(realHome);
  if (home.isEmpty || !home.startsWith('/')) return path;
  if (path == home) return '~';
  if (path.startsWith('$home/')) return '~${path.substring(home.length)}';
  return path;
}

String _withoutTrailingSlash(String path) {
  var end = path.length;
  while (end > 1 && path[end - 1] == '/') {
    end--;
  }
  return path.substring(0, end);
}

/// The private Windows pipe name for a user and a stage suffix: `\\.\pipe\keevault.<user>.ssh-agent<suffix>`. The user
/// name is sanitised the same way the native side does it (see [sshAgentSanitiseWindowsUser]).
String sshAgentWindowsPipePath({required String user, required String idSuffix}) =>
    '\\\\.\\pipe\\keevault.${sshAgentSanitiseWindowsUser(user)}.ssh-agent$idSuffix';

/// The same pipe as `ssh_config` and Win32 tools show it: `//./pipe/keevault.<user>.ssh-agent<suffix>`. Win32 accepts
/// either slash in a pipe path.
String sshAgentPipeDisplayPath(String pipePath) => pipePath.replaceAll('\\', '/');

/// Replaces every character outside `[A-Za-z0-9._-]` with `_`, one replacement per UTF-16 code unit (what the native
/// side does per wide character). An empty name becomes `_`.
String sshAgentSanitiseWindowsUser(String user) {
  if (user.isEmpty) return '_';
  final buffer = StringBuffer();
  for (final unit in user.codeUnits) {
    final ok =
        (unit >= 0x30 && unit <= 0x39) || // 0-9
        (unit >= 0x41 && unit <= 0x5a) || // A-Z
        (unit >= 0x61 && unit <= 0x7a) || // a-z
        unit == 0x2e || // .
        unit == 0x5f || // _
        unit == 0x2d; // -
    buffer.writeCharCode(ok ? unit : 0x5f);
  }
  return buffer.toString();
}
