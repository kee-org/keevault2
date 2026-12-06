// Stage 0A spike (plan D7, prototype questions 1, 4 and 5). Throwaway: not part of the app and not imported by it.
//
//   fvm dart run tool/ssh_agent_spikes/unix_socket_spike.dart probe <parent dir>
//       Checks dart:io Unix sockets: a 0700 directory and 0600 socket through libc chmod, SO_PEERCRED on accepted
//       connections, /proc lookups, bind on an existing path, what close() does to the file, stale sockets and the
//       108-byte sun_path limit.
//
//   dart compile exe tool/ssh_agent_spikes/unix_socket_spike.dart -o <bin>
//   <bin> serve --socket <path> --pub <file.pub> --upstream <agent socket> [--mode proxy|silent] [--fail-extensions]
//       A logging SSH agent. proxy: answers REQUEST_IDENTITIES from --pub and forwards every other request to the
//       upstream agent (a real ssh-agent holding the same key, so signatures are real). silent: reads and logs, never
//       replies. fail-extensions: answers every EXTENSION request with FAILURE. Logs message types, names and lengths
//       only: no key bytes, signatures, session ids or payloads.

import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

const int _solSocket = 1;
const int _soPeerCred = 17; // x86-64 and arm64 Linux
const int _maxFrame = 256 * 1024;
const int _mode0700 = 448;
const int _mode0600 = 384;

final DynamicLibrary _libc = DynamicLibrary.process();
final int Function(Pointer<Uint8>, int) _chmod = _libc
    .lookupFunction<Int32 Function(Pointer<Uint8>, Uint32), int Function(Pointer<Uint8>, int)>('chmod');
final int Function() _getuid = _libc.lookupFunction<Uint32 Function(), int Function()>('getuid');
final Pointer<Void> Function(int) _malloc = _libc
    .lookupFunction<Pointer<Void> Function(IntPtr), Pointer<Void> Function(int)>('malloc');
final void Function(Pointer<Void>) _free = _libc
    .lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('free');

void say(String s) => stdout.writeln(s);

int chmodPath(String path, int mode) {
  final bytes = utf8.encode(path);
  final p = _malloc(bytes.length + 1).cast<Uint8>();
  try {
    final list = p.asTypedList(bytes.length + 1);
    list.setAll(0, bytes);
    list[bytes.length] = 0;
    return _chmod(p, mode);
  } finally {
    _free(p.cast<Void>());
  }
}

String modeOf(String path) => (FileStat.statSync(path).mode & 0x1FF).toRadixString(8);

String typeOf(String path) => FileStat.statSync(path).type.toString();

bool existsSh(String path) => Process.runSync('test', ['-e', path]).exitCode == 0;

bool isSocketSh(String path) => Process.runSync('test', ['-S', path]).exitCode == 0;

int selfPid() => int.parse(Link('/proc/self').targetSync());

String readExe(int pid) {
  try {
    return Link('/proc/$pid/exe').targetSync();
  } catch (e) {
    return 'unavailable (${e.runtimeType})';
  }
}

/// Field 22 of `/proc/<pid>/stat` (start time in clock ticks since boot). The comm field can contain spaces, so
/// parsing starts after the last ')'; field 3 is then index 0, so field 22 is index 19.
String startTime(int pid) {
  try {
    final s = File('/proc/$pid/stat').readAsStringSync();
    final rest = s.substring(s.lastIndexOf(')') + 2).split(' ');
    return rest[19];
  } catch (e) {
    return 'unavailable';
  }
}

int? ppidOf(int pid) {
  try {
    for (final line in File('/proc/$pid/status').readAsLinesSync()) {
      if (line.startsWith('PPid:')) return int.parse(line.substring(5).trim());
    }
  } catch (_) {}
  return null;
}

List<String> ancestry(int pid) {
  final out = <String>[];
  var p = pid;
  for (var i = 0; i < 8 && p > 1; i++) {
    out.add('$p:${readExe(p).split('/').last}');
    final up = ppidOf(p);
    if (up == null) break;
    p = up;
  }
  return out;
}

class PeerCred {
  PeerCred(this.pid, this.uid, this.gid);
  final int pid;
  final int uid;
  final int gid;
  @override
  String toString() => 'pid=$pid uid=$uid gid=$gid';
}

PeerCred? peerCred(Socket s) {
  try {
    final raw = s.getRawOption(RawSocketOption(_solSocket, _soPeerCred, Uint8List(12)));
    final bd = ByteData.sublistView(raw);
    return PeerCred(bd.getInt32(0, Endian.host), bd.getUint32(4, Endian.host), bd.getUint32(8, Endian.host));
  } catch (e) {
    say('[peercred] getRawOption failed: ${e.runtimeType} ${e is SocketException ? e.osError : ''}');
    return null;
  }
}

String errText(Object e) {
  if (e is SocketException) return 'SocketException errno=${e.osError?.errorCode} ${e.osError?.message}';
  return e.runtimeType.toString();
}

const String _pyClient = '''
import socket, sys, time
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.connect(sys.argv[1])
time.sleep(float(sys.argv[2]))
''';

const String _pyStale = '''
import socket, sys
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.bind(sys.argv[1])
s.close()
''';

Future<void> runProbe(String parent) async {
  final uid = _getuid();
  say('[probe] uid=$uid self_pid=${selfPid()}');
  final dir = Directory('$parent/kvspike-${DateTime.now().microsecondsSinceEpoch}')..createSync(recursive: true);
  say('[probe] chmod dir 0700 rc=${chmodPath(dir.path, _mode0700)} mode=${modeOf(dir.path)}');

  final sockPath = '${dir.path}/agent.sock';
  say('[probe] socket path bytes=${utf8.encode(sockPath).length}');
  final server = await ServerSocket.bind(InternetAddress(sockPath, type: InternetAddressType.unix), 0);
  say('[probe] bound: type=${typeOf(sockPath)} isSocket(test -S)=${isSocketSh(sockPath)} mode=${modeOf(sockPath)}');
  say('[probe] chmod socket 0600 rc=${chmodPath(sockPath, _mode0600)} mode=${modeOf(sockPath)}');

  final peers = StreamIterator<Socket>(server);

  // Peer credentials from a separate process (python3 client), so pid, exe and ancestry are real.
  final child = await Process.start('python3', ['-c', _pyClient, sockPath, '2']);
  await peers.moveNext();
  final peer = peers.current;
  final cred = peerCred(peer);
  if (cred == null) {
    say('[probe] SO_PEERCRED: unavailable');
  } else {
    say('[probe] SO_PEERCRED from python child: $cred');
    say('[probe]   child pid=${child.pid} pid match=${cred.pid == child.pid} uid match=${cred.uid == uid}');
    say('[probe]   exe=${readExe(cred.pid)} starttime=${startTime(cred.pid)} ancestry=${ancestry(cred.pid)}');
  }
  peer.destroy();
  await child.exitCode;

  // Peer credentials from an in-process Dart client.
  final client = await Socket.connect(InternetAddress(sockPath, type: InternetAddressType.unix), 0);
  await peers.moveNext();
  final peer2 = peers.current;
  final cred2 = peerCred(peer2);
  say('[probe] SO_PEERCRED from Dart client: $cred2 (self_pid=${selfPid()}, uid match=${cred2?.uid == uid})');
  client.destroy();
  peer2.destroy();

  try {
    await ServerSocket.bind(InternetAddress(sockPath, type: InternetAddressType.unix), 0);
    say('[probe] bind over live socket: no error (unexpected)');
  } catch (e) {
    say('[probe] bind over existing path: ${errText(e)}');
  }

  await peers.cancel();
  await server.close();
  say('[probe] after close(): exists=${existsSh(sockPath)}');

  // Stale socket: a socket file whose process has gone away.
  final stale = '${dir.path}/stale.sock';
  final py = await Process.run('python3', ['-c', _pyStale, stale]);
  say('[probe] stale socket made, python rc=${py.exitCode} exists=${existsSh(stale)} isSocket=${isSocketSh(stale)}');
  try {
    await Socket.connect(InternetAddress(stale, type: InternetAddressType.unix), 0);
    say('[probe] connect to stale socket: connected (unexpected)');
  } catch (e) {
    say('[probe] connect to stale socket: ${errText(e)}');
  }
  try {
    await ServerSocket.bind(InternetAddress(stale, type: InternetAddressType.unix), 0);
    say('[probe] bind over stale socket: no error (unexpected)');
  } catch (e) {
    say('[probe] bind over stale socket without unlink: ${errText(e)}');
  }
  try {
    File(stale).deleteSync();
    say('[probe] File.deleteSync on stale socket: ok, exists=${existsSh(stale)}');
  } catch (e) {
    say('[probe] File.deleteSync on stale socket failed: ${errText(e)}');
  }
  final rebound = await ServerSocket.bind(InternetAddress(stale, type: InternetAddressType.unix), 0);
  say('[probe] rebind after unlink: ok');
  await rebound.close();

  // A regular file at the path must be refused by the listener, not unlinked.
  final regular = '${dir.path}/regular.sock';
  File(regular).writeAsStringSync('not a socket');
  say('[probe] regular file at path: type=${typeOf(regular)} isSocket=${isSocketSh(regular)} (listener must refuse)');

  // sun_path is 108 bytes including the NUL, so a path of 107 bytes is the longest that binds.
  for (final total in [107, 108]) {
    final name = 'l' * (total - dir.path.length - 1);
    final path = '${dir.path}/$name';
    try {
      final s = await ServerSocket.bind(InternetAddress(path, type: InternetAddressType.unix), 0);
      say('[probe] path of $total bytes: bound');
      await s.close();
    } catch (e) {
      say('[probe] path of $total bytes: ${errText(e)}');
    }
  }

  dir.deleteSync(recursive: true);
  say('[probe] cleaned up');
}

// ---------------------------------------------------------------------------------------------------------------
// Agent (serve mode)

class Framer {
  Uint8List _buf = Uint8List(0);
  final List<Uint8List> frames = [];

  void add(List<int> chunk) {
    final merged = Uint8List(_buf.length + chunk.length)
      ..setAll(0, _buf)
      ..setAll(_buf.length, chunk);
    _buf = merged;
    var off = 0;
    while (_buf.length - off >= 4) {
      final len = (_buf[off] << 24) | (_buf[off + 1] << 16) | (_buf[off + 2] << 8) | _buf[off + 3];
      if (len == 0 || len > _maxFrame) throw StateError('frame length $len refused');
      if (_buf.length - off - 4 < len) break;
      frames.add(Uint8List.fromList(_buf.sublist(off + 4, off + 4 + len)));
      off += 4 + len;
    }
    _buf = Uint8List.fromList(_buf.sublist(off));
  }
}

Uint8List encodeFrame(Uint8List body) {
  final out = Uint8List(4 + body.length);
  ByteData.sublistView(out).setUint32(0, body.length);
  out.setAll(4, body);
  return out;
}

Uint8List _u32(int v) => (ByteData(4)..setUint32(0, v)).buffer.asUint8List();

Uint8List identitiesAnswer(Uint8List blob, String comment) {
  final c = utf8.encode(comment);
  final out = BytesBuilder(copy: false)
    ..addByte(12)
    ..add(_u32(1))
    ..add(_u32(blob.length))
    ..add(blob)
    ..add(_u32(c.length))
    ..add(c);
  return out.takeBytes();
}

String msgName(int t) => switch (t) {
  5 => 'FAILURE',
  6 => 'SUCCESS',
  11 => 'REQUEST_IDENTITIES',
  12 => 'IDENTITIES_ANSWER',
  13 => 'SIGN_REQUEST',
  14 => 'SIGN_RESPONSE',
  27 => 'EXTENSION',
  28 => 'EXTENSION_FAILURE',
  _ => 'OTHER',
};

/// Reads big-endian uint32 length-prefixed strings from [body] starting at [start]. Returns the lengths of the
/// strings. Never logs contents.
List<int> stringLengths(Uint8List body, int start, int count) {
  final lens = <int>[];
  var pos = start;
  for (var i = 0; i < count; i++) {
    if (pos + 4 > body.length) return lens;
    final len = ByteData.sublistView(body, pos, pos + 4).getUint32(0);
    lens.add(len);
    pos += 4 + len;
  }
  return lens;
}

String pubComment(String line) {
  final parts = line.trim().split(RegExp(r'\s+'));
  return parts.length > 2 ? parts.sublist(2).join(' ') : '';
}

Future<Uint8List> roundTrip(String upstream, Uint8List body) async {
  final s = await Socket.connect(InternetAddress(upstream, type: InternetAddressType.unix), 0);
  final framer = Framer();
  final done = Completer<Uint8List>();
  s.listen(
    (chunk) {
      framer.add(chunk);
      if (framer.frames.isNotEmpty && !done.isCompleted) done.complete(framer.frames.first);
    },
    onDone: () {
      if (!done.isCompleted) done.completeError(StateError('upstream closed without reply'));
    },
    onError: (Object e) {
      if (!done.isCompleted) done.completeError(e);
    },
  );
  s.add(encodeFrame(body));
  try {
    return await done.future.timeout(const Duration(seconds: 30));
  } finally {
    s.destroy();
  }
}

Future<void> runServe(Map<String, String> opts, bool failExtensions) async {
  final socketPath = opts['socket']!;
  final mode = opts['mode'] ?? 'proxy';
  final upstream = opts['upstream'];
  final pubLine = File(opts['pub']!).readAsLinesSync().first;
  final blob = base64.decode(pubLine.trim().split(RegExp(r'\s+'))[1]);
  final comment = pubComment(pubLine);
  final uid = _getuid();

  final server = await ServerSocket.bind(InternetAddress(socketPath, type: InternetAddressType.unix), 0);
  chmodPath(socketPath, _mode0600);
  say('[serve] listening mode=$mode fail_extensions=$failExtensions socket_mode=${modeOf(socketPath)}');

  void shutdown() {
    unawaited(server.close());
    try {
      File(socketPath).deleteSync();
    } catch (_) {}
    exit(0);
  }

  ProcessSignal.sigterm.watch().listen((_) => shutdown());
  ProcessSignal.sigint.watch().listen((_) => shutdown());

  var connId = 0;
  server.listen((sock) {
    final id = ++connId;
    final cred = peerCred(sock);
    if (cred == null || cred.uid != uid) {
      say('[serve] conn#$id refused: peer uid ${cred?.uid} != $uid or unknown');
      sock.destroy();
      return;
    }
    say('[serve] conn#$id peer $cred exe=${readExe(cred.pid)} ancestry=${ancestry(cred.pid)}');

    final framer = Framer();
    var chain = Future<void>.value();
    var messages = 0;

    Future<void> handle(Uint8List body) async {
      messages++;
      final t = body[0];
      var detail = '';
      if (t == 27 && body.length >= 5) {
        final len = ByteData.sublistView(body, 1, 5).getUint32(0);
        detail = ' name=${utf8.decode(body.sublist(5, 5 + len), allowMalformed: true)}';
        final rest = stringLengths(body, 5 + len, 4);
        if (rest.isNotEmpty) detail += ' fields_len=$rest';
      } else if (t == 13) {
        detail = ' fields_len=${stringLengths(body, 1, 2)}';
      }
      say('[serve] conn#$id #$messages recv ${msgName(t)}($t) len=${body.length}$detail');
      if (mode == 'silent') return;

      Uint8List reply;
      if (t == 11) {
        reply = identitiesAnswer(blob, comment);
      } else if (t == 27 && failExtensions) {
        reply = Uint8List.fromList([5]);
      } else {
        if (upstream == null) {
          reply = Uint8List.fromList([5]);
        } else {
          reply = await roundTrip(upstream, body);
        }
      }
      say('[serve] conn#$id #$messages reply ${msgName(reply[0])}(${reply[0]}) len=${reply.length}');
      sock.add(encodeFrame(reply));
    }

    sock.listen(
      (chunk) {
        try {
          framer.add(chunk);
        } catch (e) {
          say('[serve] conn#$id framing error: ${e.toString()}');
          sock.destroy();
          return;
        }
        final batch = List<Uint8List>.from(framer.frames);
        framer.frames.clear();
        for (final f in batch) {
          chain = chain.then((_) => handle(f)).catchError((Object e) {
            say('[serve] conn#$id handler error: ${e.runtimeType}');
            sock.destroy();
          });
        }
      },
      onDone: () => say('[serve] conn#$id closed after $messages messages'),
      onError: (Object e) => say('[serve] conn#$id socket error: ${e.runtimeType}'),
    );
  });
}

Map<String, String> parseOpts(List<String> args) {
  final out = <String, String>{};
  for (var i = 0; i + 1 < args.length; i++) {
    if (args[i].startsWith('--')) {
      out[args[i].substring(2)] = args[i + 1];
    }
  }
  return out;
}

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln(
      'usage: probe <parent dir> | serve --socket P --pub F [--upstream S] [--mode proxy|silent] '
      '[--fail-extensions]',
    );
    exitCode = 64;
    return;
  }
  switch (args.first) {
    case 'probe':
      await runProbe(args.length > 1 ? args[1] : Directory.systemTemp.path);
    case 'serve':
      await runServe(parseOpts(args.sublist(1)), args.contains('--fail-extensions'));
    default:
      stderr.writeln('unknown command ${args.first}');
      exitCode = 64;
  }
}
