// The OS side of peer_info.dart: SO_PEERCRED on Linux, LOCAL_PEERPID and LOCAL_PEERCRED on macOS. Each read is
// best-effort: a failure leaves that field null, and the listener decides what a missing uid means.
//
// UNVERIFIED (macOS branch): written on Linux, not built or run on macOS. The socket options (SOL_LOCAL = 0,
// LOCAL_PEERCRED = 1, LOCAL_PEERPID = 2) and proc_pidpath are from the macOS headers.
import 'dart:io';
import 'dart:typed_data';

import 'package:keevault/ssh_agent/agent/connection_context.dart';
import 'package:keevault/ssh_agent/transport/libc_ffi.dart';
import 'package:keevault/ssh_agent/transport/peer_info.dart';

const int _solSocket = 1; // Linux
const int _soPeerCred = 17; // Linux, x86-64 and arm64

const int _solLocal = 0; // macOS
const int _localPeerCred = 1; // macOS, struct xucred
const int _localPeerPid = 2; // macOS

SshPeerInfo readUnixPeerInfo(Object socket, {required int ownUid}) {
  if (socket is! Socket) return buildPeerInfo(ownUid: ownUid);
  if (Platform.isLinux) return _linuxPeer(socket, ownUid);
  if (Platform.isMacOS) return _macPeer(socket, ownUid);
  return buildPeerInfo(ownUid: ownUid);
}

SshPeerInfo _linuxPeer(Socket socket, int ownUid) {
  final creds = _rawOption(socket, _solSocket, _soPeerCred, 12, parseLinuxPeerCredentials);
  final pid = creds?.pid;
  final uid = creds?.uid;
  if (pid == null || pid <= 0) return buildPeerInfo(ownUid: ownUid, uid: uid);
  return buildPeerInfo(
    ownUid: ownUid,
    pid: pid,
    uid: uid,
    exePath: _linkTarget('/proc/$pid/exe'),
    startTime: _startTime(pid),
    parentChain: _parentChain(pid),
  );
}

SshPeerInfo _macPeer(Socket socket, int ownUid) {
  final pid = _rawOption(socket, _solLocal, _localPeerPid, 4, parseMacPeerPid);
  final uid = _rawOption(socket, _solLocal, _localPeerCred, 76, parseMacPeerUid);
  if (pid == null || pid <= 0) return buildPeerInfo(ownUid: ownUid, uid: uid);
  return buildPeerInfo(
    ownUid: ownUid,
    pid: pid,
    uid: uid,
    exePath: macProcPidPath(pid),
    startTime: macProcStartMicros(pid),
  );
}

/// The re-check for one accepted connection (see peer_info.dart). The closure reads the pid again from [socket] (the
/// kernel keeps the credentials of the connecting process) and then the process's start time and executable. Any
/// difference from [captured], including a process that has gone, makes it false.
bool Function()? unixPeerStillValidHook(Object socket, SshPeerInfo captured, {required int ownUid}) {
  if (socket is! Socket || !captured.isIdentifiable) return null;
  return () => isSamePeerProcess(
    captured: captured,
    current: readUnixPeerInfo(socket, ownUid: ownUid),
  );
}

/// Reads one socket option of [length] bytes and parses it. Null when the option cannot be read.
T? _rawOption<T>(Socket socket, int level, int option, int length, T? Function(Uint8List raw) parse) {
  try {
    return parse(socket.getRawOption(RawSocketOption(level, option, Uint8List(length))));
  } on Object {
    return null;
  }
}

String? _linkTarget(String path) {
  try {
    return Link(path).targetSync();
  } on Object {
    return null;
  }
}

String? _readText(String path) {
  try {
    return File(path).readAsStringSync();
  } on Object {
    return null;
  }
}

int? _startTime(int pid) {
  final stat = _readText('/proc/$pid/stat');
  return stat == null ? null : parseProcStatStartTime(stat);
}

int? _parentPid(int pid) {
  final status = _readText('/proc/$pid/status');
  return status == null ? null : parseProcStatusPpid(status);
}

/// Executable paths of the ancestors, nearest first, up to [kPeerParentChainDepth] levels. Stops at init (pid 1) or at
/// the first ancestor that cannot be read. An ancestor whose executable cannot be read is skipped.
List<String> _parentChain(int pid) {
  final chain = <String>[];
  var current = pid;
  for (var level = 0; level < kPeerParentChainDepth; level++) {
    final parent = _parentPid(current);
    if (parent == null || parent <= 1) break;
    final exe = _linkTarget('/proc/$parent/exe');
    if (exe != null) chain.add(exe);
    current = parent;
  }
  return chain;
}
