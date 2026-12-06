// The Windows pipe transport driven through a fake channel: the native side is simulated with the test messenger, so
// nothing here needs Windows.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/agent/connection_context.dart';
import 'package:keevault/ssh_agent/agent/request_handler.dart';
import 'package:keevault/ssh_agent/policy/request_classifier.dart';
import 'package:keevault/ssh_agent/protocol/messages.dart';
import 'package:keevault/ssh_agent/transport/agent_listener.dart';
import 'package:keevault/ssh_agent/transport/socket_paths.dart';
import 'package:keevault/ssh_agent/transport/windows_channel.dart';

const _requestIdentities = [0, 0, 0, 1, 11];
const _emptyIdentities = [0, 0, 0, 5, 12, 0, 0, 0, 0];

final class _RecordingHandler implements SshAgentRequestHandler {
  final List<SshAgentConnectionContext> contexts = [];

  @override
  Future<List<SshAgentIdentity>> identities(SshAgentConnectionContext ctx) async {
    contexts.add(ctx);
    return const [];
  }

  @override
  Future<Uint8List?> sign(SshAgentConnectionContext ctx, SshAgentSignRequest request, SshSignPayload payload) async =>
      null;
}

/// The runner's side of the channel: records what Dart calls, answers `start`, and can emit native-to-Dart calls.
final class _FakeRunner {
  _FakeRunner(this.channel);

  final MethodChannel channel;
  final List<MethodCall> calls = [];
  Map<String, Object?> startReply = {
    'private': 'started',
    'openssh': 'inUse',
    'opensshService': 'running',
    'privatePath': r'\\.\pipe\keevault.alice.ssh-agent.dev',
  };
  PlatformException? startError;

  void install() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      if (call.method == 'start') {
        if (startError != null) throw startError!;
        return startReply;
      }
      return null;
    });
  }

  void uninstall() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  }

  List<MethodCall> callsNamed(String method) => calls.where((c) => c.method == method).toList();

  /// Simulates a native-to-Dart call on the channel.
  Future<void> emit(String method, [Map<String, Object?>? args]) {
    final data = const StandardMethodCodec().encodeMethodCall(MethodCall(method, args));
    final completer = Completer<void>();
    unawaited(
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
        channel.name,
        data,
        (_) => completer.complete(),
      ),
    );
    return completer.future;
  }
}

Future<void> _until(bool Function() condition) async {
  for (var i = 0; i < 500 && !condition(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final channel = sshAgentWindowsChannel;
  late _FakeRunner runner;
  late WindowsSshAgentListener listener;
  late _RecordingHandler handler;

  setUp(() {
    runner = _FakeRunner(channel)..install();
    handler = _RecordingHandler();
    listener = WindowsSshAgentListener(handler: handler, idSuffix: '.dev');
  });

  tearDown(() async {
    if (listener.running) await listener.stop();
    runner.uninstall();
    channel.setMethodCallHandler(null);
  });

  test('start asks for both pipes with the stage suffix and maps the reply', () async {
    final result = await listener.start();

    expect(result.status, SshAgentListenerStartStatus.started);
    expect(result.detail, contains('in use'));
    expect(result.detail, contains('running'));
    expect(listener.running, isTrue);
    expect(listener.path, r'\\.\pipe\keevault.alice.ssh-agent.dev');
    expect(listener.opensshPipeStatus, 'inUse');
    expect(listener.opensshServiceState, SshAgentWindowsServiceState.running);

    final start = runner.callsNamed('start').single;
    expect(start.arguments, {
      'privatePipe': true,
      'opensshPipe': true,
      'suffix': '.dev',
      'pageantPipe': false,
      'pageantWindow': false,
    });
  });

  test('the OpenSSH pipe started and the service stopped are reported as such', () async {
    runner.startReply = {
      'private': 'started',
      'openssh': 'started',
      'opensshService': 'stopped',
      'privatePath': r'\\.\pipe\keevault.alice.ssh-agent',
    };
    final result = await listener.start();

    expect(result.status, SshAgentListenerStartStatus.started);
    expect(result.detail, contains('also served'));
    expect(listener.opensshServiceState, SshAgentWindowsServiceState.stopped);
  });

  test('a private pipe in use is a conflict and leaves the listener stopped', () async {
    runner.startReply = {
      'private': 'inUse',
      'openssh': 'notRequested',
      'opensshService': 'absent',
      'privatePath': r'\\.\pipe\keevault.alice.ssh-agent',
    };
    final result = await listener.start();

    expect(result.status, SshAgentListenerStartStatus.conflict);
    expect(listener.running, isFalse);
    expect(runner.callsNamed('stop'), isEmpty, reason: 'nothing was started, so nothing to stop');
  });

  test('a private pipe failure carries the Win32 error and is not started', () async {
    runner.startReply = {
      'private': 'failed:5',
      'openssh': 'notRequested',
      'opensshService': 'unknown',
      'privatePath': r'\\.\pipe\keevault.alice.ssh-agent',
    };
    final result = await listener.start();

    expect(result.status, SshAgentListenerStartStatus.failed);
    expect(result.detail, contains('5'));
    expect(listener.running, isFalse);
  });

  test('a channel error or a missing runner gives a failed start, not an exception', () async {
    runner.startError = PlatformException(code: 'boom');
    expect((await listener.start()).status, SshAgentListenerStartStatus.failed);

    runner.uninstall();
    final second = WindowsSshAgentListener(handler: handler, idSuffix: '');
    expect((await second.start()).status, SshAgentListenerStartStatus.failed);
  });

  test('a REQUEST_IDENTITIES frame from a connection is answered through send', () async {
    await listener.start();
    await runner.emit('connected', {
      'connection': 1,
      'pid': 42,
      'exe': r'C:\tools\ssh.exe',
      'startTime': 123,
      'sidMatches': true,
    });
    await runner.emit('data', {'connection': 1, 'bytes': Uint8List.fromList(_requestIdentities)});

    await _until(() => runner.callsNamed('send').isNotEmpty);
    final send = runner.callsNamed('send').single;
    expect(send.arguments, {'connection': 1, 'bytes': Uint8List.fromList(_emptyIdentities)});
  });

  test('the peer is verified only when the runner says the SID matches and the process is known', () async {
    await listener.start();
    await runner.emit('connected', {
      'connection': 1,
      'pid': 42,
      'exe': r'C:\tools\ssh.exe',
      'startTime': 9,
      'sidMatches': true,
    });
    await runner.emit('connected', {
      'connection': 2,
      'pid': 43,
      'exe': r'C:\tools\ssh.exe',
      'startTime': 9,
      'sidMatches': false,
    });
    await runner.emit('connected', {'connection': 3, 'pid': 44, 'exe': null, 'startTime': 9, 'sidMatches': true});
    for (final id in [1, 2, 3]) {
      await runner.emit('data', {'connection': id, 'bytes': Uint8List.fromList(_requestIdentities)});
    }
    await _until(() => handler.contexts.length == 3);

    final byPid = {for (final c in handler.contexts) c.peer.pid: c.peer};
    expect(byPid[42]!.verified, isTrue);
    expect(byPid[42]!.exePath, r'C:\tools\ssh.exe');
    expect(byPid[43]!.verified, isFalse, reason: 'sidMatches false is never verified');
    expect(byPid[44]!.verified, isFalse, reason: 'no executable path, not verified');
    expect(handler.contexts.every((c) => c.transportName == 'pipe'), isTrue);
  });

  test('a native disconnect ends the session and closes the transport', () async {
    await listener.start();
    await runner.emit('connected', {'connection': 7, 'pid': 1, 'exe': 'x', 'startTime': 1, 'sidMatches': true});
    await runner.emit('disconnected', {'connection': 7});

    await _until(() => runner.callsNamed('close').isNotEmpty);
    expect(runner.callsNamed('close').single.arguments, {'connection': 7});
  });

  test('data for an unknown connection is ignored', () async {
    await listener.start();
    await runner.emit('data', {'connection': 99, 'bytes': Uint8List.fromList(_requestIdentities)});
    await runner.emit('disconnected', {'connection': 99});
    expect(runner.callsNamed('send'), isEmpty);
    expect(handler.contexts, isEmpty);
  });

  test('stop closes every session and then stops the runner', () async {
    await listener.start();
    await runner.emit('connected', {'connection': 1, 'pid': 1, 'exe': 'a', 'startTime': 1, 'sidMatches': true});
    await runner.emit('connected', {'connection': 2, 'pid': 2, 'exe': 'b', 'startTime': 1, 'sidMatches': true});
    await runner.emit('data', {'connection': 1, 'bytes': Uint8List.fromList(_requestIdentities)});
    await _until(() => runner.callsNamed('send').isNotEmpty);

    await listener.stop();

    expect(listener.running, isFalse);
    expect(runner.callsNamed('stop'), hasLength(1));
    final closed = runner.callsNamed('close').map((c) => c.arguments as Map).map((m) => m['connection']).toSet();
    expect(closed, {1, 2});
  });

  test('a connection beyond the cap is refused by closing it at once', () async {
    final capped = WindowsSshAgentListener(handler: handler, idSuffix: '.dev', maxConnections: 1);
    await capped.start();
    await runner.emit('connected', {'connection': 1, 'pid': 1, 'exe': 'a', 'startTime': 1, 'sidMatches': true});
    await runner.emit('connected', {'connection': 2, 'pid': 2, 'exe': 'b', 'startTime': 1, 'sidMatches': true});

    await _until(() => runner.callsNamed('close').isNotEmpty);
    expect(runner.callsNamed('close').single.arguments, {'connection': 2});
    await capped.stop();
  });

  test('the Pageant flags are off by default and passed to the runner when asked for', () async {
    await listener.start();
    expect(runner.callsNamed('start').single.arguments, containsPair('pageantPipe', false));
    expect(runner.callsNamed('start').single.arguments, containsPair('pageantWindow', false));
    await listener.stop();

    runner.calls.clear();
    runner.startReply = {
      'private': 'started',
      'openssh': 'notRequested',
      'opensshService': 'absent',
      'privatePath': r'\\.\pipe\keevault.alice.ssh-agent.dev',
      'pageantPipe': 'started',
      'pageantWindow': 'inUse',
    };
    final pageant = WindowsSshAgentListener(
      handler: handler,
      idSuffix: '.dev',
      wantPageantPipe: true,
      wantPageantWindow: true,
    );
    final result = await pageant.start();

    expect(result.status, SshAgentListenerStartStatus.started);
    expect(runner.callsNamed('start').single.arguments, {
      'privatePipe': true,
      'opensshPipe': true,
      'suffix': '.dev',
      'pageantPipe': true,
      'pageantWindow': true,
    });
    expect(pageant.pageantPipeStatus, 'started');
    expect(pageant.pageantWindowStatus, 'inUse');
    await pageant.stop();
  });

  test('a missing Pageant status is notRequested, and a Pageant failure does not fail the start', () async {
    runner.startReply = {
      'private': 'started',
      'openssh': 'notRequested',
      'opensshService': 'unknown',
      'privatePath': r'\\.\pipe\keevault.alice.ssh-agent',
      'pageantPipe': 'failed:5',
    };
    final pageant = WindowsSshAgentListener(handler: handler, idSuffix: '', wantPageantPipe: true);
    final result = await pageant.start();

    expect(result.status, SshAgentListenerStartStatus.started);
    expect(pageant.pageantPipeStatus, 'failed:5');
    expect(pageant.pageantWindowStatus, 'notRequested');
    await pageant.stop();
  });

  test('a Pageant window request is answered once and then disconnected, never verified', () async {
    await listener.start();
    await runner.emit('connected', {
      'connection': 5,
      'pid': 0,
      'exe': null,
      'startTime': 0,
      'sidMatches': true,
      'transport': 'pageantWindow',
    });
    await runner.emit('data', {'connection': 5, 'bytes': Uint8List.fromList(_requestIdentities)});

    await _until(() => runner.callsNamed('send').isNotEmpty);
    expect(runner.callsNamed('send').single.arguments, {
      'connection': 5,
      'bytes': Uint8List.fromList(_emptyIdentities),
    });
    expect(handler.contexts.single.transportName, 'pageantWindow');
    expect(handler.contexts.single.peer.verified, isFalse, reason: 'the window request has no pid or exe');
    expect(handler.contexts.single.peer.pid, 0);
    expect(handler.contexts.single.peer.exePath, isNull);

    // The runner disconnects the pseudo-connection once the reply is in the mapping.
    await runner.emit('disconnected', {'connection': 5});
    await _until(() => runner.callsNamed('close').isNotEmpty);
    expect(runner.callsNamed('close').single.arguments, {'connection': 5});
  });

  test('the pipe names match the native side and the ssh_config form', () {
    expect(sshAgentWindowsPipePath(user: 'alice', idSuffix: ''), r'\\.\pipe\keevault.alice.ssh-agent');
    expect(
      sshAgentWindowsPipePath(user: 'DOMAIN user', idSuffix: '.dev'),
      r'\\.\pipe\keevault.DOMAIN_user.ssh-agent.dev',
    );
    expect(sshAgentWindowsPipePath(user: '', idSuffix: ''), r'\\.\pipe\keevault._.ssh-agent');
    expect(sshAgentPipeDisplayPath(r'\\.\pipe\keevault.alice.ssh-agent'), '//./pipe/keevault.alice.ssh-agent');
  });
}
