// The Unix (and, from stage 3A, Windows) endpoint of the SSH agent. Each accepted connection gets one SshAgentSession
// that serves the request handler. This file is platform-neutral and web-safe; the platform code is in
// agent_listener_io.dart (Linux and macOS) and agent_listener_stub.dart (web and any other platform).
library;

import 'package:keevault/ssh_agent/agent/request_handler.dart';
import 'package:keevault/ssh_agent/transport/socket_paths.dart';

import 'agent_listener_stub.dart' if (dart.library.io) 'agent_listener_io.dart' as impl;

/// The outcome of [SshAgentListener.start].
enum SshAgentListenerStartStatus {
  /// The socket is listening.
  started,

  /// Another live agent (this app or another program) answers on the path. The path was left alone.
  conflict,

  /// A file that is not a Unix socket (or a symlink, or a directory) is at the path. It was left alone.
  notASocket,

  /// The path is longer than the kernel's sockaddr_un limit (see socket_paths.dart).
  pathTooLong,

  /// This platform has no socket transport (the web).
  unsupported,

  /// Any other failure. The detail says what, without any user data.
  failed,
}

/// The result of starting a listener. [detail] is a short message that is safe to show or log: it never contains
/// request, key or connection data.
final class SshAgentListenerStartResult {
  const SshAgentListenerStartResult(this.status, [this.detail = '']);

  static const SshAgentListenerStartResult started = SshAgentListenerStartResult(SshAgentListenerStartStatus.started);

  final SshAgentListenerStartStatus status;
  final String detail;

  bool get isStarted => status == SshAgentListenerStartStatus.started;

  @override
  String toString() => detail.isEmpty ? status.name : '${status.name}: $detail';
}

/// A listener on one endpoint. [start] returns a result instead of throwing, so the caller can show the cause.
abstract interface class SshAgentListener {
  /// Prepares the path and starts accepting connections. Calling it while running returns started.
  Future<SshAgentListenerStartResult> start();

  /// Stops accepting, ends every open session (pending requests get FAILURE) and removes the socket file. Calling it
  /// when stopped does nothing.
  Future<void> stop();

  /// True between a successful [start] and [stop].
  bool get running;

  /// The endpoint path (for Unix sockets). Empty on platforms without one.
  String get path;
}

/// Makes a listener for [path]. [maxConnections] caps the sessions open at once; a connection over the cap is closed
/// as soon as it is accepted. [log] receives one-line, data-free messages.
///
/// [pageantPipe] and [pageantWindow] ask Windows to serve the Pageant named pipe and window (off by default); other
/// platforms ignore them.
SshAgentListener createSshAgentListener({
  required String path,
  required SshAgentRequestHandler handler,
  int maxConnections = 32,
  void Function(String)? log,
  bool pageantPipe = false,
  bool pageantWindow = false,
}) {
  assert(maxConnections > 0);
  return impl.createSshAgentListener(
    path: path,
    handler: handler,
    maxConnections: maxConnections,
    log: log,
    pageantPipe: pageantPipe,
    pageantWindow: pageantWindow,
  );
}

/// The default socket location on this machine (see [sshAgentSocketLocation]), or null when there is none (the web,
/// Windows, Android and iOS). The stage suffix comes from `KEEVAULT_ID_SUFFIX`.
SshAgentSocketLocation? defaultSshAgentSocketLocation() => impl.defaultSshAgentSocketLocation();
