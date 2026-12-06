// libc calls for the Unix transport, through dart:ffi. Only *_io.dart files import this, so it is never built for the
// web. Layouts are those of glibc (Linux x64 and arm64) and of macOS (x64 and arm64).
//
// UNVERIFIED on macOS (written on Linux, not yet built or run there): the lstat symbol and uid offset on macOS, the
// passwd pw_dir offset, proc_pidpath. The Linux paths were run in stage 0A and in the listener tests.
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

final DynamicLibrary _process = DynamicLibrary.process();

final int Function() _getuid = _process.lookupFunction<Uint32 Function(), int Function()>('getuid');

final Pointer<Uint8> Function(int) _malloc = _process
    .lookupFunction<Pointer<Uint8> Function(IntPtr), Pointer<Uint8> Function(int)>('malloc');

final void Function(Pointer<Uint8>) _free = _process
    .lookupFunction<Void Function(Pointer<Uint8>), void Function(Pointer<Uint8>)>('free');

final int Function(Pointer<Uint8>, int) _chmod = _process
    .lookupFunction<Int32 Function(Pointer<Uint8>, Uint32), int Function(Pointer<Uint8>, int)>('chmod');

/// The real uid of this process.
int currentUid() => _getuid();

/// Runs [body] with [text] as a NUL-terminated C string in malloc'ed memory, freed afterwards.
T _withCString<T>(String text, T Function(Pointer<Uint8> p) body) {
  final bytes = utf8.encode(text);
  final p = _malloc(bytes.length + 1);
  try {
    final list = p.asTypedList(bytes.length + 1);
    list.setAll(0, bytes);
    list[bytes.length] = 0;
    return body(p);
  } finally {
    _free(p);
  }
}

/// Reads a NUL-terminated string of at most [max] bytes.
String _readCString(Pointer<Uint8> p, {int max = 4096}) {
  final bytes = <int>[];
  for (var i = 0; i < max; i++) {
    final b = p[i];
    if (b == 0) break;
    bytes.add(b);
  }
  return utf8.decode(bytes, allowMalformed: true);
}

/// `chmod(2)`. Returns 0 on success, -1 on failure.
int chmodPath(String path, int mode) => _withCString(path, (p) => _chmod(p, mode));

/// Byte offset of `st_uid` in `struct stat` for the ABI this process runs on, or null when the layout is not known.
int? _statUidOffset() {
  final abi = Abi.current();
  if (abi == Abi.linuxX64) return 28;
  if (abi == Abi.linuxArm64) return 24;
  // macOS 64-bit inode layout (st_dev 4, st_mode 2, st_nlink 2, st_ino 8, st_uid 4). UNVERIFIED.
  if (abi == Abi.macosX64 || abi == Abi.macosArm64) return 16;
  return null;
}

/// The owner uid of [path] itself (not a symlink target), or null when it cannot be read. Used to refuse a socket
/// directory that another user owns.
///
/// The `stat` layout is written for the ABIs listed in [_statUidOffset]. The stage 1 listener test compares the result
/// with `stat -c %u` on Linux, so a wrong offset fails there.
int? ownerUidOfPath(String path) {
  final offset = _statUidOffset();
  if (offset == null) return null;
  // On x64 macOS the 64-bit inode variant is the one that matches the layout above. UNVERIFIED.
  final symbol = Abi.current() == Abi.macosX64 ? r'lstat$INODE64' : 'lstat';
  final int Function(Pointer<Uint8>, Pointer<Uint8>) lstat;
  try {
    lstat = _process
        .lookupFunction<Int32 Function(Pointer<Uint8>, Pointer<Uint8>), int Function(Pointer<Uint8>, Pointer<Uint8>)>(
          symbol,
        );
  } on ArgumentError {
    return null;
  }
  const bufferSize = 256; // larger than any struct stat
  final buf = _malloc(bufferSize);
  try {
    final rc = _withCString(path, (p) => lstat(p, buf));
    if (rc != 0) return null;
    return ByteData.sublistView(buf.asTypedList(bufferSize)).getUint32(offset, Endian.host);
  } finally {
    _free(buf);
  }
}

/// The home directory of the account (`getpwuid`), or null when it cannot be read.
///
/// `struct passwd` puts `pw_dir` at offset 32 on glibc and at 48 on macOS (UNVERIFIED on macOS).
String? realHomeDirectory() {
  final Pointer<Uint8> Function(int) getpwuid;
  try {
    getpwuid = _process.lookupFunction<Pointer<Uint8> Function(Uint32), Pointer<Uint8> Function(int)>('getpwuid');
  } on ArgumentError {
    return null;
  }
  final pwOffset = Platform.isMacOS ? 48 : 32;
  final pw = getpwuid(_getuid());
  if (pw == nullptr) return null;
  final dir = Pointer<Pointer<Uint8>>.fromAddress(pw.address + pwOffset).value;
  if (dir == nullptr) return null;
  final home = _readCString(dir);
  return home.startsWith('/') ? home : null;
}

/// The executable path of [pid] through `proc_pidpath` (macOS). Null when it cannot be read.
/// UNVERIFIED: written on Linux, not yet run on macOS.
String? macProcPidPath(int pid) {
  final int Function(int, Pointer<Uint8>, int) procPidPath;
  try {
    procPidPath = _process
        .lookupFunction<Int32 Function(Int32, Pointer<Uint8>, Uint32), int Function(int, Pointer<Uint8>, int)>(
          'proc_pidpath',
        );
  } on ArgumentError {
    return null;
  }
  const bufferSize = 4096; // PROC_PIDPATHINFO_MAXSIZE is 4 * MAXPATHLEN
  final buf = _malloc(bufferSize);
  try {
    final n = procPidPath(pid, buf, bufferSize);
    if (n <= 0) return null;
    return _readCString(buf, max: n);
  } finally {
    _free(buf);
  }
}

/// The start time of [pid] in microseconds since the epoch (macOS), from `proc_pidinfo` with PROC_PIDTBSDINFO. Null when
/// it cannot be read. UNVERIFIED: written on Linux, not yet run on macOS.
///
/// `struct proc_bsdinfo` is 144 bytes; `pbi_start_tvsec` is at offset 128 and `pbi_start_tvusec` at 136 (the 64-bit
/// fields are aligned to 8 after `pbi_nice`).
int? macProcStartMicros(int pid) {
  final int Function(int, int, int, Pointer<Uint8>, int) procPidInfo;
  try {
    procPidInfo = _process
        .lookupFunction<
          Int32 Function(Int32, Int32, Uint64, Pointer<Uint8>, Int32),
          int Function(int, int, int, Pointer<Uint8>, int)
        >('proc_pidinfo');
  } on ArgumentError {
    return null;
  }
  const flavorTbsdInfo = 3; // PROC_PIDTBSDINFO
  const structSize = 144; // sizeof(struct proc_bsdinfo)
  final buf = _malloc(structSize);
  try {
    final n = procPidInfo(pid, flavorTbsdInfo, 0, buf, structSize);
    if (n < structSize) return null;
    final data = ByteData.sublistView(buf.asTypedList(structSize));
    final seconds = data.getUint64(128, Endian.host);
    final micros = data.getUint64(136, Endian.host);
    return seconds * 1000000 + micros;
  } finally {
    _free(buf);
  }
}
