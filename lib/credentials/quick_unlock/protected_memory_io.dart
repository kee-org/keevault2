// Memory for a secret that the locked Linux app has to keep (SessionMemoryBackend), and the check that nothing else can
// read it.
//
// What keeps other programs of the same user out is the process flag set by linux/runner/process_hardening.cc. The memory
// here is separate from the Dart heap so that it can be wiped, and is kept out of swap, core dumps and child processes.

import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:keevault/logging/logger.dart';

const _prGetDumpable = 3;
const _protReadWrite = 0x1 | 0x2;
const _mapPrivateAnonymous = 0x02 | 0x20;
const _madvDontFork = 10;
const _madvDontDump = 16;
const _pageSize = 4096;

final DynamicLibrary _libc = DynamicLibrary.process();

// prctl is variadic in C, but reads its arguments as unsigned longs.
final int Function(int, int, int, int, int) _prctl = _libc
    .lookupFunction<
      Int32 Function(Int32, VarArgs<(UnsignedLong, UnsignedLong, UnsignedLong, UnsignedLong)>),
      int Function(int, int, int, int, int)
    >('prctl');
final Pointer<Uint8> Function(Pointer<Void>, int, int, int, int, int) _mmap = _libc
    .lookupFunction<
      Pointer<Uint8> Function(Pointer<Void>, Size, Int32, Int32, Int32, Long),
      Pointer<Uint8> Function(Pointer<Void>, int, int, int, int, int)
    >('mmap');
final int Function(Pointer<Uint8>, int) _munmap = _libc
    .lookupFunction<Int32 Function(Pointer<Uint8>, Size), int Function(Pointer<Uint8>, int)>('munmap');
final int Function(Pointer<Uint8>, int) _mlock = _libc
    .lookupFunction<Int32 Function(Pointer<Uint8>, Size), int Function(Pointer<Uint8>, int)>('mlock');
final int Function(Pointer<Uint8>, int, int) _madvise = _libc
    .lookupFunction<Int32 Function(Pointer<Uint8>, Size, Int32), int Function(Pointer<Uint8>, int, int)>('madvise');

/// Whether the kernel denies other programs of this user access to this process now. Asked each time, because it is the
/// only thing that keeps them out.
bool isProcessMemoryProtected() {
  if (!Platform.isLinux) return false;
  try {
    return _prctl(_prGetDumpable, 0, 0, 0, 0) == 0;
  } catch (e) {
    l.w('Could not check whether the process memory is protected (${e.runtimeType})');
    return false;
  }
}

/// One secret, outside the Dart heap. [dispose] overwrites it.
class SecretBuffer {
  SecretBuffer._(this._memory, this._size, this._length);

  /// Copies [secret]. Throws [StateError] when there is no memory.
  factory SecretBuffer.of(List<int> secret) {
    final size = (max(secret.length, 1) + _pageSize - 1) ~/ _pageSize * _pageSize;
    final memory = _mmap(nullptr, size, _protReadWrite, _mapPrivateAnonymous, -1, 0);
    if (memory.address == -1 || memory == nullptr) throw StateError('mmap failed');
    // Swap and core dumps can only be read by root, so failing to exclude the memory from them is not a reason to stop.
    if (_mlock(memory, size) != 0) l.w('A secret could not be locked in memory');
    _madvise(memory, size, _madvDontDump);
    _madvise(memory, size, _madvDontFork);
    memory.asTypedList(secret.length).setAll(0, secret);
    return SecretBuffer._(memory, size, secret.length);
  }

  final Pointer<Uint8> _memory;
  final int _size;
  final int _length;
  bool _disposed = false;

  /// A copy, for immediate use.
  Uint8List read() {
    if (_disposed) throw StateError('The secret was wiped');
    return Uint8List.fromList(_memory.asTypedList(_length));
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _memory.asTypedList(_size).fillRange(0, _size, 0);
    _munmap(_memory, _size);
  }
}
