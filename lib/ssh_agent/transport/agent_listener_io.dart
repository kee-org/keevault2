// The Unix socket listener for Linux and macOS (the VM). On Windows it returns the named-pipe transport
// (windows_channel.dart). Everything else is unsupported here.
//
// Start, in order (plan D7, stage 0A):
//   1. The path must be absolute and fit sun_path (checked in bytes before anything is touched).
//   2. The socket's own directory is created if needed, must not be a symlink, must be owned by this uid, and is set to
//      0700 BEFORE the socket is bound. The directory mode is the real guard: a freshly bound socket is 0775 under the
//      umask until chmod.
//   3. Whatever is at the path: nothing, go on. A socket: connect to it. Refused means stale, so it is removed. A
//      successful connect means a live agent, so the result is a conflict. Anything else (a file, a directory, a symlink)
//      is refused and left alone.
//   4. Bind, then chmod the socket 0600. Both modes are checked.
// Every accepted connection is checked for its peer uid (SO_PEERCRED, LOCAL_PEERCRED on macOS) before a session starts.
// A peer whose uid differs or cannot be read is closed without a reply. Each session re-checks its peer before every
// request (pid, start time and executable against those captured at accept; see peer_info_io.dart), so a reused pid
// closes the connection. Sessions are capped by maxConnections.
// stop() ends every session (pending requests get FAILURE), then removes the socket file if it is still a socket.
//
// Known limits: the socket file is removed by path, so a different program that replaces the file between our close and
// our delete loses its socket. A socket directory owned by another user is refused, but parents above it are not
// checked. Only the uid of a peer is verified; a process of our own uid is trusted (see the plan, section on peers).
// Named constructor parameters cannot initialise private fields (the same as websocket_server_io.dart), so the
// initialiser list is the intended form here.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:keevault/ssh_agent/agent/agent_session.dart';
import 'package:keevault/ssh_agent/agent/connection_context.dart';
import 'package:keevault/ssh_agent/agent/request_handler.dart';
import 'package:keevault/ssh_agent/transport/agent_listener.dart';
import 'package:keevault/ssh_agent/transport/libc_ffi.dart';
import 'package:keevault/ssh_agent/transport/peer_info.dart';
import 'package:keevault/ssh_agent/transport/socket_paths.dart';
import 'package:keevault/ssh_agent/transport/windows_channel.dart';

const int _eaddrInUseLinux = 98;
const int _eaddrInUseMacOS = 48; // UNVERIFIED on macOS
const int _econnRefusedLinux = 111;
const int _econnRefusedMacOS = 61; // UNVERIFIED on macOS

const int _mode0700 = 448; // 0o700
const int _mode0600 = 384; // 0o600
const int _modeMask = 511; // 0o777

const Duration _probeTimeout = Duration(seconds: 2);
const Duration _flushTimeout = Duration(seconds: 2);

const String _idSuffix = String.fromEnvironment('KEEVAULT_ID_SUFFIX');

SshAgentListener createSshAgentListener({
  required String path,
  required SshAgentRequestHandler handler,
  required int maxConnections,
  void Function(String)? log,
  bool pageantPipe = false,
  bool pageantWindow = false,
}) {
  if (Platform.isWindows) {
    // The runner names the pipe itself (it knows the user); [path] is not used on Windows.
    return WindowsSshAgentListener(
      handler: handler,
      idSuffix: _idSuffix,
      maxConnections: maxConnections,
      wantPageantPipe: pageantPipe,
      wantPageantWindow: pageantWindow,
      log: log,
    );
  }
  final os = _pathOs();
  if (os == null) return _UnsupportedSshAgentListener(path);
  return _UnixSshAgentListener(path: path, os: os, handler: handler, maxConnections: maxConnections, log: log);
}

SshAgentSocketLocation? defaultSshAgentSocketLocation() {
  if (Platform.isWindows) return _windowsPipeLocation();
  final os = _pathOs();
  final home = Platform.environment['HOME'];
  if (os == null || home == null || !home.startsWith('/')) return null;
  final flatpakId = _flatpakAppId(os);
  return sshAgentSocketLocation(
    facts: SshAgentHostFacts(os: os, home: home, realHome: realHomeDirectory() ?? home, flatpakAppId: flatpakId),
    idSuffix: _idSuffix,
  );
}

/// The private pipe as ssh.exe names it. The name is worked out again by the runner at start (it asks GetUserNameW), and
/// the listener's path replaces this one after a successful start. Here the user comes from USERNAME, sanitised the same
/// way.
SshAgentSocketLocation _windowsPipeLocation() {
  final path = sshAgentWindowsPipePath(user: Platform.environment['USERNAME'] ?? '', idSuffix: _idSuffix);
  return SshAgentSocketLocation(path: path, displayPath: sshAgentPipeDisplayPath(path), flatpak: false);
}

SshAgentPathOs? _pathOs() {
  if (Platform.isLinux) return SshAgentPathOs.linux;
  if (Platform.isMacOS) return SshAgentPathOs.macos;
  return null;
}

/// The Flatpak application id, or null outside Flatpak. `FLATPAK_ID` is set inside every Flatpak app. `/.flatpak-info`
/// is the fallback; it carries no id in this code, so the stage's base id plus suffix is used.
String? _flatpakAppId(SshAgentPathOs os) {
  if (os != SshAgentPathOs.linux) return null;
  final fromEnv = Platform.environment['FLATPAK_ID'];
  if (fromEnv != null && fromEnv.isNotEmpty) return fromEnv;
  if (File('/.flatpak-info').existsSync()) return '$sshAgentFlatpakBaseAppId$_idSuffix';
  return null;
}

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

final class _UnixSshAgentListener implements SshAgentListener {
  _UnixSshAgentListener({
    required String path,
    required SshAgentPathOs os,
    required SshAgentRequestHandler handler,
    required int maxConnections,
    void Function(String)? log,
  }) : _path = path,
       _os = os,
       _handler = handler,
       _maxConnections = maxConnections,
       _log = log;

  final String _path;
  final SshAgentPathOs _os;
  final SshAgentRequestHandler _handler;
  final int _maxConnections;
  final void Function(String)? _log;

  ServerSocket? _server;
  final Set<SshAgentSession> _sessions = {};
  int _ownUid = -1;

  @override
  String get path => _path;

  @override
  bool get running => _server != null;

  @override
  Future<SshAgentListenerStartResult> start() async {
    if (_server != null) return SshAgentListenerStartResult.started;
    if (!_path.startsWith('/')) {
      return const SshAgentListenerStartResult(SshAgentListenerStartStatus.failed, 'The socket path is not absolute');
    }
    final bytes = utf8.encode(_path).length;
    final limit = sshAgentMaxPathBytes(_os);
    if (bytes > limit) {
      _say('socket path too long ($bytes bytes, limit $limit)');
      return SshAgentListenerStartResult(
        SshAgentListenerStartStatus.pathTooLong,
        'The socket path is $bytes bytes long; this system allows $limit',
      );
    }
    try {
      _ownUid = currentUid();
      final directory = _path.substring(0, _path.lastIndexOf('/'));
      final dirProblem = _prepareDirectory(directory);
      if (dirProblem != null) {
        _say('socket directory refused: $dirProblem');
        return SshAgentListenerStartResult(SshAgentListenerStartStatus.failed, dirProblem);
      }

      final existing = await _checkExistingPath();
      if (existing != null) return existing;

      final ServerSocket server;
      try {
        server = await ServerSocket.bind(InternetAddress(_path, type: InternetAddressType.unix), 0);
      } on SocketException catch (e) {
        if (_isAddressInUse(e) || e.message.contains('shared flag')) {
          _say('bind refused: another agent is listening');
          return const SshAgentListenerStartResult(
            SshAgentListenerStartStatus.conflict,
            'Another SSH agent is already listening on this socket',
          );
        }
        _say('bind failed (errno ${e.osError?.errorCode})');
        return SshAgentListenerStartResult(
          SshAgentListenerStartStatus.failed,
          'The socket could not be created (system error ${e.osError?.errorCode})',
        );
      }

      if (chmodPath(_path, _mode0600) != 0 || !_modeIs(_path, _mode0600)) {
        await server.close();
        _removeSocketFile();
        return const SshAgentListenerStartResult(
          SshAgentListenerStartStatus.failed,
          'The socket mode could not be set to 0600',
        );
      }
      if (!_modeIs(directory, _mode0700)) {
        await server.close();
        _removeSocketFile();
        return const SshAgentListenerStartResult(
          SshAgentListenerStartStatus.failed,
          'The socket directory mode is not 0700',
        );
      }

      _server = server;
      server.listen(_onAccept, onError: (Object error) => _say('listener error (${error.runtimeType})'));
      _say('listening');
      return SshAgentListenerStartResult.started;
    } on Object catch (e) {
      _say('start failed (${e.runtimeType})');
      return SshAgentListenerStartResult(
        SshAgentListenerStartStatus.failed,
        'The SSH agent could not start (${e.runtimeType})',
      );
    }
  }

  /// Creates or checks the socket's directory and sets it to 0700. Returns a problem, or null when it is fine.
  String? _prepareDirectory(String directory) {
    final type = FileSystemEntity.typeSync(directory, followLinks: false);
    if (type == FileSystemEntityType.link) return 'The socket directory is a symbolic link';
    if (type == FileSystemEntityType.notFound) {
      Directory(directory).createSync(recursive: true);
    } else if (type != FileSystemEntityType.directory) {
      return 'The socket directory path is taken by something that is not a directory';
    }
    final owner = ownerUidOfPath(directory);
    if (owner == null) return 'The socket directory owner could not be read';
    if (owner != _ownUid) return 'The socket directory belongs to another user';
    if (chmodPath(directory, _mode0700) != 0) return 'The socket directory mode could not be set to 0700';
    return null;
  }

  /// Decides what to do about whatever is already at the path. Returns a result to stop with, or null to go on and
  /// bind (nothing is there, or a stale socket was removed).
  Future<SshAgentListenerStartResult?> _checkExistingPath() async {
    final type = FileSystemEntity.typeSync(_path, followLinks: false);
    if (type == FileSystemEntityType.notFound) return null;
    if (type != FileSystemEntityType.unixDomainSock) {
      _say('path is not a socket; left alone');
      return const SshAgentListenerStartResult(
        SshAgentListenerStartStatus.notASocket,
        'A file that is not a socket is in the way of the agent socket; it was left alone',
      );
    }
    final probe = await _probe();
    switch (probe) {
      case _Probe.live:
        _say('a live agent answers on the path');
        return const SshAgentListenerStartResult(
          SshAgentListenerStartStatus.conflict,
          'Another SSH agent is already listening on this socket',
        );
      case _Probe.stale:
        _say('removing stale socket');
        _removeSocketFile();
        return FileSystemEntity.typeSync(_path, followLinks: false) == FileSystemEntityType.notFound
            ? null
            : const SshAgentListenerStartResult(
                SshAgentListenerStartStatus.failed,
                'A stale socket could not be removed',
              );
      case _Probe.unknown:
        return const SshAgentListenerStartResult(
          SshAgentListenerStartStatus.failed,
          'The existing socket could not be checked',
        );
    }
  }

  Future<_Probe> _probe() async {
    try {
      final socket = await Socket.connect(
        InternetAddress(_path, type: InternetAddressType.unix),
        0,
        timeout: _probeTimeout,
      );
      socket.destroy();
      return _Probe.live;
    } on SocketException catch (e) {
      final code = e.osError?.errorCode;
      final refused = code == (Platform.isMacOS ? _econnRefusedMacOS : _econnRefusedLinux);
      return refused ? _Probe.stale : _Probe.unknown;
    } on Object {
      return _Probe.unknown;
    }
  }

  bool _isAddressInUse(SocketException e) {
    final code = e.osError?.errorCode;
    return code == (Platform.isMacOS ? _eaddrInUseMacOS : _eaddrInUseLinux);
  }

  bool _modeIs(String path, int mode) {
    try {
      return (FileStat.statSync(path).mode & _modeMask) == mode;
    } on Object {
      return false;
    }
  }

  void _onAccept(Socket socket) {
    if (_server == null) {
      socket.destroy();
      return;
    }
    if (_sessions.length >= _maxConnections) {
      _say('connection refused: $_maxConnections open already');
      socket.destroy();
      return;
    }
    final peer = readUnixPeerInfo(socket, ownUid: _ownUid);
    if (peer.uid == null || peer.uid != _ownUid) {
      _say('connection refused: peer uid is not ours or cannot be read');
      socket.destroy();
      return;
    }
    // Errors on Socket.done are reported through the session's input stream, so nothing else may surface them.
    unawaited(socket.done.then<void>((_) {}, onError: (Object _) {}));
    final context = SshAgentConnectionContext(peer: peer, transportName: 'unix');
    final session = SshAgentSession(
      context: context,
      handler: _handler,
      input: socket,
      send: (frame) => socket.add(frame),
      closeTransport: () => _closeSocket(socket),
      log: _log,
      // Before every request the peer's pid and start time are compared with the ones captured here (pid reuse).
      peerStillValid: unixPeerStillValidHook(socket, peer, ownUid: _ownUid),
    );
    _sessions.add(session);
    _say('connection accepted (peer verified: ${peer.verified})');
    unawaited(session.start().whenComplete(() => _sessions.remove(session)));
  }

  /// Flushes what is pending (a reply, a FAILURE) for a short time, then closes. A client that never reads cannot hold
  /// the close forever.
  Future<void> _closeSocket(Socket socket) async {
    try {
      await socket.flush().timeout(_flushTimeout);
    } on Object {
      // The socket is already gone or the client does not read. Destroy it below either way.
    }
    socket.destroy();
  }

  @override
  Future<void> stop() async {
    final server = _server;
    if (server == null) return;
    _server = null;
    try {
      await server.close();
    } on Object {
      // Closing the listener cannot fail in a way that matters here; the socket file is removed below.
    }
    await Future.wait(_sessions.toList().map((session) => session.close()));
    _removeSocketFile();
    _say('stopped');
  }

  void _removeSocketFile() {
    try {
      if (FileSystemEntity.typeSync(_path, followLinks: false) == FileSystemEntityType.unixDomainSock) {
        File(_path).deleteSync();
      }
    } on Object catch (e) {
      _say('could not remove the socket file (${e.runtimeType})');
    }
  }

  void _say(String message) => _log?.call('agent listener: $message');
}

enum _Probe { live, stale, unknown }
