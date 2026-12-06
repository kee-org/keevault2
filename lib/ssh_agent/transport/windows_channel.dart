// The Windows named-pipe transport. The C++ runner (windows/runner/ssh_agent_pipes.cpp) owns the pipes, the DACLs,
// the client checks and the framing; this file drives it over the `com.keevault.keevault/ssh_agent` MethodChannel.
//
// Protocol (Dart calls native with invokeMethod; native calls Dart on the same channel):
//   Dart -> native  start {privatePipe: bool, opensshPipe: bool, suffix: string, pageantPipe: bool, pageantWindow: bool}
//                   -> {private: status, openssh: status, opensshService: running|stopped|absent|unknown,
//                       privatePath: string, pageantPipe: status, pageantWindow: status}
//                   status is started | inUse | failed:<win32 error> (pageant statuses also notRequested)
//   Dart -> native  stop
//   Dart -> native  send {connection: int, bytes: Uint8List}   (one whole frame, length prefix included)
//   Dart -> native  close {connection: int}
//   native -> Dart  connected {connection, pid, exe, startTime, sidMatches, transport?}
//                   transport is pipe (default), pageantPipe or pageantWindow
//   native -> Dart  data {connection, bytes}                    (one whole frame, length prefix included)
//   native -> Dart  disconnected {connection}
//
// Native frames only: each `data` is one complete frame, so SshAgentSession's decoder works unchanged. Native answers
// a frame itself with FAILURE after 60 s without a reply from Dart; late replies are dropped on the native side.
//
// A Pageant WM_COPYDATA request (transport pageantWindow) is one pseudo-connection: connected, one data frame, then
// disconnected once the reply has been written into the mapping. Its peer has no pid and no exe, so it is never
// verified. The Pageant named pipe is an ordinary pipe connection (transport pageantPipe).
//
// Web-safe: only package:flutter/services.dart and the agent's own pure Dart files.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:keevault/ssh_agent/agent/agent_session.dart';
import 'package:keevault/ssh_agent/agent/connection_context.dart';
import 'package:keevault/ssh_agent/agent/request_handler.dart';
import 'package:keevault/ssh_agent/transport/agent_listener.dart';

/// The MethodChannel the runner registers (windows/runner/ssh_agent_pipes.cpp).
const MethodChannel sshAgentWindowsChannel = MethodChannel('com.keevault.keevault/ssh_agent');

/// The state of the Windows `ssh-agent` service, as the runner reports it.
enum SshAgentWindowsServiceState {
  running,
  stopped,
  absent,
  unknown;

  static SshAgentWindowsServiceState parse(Object? value) => switch (value) {
    'running' => running,
    'stopped' => stopped,
    'absent' => absent,
    _ => unknown,
  };
}

const _transportNames = {'pipe', 'pageantPipe', 'pageantWindow'};

final class _WindowsConnection {
  _WindowsConnection(this.session, this.input);

  final SshAgentSession session;
  final StreamController<Uint8List> input;
}

/// The SSH agent on the Windows private pipe, with the OpenSSH pipe when it is free. One [SshAgentSession] per client
/// connection. [path] is the private pipe as `ssh.exe` and `SSH_AUTH_SOCK` name it, once [start] has succeeded.
final class WindowsSshAgentListener implements SshAgentListener {
  WindowsSshAgentListener({
    required SshAgentRequestHandler handler,
    required this.idSuffix,
    this.maxConnections = 32,
    this.wantOpensshPipe = true,
    this.wantPageantPipe = false,
    this.wantPageantWindow = false,
    void Function(String)? log,
    MethodChannel channel = sshAgentWindowsChannel,
  }) : _handler = handler,
       _log = log,
       _channel = channel;

  final SshAgentRequestHandler _handler;
  final String idSuffix;
  final int maxConnections;
  final bool wantOpensshPipe;

  /// Serve the Pageant named pipe (PuTTY's name). Off unless the settings ask for it.
  final bool wantPageantPipe;

  /// Serve the Pageant WM_COPYDATA window. Off unless the settings ask for it.
  final bool wantPageantWindow;
  final void Function(String)? _log;
  final MethodChannel _channel;

  String _path = '';
  bool _running = false;
  String _opensshPipeStatus = 'notRequested';
  String _pageantPipeStatus = 'notRequested';
  String _pageantWindowStatus = 'notRequested';
  SshAgentWindowsServiceState _opensshServiceState = SshAgentWindowsServiceState.unknown;
  final Map<int, _WindowsConnection> _connections = {};

  /// The private pipe, once started. Empty before that.
  @override
  String get path => _path;

  @override
  bool get running => _running;

  /// The OpenSSH pipe's status from the last start: started, inUse, failed:<code> or notRequested.
  String get opensshPipeStatus => _opensshPipeStatus;

  /// The Pageant named pipe's status from the last start: started, inUse, failed:<code> or notRequested.
  String get pageantPipeStatus => _pageantPipeStatus;

  /// The Pageant window's status from the last start: started, inUse, failed:<code> or notRequested.
  String get pageantWindowStatus => _pageantWindowStatus;

  /// The Windows `ssh-agent` service state from the last start. Used by the settings to explain how to disable it.
  SshAgentWindowsServiceState get opensshServiceState => _opensshServiceState;

  @override
  Future<SshAgentListenerStartResult> start() async {
    if (_running) return SshAgentListenerStartResult.started;
    _channel.setMethodCallHandler(_onNativeCall);
    final Map<Object?, Object?> reply;
    try {
      final result = await _channel.invokeMethod<Map<Object?, Object?>>('start', {
        'privatePipe': true,
        'opensshPipe': wantOpensshPipe,
        'suffix': idSuffix,
        'pageantPipe': wantPageantPipe,
        'pageantWindow': wantPageantWindow,
      });
      if (result == null) throw PlatformException(code: 'null-reply', message: 'no reply');
      reply = result;
    } on Object catch (e) {
      _say('start failed (${e.runtimeType})');
      _channel.setMethodCallHandler(null);
      return const SshAgentListenerStartResult(
        SshAgentListenerStartStatus.failed,
        'The Windows SSH agent could not start',
      );
    }

    _opensshServiceState = SshAgentWindowsServiceState.parse(reply['opensshService']);
    _opensshPipeStatus = reply['openssh'] is String ? reply['openssh'] as String : 'notRequested';
    _pageantPipeStatus = reply['pageantPipe'] is String ? reply['pageantPipe'] as String : 'notRequested';
    _pageantWindowStatus = reply['pageantWindow'] is String ? reply['pageantWindow'] as String : 'notRequested';
    final privatePath = reply['privatePath'];
    final privateStatus = reply['private'] is String ? reply['private'] as String : '';
    _say(
      'pipes: private=$privateStatus openssh=$_opensshPipeStatus service=${_opensshServiceState.name} '
      'pageantPipe=$_pageantPipeStatus pageantWindow=$_pageantWindowStatus',
    );

    if (privateStatus != 'started') {
      _channel.setMethodCallHandler(null);
      if (privateStatus == 'inUse') {
        return const SshAgentListenerStartResult(
          SshAgentListenerStartStatus.conflict,
          'Another program is already using the SSH agent pipe',
        );
      }
      final code = privateStatus.startsWith('failed:') ? privateStatus.substring('failed:'.length) : '?';
      return SshAgentListenerStartResult(
        SshAgentListenerStartStatus.failed,
        'The SSH agent pipe could not be created (Windows error $code)',
      );
    }
    if (privatePath is! String || privatePath.isEmpty) {
      _channel.setMethodCallHandler(null);
      return const SshAgentListenerStartResult(
        SshAgentListenerStartStatus.failed,
        'The SSH agent pipe name is missing from the reply',
      );
    }
    _path = privatePath;
    _running = true;
    return SshAgentListenerStartResult(SshAgentListenerStartStatus.started, _openSshDetail());
  }

  String _openSshDetail() {
    final pipe = switch (_opensshPipeStatus) {
      'started' => 'The OpenSSH pipe is also served',
      'inUse' => 'The OpenSSH pipe is in use by the Windows ssh-agent service',
      'notRequested' => '',
      _ => 'The OpenSSH pipe could not be created',
    };
    final service = switch (_opensshServiceState) {
      SshAgentWindowsServiceState.running => 'the ssh-agent service is running',
      SshAgentWindowsServiceState.stopped => 'the ssh-agent service is stopped',
      SshAgentWindowsServiceState.absent => 'the ssh-agent service is not installed',
      SshAgentWindowsServiceState.unknown => 'the ssh-agent service state is unknown',
    };
    return pipe.isEmpty ? service : '$pipe; $service';
  }

  Future<dynamic> _onNativeCall(MethodCall call) async {
    final args = call.arguments;
    switch (call.method) {
      case 'connected':
        if (args is Map) _onConnected(args);
      case 'data':
        if (args is Map) _onData(args);
      case 'disconnected':
        if (args is Map) _onDisconnected(args);
      default:
        throw MissingPluginException('ssh_agent: ${call.method}');
    }
    return null;
  }

  void _onConnected(Map<Object?, Object?> args) {
    final id = args['connection'];
    if (id is! int) return;
    if (!_running) {
      unawaited(_closeNative(id));
      return;
    }
    if (_connections.length >= maxConnections) {
      _say('connection refused: $maxConnections open already');
      unawaited(_closeNative(id));
      return;
    }
    final pid = args['pid'] is int ? args['pid'] as int : null;
    final exe = args['exe'] is String ? args['exe'] as String : null;
    final startTime = args['startTime'] is int ? args['startTime'] as int : null;
    // The runner disconnects any client whose user SID differs, and never tells Dart. sidMatches is kept so a bad
    // runner cannot make an unverified peer look verified.
    final sidMatches = args['sidMatches'] == true;
    final peer = SshPeerInfo(
      pid: pid,
      exePath: exe,
      startTime: startTime,
      verified: sidMatches && pid != null && pid > 0 && exe != null,
    );
    final input = StreamController<Uint8List>();
    final transport = args['transport'];
    final transportName = transport is String && _transportNames.contains(transport) ? transport : 'pipe';
    final context = SshAgentConnectionContext(peer: peer, transportName: transportName, id: id);
    late final SshAgentSession session;
    session = SshAgentSession(
      context: context,
      handler: _handler,
      input: input.stream,
      send: (frame) => _sendNative(id, frame),
      closeTransport: () async {
        _connections.remove(id);
        await input.close();
        await _closeNative(id);
      },
      log: _log,
    );
    _connections[id] = _WindowsConnection(session, input);
    _say('connection accepted (peer verified: ${peer.verified})');
    unawaited(session.start().whenComplete(() => _connections.remove(id)));
  }

  void _onData(Map<Object?, Object?> args) {
    final id = args['connection'];
    final bytes = args['bytes'];
    final connection = id is int ? _connections[id] : null;
    if (connection == null || bytes is! Uint8List) return; // unknown connection: already gone
    connection.input.add(bytes);
  }

  void _onDisconnected(Map<Object?, Object?> args) {
    final id = args['connection'];
    final connection = id is int ? _connections.remove(id) : null;
    if (connection == null) return;
    unawaited(connection.input.close());
  }

  void _sendNative(int id, Uint8List frame) {
    unawaited(
      _channel
          .invokeMethod<void>('send', {'connection': id, 'bytes': frame})
          .then<void>((_) {}, onError: (Object _) => _say('reply not delivered (channel error)')),
    );
  }

  Future<void> _closeNative(int id) async {
    try {
      await _channel.invokeMethod<void>('close', {'connection': id});
    } on Object {
      // The runner already dropped the connection. Nothing else to do.
    }
  }

  @override
  Future<void> stop() async {
    if (!_running) return;
    _running = false;
    final sessions = _connections.values.map((c) => c.session).toList();
    _connections.clear();
    await Future.wait(sessions.map((s) => s.close()));
    try {
      await _channel.invokeMethod<void>('stop');
    } on Object {
      _say('stop failed (channel error)');
    }
    _channel.setMethodCallHandler(null);
    _say('stopped');
  }

  void _say(String message) => _log?.call('windows agent: $message');
}
