// Who is on the other end of a Unix socket connection. The pure parsers here turn the raw kernel and /proc values into
// facts and are unit tested with strings. The OS reads are in peer_info_io.dart (VM on Linux and macOS); the web gets
// peer_info_stub.dart. Web-safe.
//
// Linux: SO_PEERCRED gives pid, uid and gid. /proc/<pid>/exe, /proc/<pid>/stat (field 22, the start time) and the PPid
// chain in /proc/<pid>/status give the rest.
// macOS (UNVERIFIED, written on Linux): LOCAL_PEERPID gives the pid, LOCAL_PEERCRED gives the uid (struct xucred),
// proc_pidpath gives the executable and proc_pidinfo (PROC_PIDTBSDINFO) the start time. The parent chain is not read.
//
// Identity re-check: a connection's peer is captured once at accept. Before every request the session calls the hook
// from unixPeerStillValidHook, which reads the pid again from the same socket and compares pid, start time and
// executable. A reused pid has a different start time, so it fails the comparison.
import 'dart:typed_data';

import 'package:keevault/ssh_agent/agent/connection_context.dart';

import 'peer_info_stub.dart' if (dart.library.io) 'peer_info_io.dart' as impl;

/// The peer of [socket] (a dart:io `Socket` on the VM; any object on the web, where the stub returns
/// [SshPeerInfo.unknown]).
///
/// [ownUid] is this process's uid. `verified` is true only when the uid matched [ownUid] and a pid and an executable
/// path were read. A peer whose uid cannot be read has `uid == null`, and the listener refuses it.
SshPeerInfo readUnixPeerInfo(Object socket, {required int ownUid}) => impl.readUnixPeerInfo(socket, ownUid: ownUid);

/// The hook the session calls before every request (SshAgentSession.peerStillValid) for a Unix connection accepted from
/// [socket] whose peer was [captured]. It re-reads the peer from the socket and compares it with [captured] (see
/// [isSamePeerProcess]). Null when the peer cannot be identified, so there is nothing to re-check, and on the web.
bool Function()? unixPeerStillValidHook(Object socket, SshPeerInfo captured, {required int ownUid}) =>
    impl.unixPeerStillValidHook(socket, captured, ownUid: ownUid);

/// Raw credentials from SO_PEERCRED (`struct ucred`: pid, uid, gid, native endian).
final class SshLinuxPeerCredentials {
  const SshLinuxPeerCredentials({required this.pid, required this.uid, required this.gid});

  final int pid;
  final int uid;
  final int gid;
}

/// Parses the 12-byte value SO_PEERCRED returns. Null when the buffer is too short.
SshLinuxPeerCredentials? parseLinuxPeerCredentials(Uint8List raw) {
  if (raw.length < 12) return null;
  final data = ByteData.sublistView(raw);
  return SshLinuxPeerCredentials(
    pid: data.getInt32(0, Endian.host),
    uid: data.getUint32(4, Endian.host),
    gid: data.getUint32(8, Endian.host),
  );
}

/// The pid from LOCAL_PEERPID (a `pid_t`, 4 bytes, native endian). Null when the buffer is too short.
int? parseMacPeerPid(Uint8List raw) {
  if (raw.length < 4) return null;
  return ByteData.sublistView(raw).getInt32(0, Endian.host);
}

/// The uid from LOCAL_PEERCRED (`struct xucred`: `cr_version` then `cr_uid`, both 32-bit, native endian). Null when the
/// buffer is too short or the version is not 0.
int? parseMacPeerUid(Uint8List raw) {
  if (raw.length < 8) return null;
  final data = ByteData.sublistView(raw);
  if (data.getUint32(0, Endian.host) != 0) return null;
  return data.getUint32(4, Endian.host);
}

/// Field 22 (`starttime`, clock ticks since boot) of a `/proc/<pid>/stat` line.
///
/// Field 2 is `(comm)`, which can contain spaces and `)`, so the parse starts after the LAST `)`. After it, field 3 is
/// the first token, so field 22 is token 19. Null when the line is malformed.
int? parseProcStatStartTime(String stat) {
  final close = stat.lastIndexOf(')');
  if (close < 0 || close + 2 > stat.length) return null;
  final fields = stat.substring(close + 2).split(' ');
  if (fields.length < 20) return null;
  return int.tryParse(fields[19]);
}

/// The `PPid:` value of a `/proc/<pid>/status` file. Null when the line is missing or not a number.
int? parseProcStatusPpid(String status) {
  for (final line in status.split('\n')) {
    if (line.startsWith('PPid:')) return int.tryParse(line.substring(5).trim());
  }
  return null;
}

/// Builds the peer from what was read. [verified] is true only when the uid matched [ownUid], the pid is positive and
/// the executable path was read.
SshPeerInfo buildPeerInfo({
  required int ownUid,
  int? pid,
  int? uid,
  String? exePath,
  int? startTime,
  List<String> parentChain = const [],
}) {
  final verified = uid != null && uid == ownUid && pid != null && pid > 0 && exePath != null;
  return SshPeerInfo(
    pid: pid,
    uid: uid,
    exePath: exePath,
    startTime: startTime,
    verified: verified,
    parentChain: List.unmodifiable(parentChain),
  );
}

/// The most ancestors walked from the peer (PPid chain). Four levels is enough to reach the terminal or the launcher.
const int kPeerParentChainDepth = 4;

/// True when [current] is the same process as [captured] (taken at accept): the same pid, start time and executable.
///
/// A reused pid has the same number but a different start time, so it compares unequal. A peer that was never
/// identifiable (see [SshPeerInfo.isIdentifiable]) is never the same process, so there is nothing to re-check for it.
bool isSamePeerProcess({required SshPeerInfo captured, required SshPeerInfo current}) {
  if (!captured.isIdentifiable) return false;
  return current.isIdentifiable && current.identity == captured.identity;
}
