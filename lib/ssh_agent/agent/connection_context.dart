// What the agent knows about one client connection: who is on the other end (as far as the transport could tell), which
// transport carried it, and the session-bind record of the connection. Pure Dart, web-safe.
import 'package:keevault/ssh_agent/policy/session_bind.dart';

/// The identity string of a peer that cannot be identified (no pid, no start time or no executable). Remembered
/// approvals are never made for it (see ApprovalCache.remember).
const String kUnknownPeerIdentity = 'unknown';

/// The peer of a connection, as far as the transport could determine it. Every field is optional: a transport that
/// cannot ask the OS (or a Windows named pipe without a client PID) leaves them null.
///
/// [verified] is true only when the transport got the peer from the OS (for example SO_PEERCRED or the pipe client PID),
/// not from anything the client sent.
final class SshPeerInfo {
  const SshPeerInfo({
    this.pid,
    this.uid,
    this.exePath,
    this.startTime,
    this.verified = false,
    this.parentChain = const [],
  });

  /// A peer that nothing is known about.
  static const SshPeerInfo unknown = SshPeerInfo();

  /// Process id of the peer.
  final int? pid;

  /// User id of the peer (Unix), when known.
  final int? uid;

  /// Executable path of the peer process, when known.
  final String? exePath;

  /// Process start time as the platform reports it (Linux: clock ticks since boot), used with [pid] to tell a reused
  /// pid apart.
  final int? startTime;

  /// True when the transport obtained this peer from the operating system.
  final bool verified;

  /// Executable paths of the peer's ancestors, nearest first. Empty when not walked.
  final List<String> parentChain;

  /// True when the peer can be identified: a positive pid, the executable path and the start time are all known. A pid
  /// alone is not enough, because a pid is reused once its process exits.
  bool get isIdentifiable {
    final p = pid;
    return p != null && p > 0 && exePath != null && startTime != null;
  }

  /// The exact process: `exe|pid|startTime` (Linux: the `/proc/<pid>/exe` path, pid, and field 22 of
  /// `/proc/<pid>/stat`). The transports compare it before every request to detect a reused pid or a passed socket
  /// (plan "Peer identity"). A peer that is not [isIdentifiable] gives [kUnknownPeerIdentity].
  String get identity => isIdentifiable ? '$exePath|$pid|$startTime' : kUnknownPeerIdentity;

  /// The program, for remembered approvals (plan D10: "per key and per program, remembered until lock"): the
  /// executable path followed by the executables of its ancestors, `exe<parent<grandparent...`. Every new `ssh` or
  /// `git` process run from the same place gets the same value, so remembering an approval is useful for command-line
  /// tools, while a different program, or the same program started from somewhere else, is asked again. It is only
  /// used for a process that is [isIdentifiable] and was checked by the transport; otherwise [kUnknownPeerIdentity],
  /// for which nothing is remembered.
  String get programIdentity => isIdentifiable ? [exePath!, ...parentChain].join('<') : kUnknownPeerIdentity;
}

int _nextConnectionId = 1;

/// Per-connection state handed to every handler call.
final class SshAgentConnectionContext {
  SshAgentConnectionContext({required this.peer, required this.transportName, ConnectionBindings? bindings, int? id})
    : bindings = bindings ?? ConnectionBindings(),
      id = id ?? _nextConnectionId++;

  /// Who is on the other end.
  final SshPeerInfo peer;

  /// Name of the transport, for logs (for example `unix` or `pipe`). Never a path.
  final String transportName;

  /// The session-bind record of this connection. Filled in by the session as the client binds.
  final ConnectionBindings bindings;

  /// A number unique to this process, for log lines. Not secret.
  final int id;
}
