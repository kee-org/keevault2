// Stage 0B spike (plan D6, prototype question 6). Throwaway: not part of the app and not imported by it.
//
//   fvm dart run tool/ssh_agent_spikes/ffi_sign.dart [path to libkv_ssh_crypto.so]
//
// Loads the Rust signer built by native/kv_ssh_crypto (cargo build --release), generates throwaway keys with
// ssh-keygen, and checks the native signatures three ways:
//   1. The public key blob equals the one in the .pub file.
//   2. Ed25519 and RSA (PKCS#1 v1.5 is deterministic) signatures are byte-identical to what a real ssh-agent returns
//      for the same key, data and flags. ECDSA is randomised, so it is checked by 3 only.
//   3. Each signature is wrapped in an SSHSIG envelope and checked by OpenSSH: `ssh-keygen -Y check-novalidate`
//      must accept it, and must reject the same envelope over a changed message.
// It also exercises the error codes and times signing. Key files live only under a temporary directory that is deleted
// at the end. Nothing secret is printed: only key types, codes, results and timings.

import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha512;

const _ok = 0;
const _errParse = 2;
const _errEncrypted = 3;
const _errUnsupportedFlags = 5;
const _errInvalidHandle = 6;
const _errBufferTooSmall = 7;

const _flagRsaSha256 = 2;
const _flagRsaSha512 = 4;

// ---------------------------------------------------------------------------------------------------------------------
// FFI bindings to the crate's C ABI.

typedef _LoadC = Int32 Function(Pointer<Uint8>, IntPtr, Pointer<Uint64>);
typedef _Load = int Function(Pointer<Uint8>, int, Pointer<Uint64>);
typedef _BlobC = Int32 Function(Uint64, Pointer<Uint8>, IntPtr, Pointer<IntPtr>);
typedef _Blob = int Function(int, Pointer<Uint8>, int, Pointer<IntPtr>);
typedef _SignC = Int32 Function(Uint64, Pointer<Uint8>, IntPtr, Uint32, Pointer<Uint8>, IntPtr, Pointer<IntPtr>);
typedef _Sign = int Function(int, Pointer<Uint8>, int, int, Pointer<Uint8>, int, Pointer<IntPtr>);
typedef _FreeC = Int32 Function(Uint64);
typedef _Free = int Function(int);
typedef _FreeAllC = Int32 Function();
typedef _FreeAll = int Function();

final DynamicLibrary _libc = DynamicLibrary.process();
final Pointer<Void> Function(int) _malloc = _libc
    .lookupFunction<Pointer<Void> Function(IntPtr), Pointer<Void> Function(int)>('malloc');
final void Function(Pointer<Void>) _mfree = _libc
    .lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('free');

const _ptrSize = 8; // 64-bit Linux

class Native {
  Native(String path) {
    final lib = DynamicLibrary.open(path);
    _load = lib.lookupFunction<_LoadC, _Load>('kv_ssh_load_openssh');
    _blob = lib.lookupFunction<_BlobC, _Blob>('kv_ssh_public_blob');
    _sign = lib.lookupFunction<_SignC, _Sign>('kv_ssh_sign');
    _free = lib.lookupFunction<_FreeC, _Free>('kv_ssh_free');
    _freeAll = lib.lookupFunction<_FreeAllC, _FreeAll>('kv_ssh_free_all');
  }

  late final _Load _load;
  late final _Blob _blob;
  late final _Sign _sign;
  late final _Free _free;
  late final _FreeAll _freeAll;

  /// Returns (status, handle).
  (int, int) load(Uint8List keyText) {
    final input = _copyIn(keyText);
    final handleOut = _malloc(8).cast<Uint64>();
    try {
      final rc = _load(input, keyText.length, handleOut);
      return (rc, rc == _ok ? handleOut.value : 0);
    } finally {
      _wipeAndFree(input, keyText.length);
      _mfree(handleOut.cast());
    }
  }

  (int, Uint8List) publicBlob(int handle) => _withOut((out, cap, len) => _blob(handle, out, cap, len));

  (int, Uint8List) sign(int handle, Uint8List data, int flags) {
    final input = _copyIn(data);
    try {
      return _withOut((out, cap, len) => _sign(handle, input, data.length, flags, out, cap, len));
    } finally {
      _wipeAndFree(input, data.length);
    }
  }

  int free(int handle) => _free(handle);
  int freeAll() => _freeAll();

  /// Calls [call] with a malloc'd output buffer. If the library reports the buffer is too small it writes the needed
  /// size, and the call is repeated once with that size.
  (int, Uint8List) _withOut(int Function(Pointer<Uint8>, int, Pointer<IntPtr>) call) {
    var cap = 16 * 1024;
    for (var attempt = 0; attempt < 2; attempt++) {
      final out = _malloc(cap).cast<Uint8>();
      final lenOut = _malloc(_ptrSize).cast<IntPtr>();
      try {
        final rc = call(out, cap, lenOut);
        final len = lenOut.value;
        if (rc == _errBufferTooSmall && attempt == 0) {
          cap = len;
          continue;
        }
        final bytes = Uint8List(rc == _ok ? len : 0);
        for (var i = 0; i < bytes.length; i++) {
          bytes[i] = out[i];
        }
        return (rc, bytes);
      } finally {
        _wipeAndFree(out, cap);
        _mfree(lenOut.cast());
      }
    }
    throw StateError('buffer sizing did not converge');
  }

  Pointer<Uint8> _copyIn(Uint8List bytes) {
    final p = _malloc(bytes.isEmpty ? 1 : bytes.length).cast<Uint8>();
    for (var i = 0; i < bytes.length; i++) {
      p[i] = bytes[i];
    }
    return p;
  }

  void _wipeAndFree(Pointer<Uint8> p, int len) {
    for (var i = 0; i < len; i++) {
      p[i] = 0;
    }
    _mfree(p.cast());
  }
}

// ---------------------------------------------------------------------------------------------------------------------
// SSH wire helpers (only what this spike needs).

Uint8List _u32(int v) => (ByteData(4)..setUint32(0, v)).buffer.asUint8List();

Uint8List _str(List<int> bytes) => Uint8List.fromList([..._u32(bytes.length), ...bytes]);

Uint8List _cat(List<List<int>> parts) => Uint8List.fromList([for (final p in parts) ...p]);

/// Reads an SSH string at [pos]; returns (bytes, next position).
(Uint8List, int) _readStr(Uint8List buf, int pos) {
  final n = ByteData.sublistView(buf, pos, pos + 4).getUint32(0);
  return (Uint8List.sublistView(buf, pos + 4, pos + 4 + n), pos + 4 + n);
}

/// The data an SSHSIG signature covers (PROTOCOL.sshsig): magic, namespace, reserved, hash name, hash of the message.
Uint8List _sshsigSignedData(String namespace, String hashAlg, Uint8List message) {
  return _cat([
    ascii.encode('SSHSIG'),
    _str(utf8.encode(namespace)),
    _str(const []),
    _str(utf8.encode(hashAlg)),
    _str(sha512.convert(message).bytes),
  ]);
}

/// Armored SSHSIG (PROTOCOL.sshsig) around [signatureBlob] for [publicBlob].
String _sshsigArmor(Uint8List publicBlob, String namespace, String hashAlg, Uint8List signatureBlob) {
  final body = _cat([
    ascii.encode('SSHSIG'),
    _u32(1),
    _str(publicBlob),
    _str(utf8.encode(namespace)),
    _str(const []),
    _str(utf8.encode(hashAlg)),
    _str(signatureBlob),
  ]);
  final b64 = base64.encode(body);
  final lines = <String>[];
  for (var i = 0; i < b64.length; i += 70) {
    lines.add(b64.substring(i, i + 70 > b64.length ? b64.length : i + 70));
  }
  return '-----BEGIN SSH SIGNATURE-----\n${lines.join('\n')}\n-----END SSH SIGNATURE-----\n';
}

// ---------------------------------------------------------------------------------------------------------------------
// Agent client, for the byte-for-byte comparison with a real ssh-agent.

Future<Uint8List> _agentSign(String socketPath, Uint8List keyBlob, Uint8List data, int flags) async {
  final socket = await Socket.connect(InternetAddress(socketPath, type: InternetAddressType.unix), 0);
  final received = BytesBuilder();
  final frames = StreamIterator<List<int>>(socket);
  try {
    final frame = _cat([
      [13],
      _str(keyBlob),
      _str(data),
      _u32(flags),
    ]);
    socket
      ..add(_u32(frame.length))
      ..add(frame);
    await socket.flush();
    while (true) {
      final bytes = received.toBytes();
      if (bytes.length >= 4) {
        final n = ByteData.sublistView(bytes, 0, 4).getUint32(0);
        if (bytes.length >= 4 + n) {
          if (bytes[4] != 14) throw StateError('agent replied with message type ${bytes[4]}');
          return _readStr(bytes, 5).$1;
        }
      }
      if (!await frames.moveNext()) throw StateError('agent closed the connection');
      received.add(frames.current);
    }
  } finally {
    await frames.cancel();
    await socket.close();
  }
}

// ---------------------------------------------------------------------------------------------------------------------

int _failures = 0;

void _check(bool ok, String label) {
  stdout.writeln('${ok ? 'PASS' : 'FAIL'}  $label');
  if (!ok) _failures++;
}

Future<ProcessResult> _run(String exe, List<String> args, {String? stdin, Map<String, String>? env}) async {
  if (stdin == null) return Process.run(exe, args, environment: env);
  final p = await Process.start(exe, args, environment: env);
  p.stdin.write(stdin);
  await p.stdin.close();
  final out = await p.stdout.transform(utf8.decoder).join();
  final err = await p.stderr.transform(utf8.decoder).join();
  return ProcessResult(p.pid, await p.exitCode, out, err);
}

bool _bytesEqual(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

Future<void> main(List<String> args) async {
  final libPath = args.isNotEmpty
      ? args.first
      : '${Directory.current.path}/native/kv_ssh_crypto/target/release/libkv_ssh_crypto.so';
  if (!File(libPath).existsSync()) {
    stderr.writeln('Missing $libPath: run cargo build --release in native/kv_ssh_crypto first');
    exitCode = 2;
    return;
  }
  final native = Native(libPath);
  final tmp = Directory.systemTemp.createTempSync('kv_ssh_0b_');
  final agentSock = '${tmp.path}/agent.sock';
  Process? agent;
  try {
    stdout.writeln('library: $libPath (${File(libPath).lengthSync()} bytes)');

    // --- keys -----------------------------------------------------------------------------------------------------
    Future<void> keygen(String name, List<String> type, {String passphrase = ''}) async {
      final r = await _run('ssh-keygen', [
        '-q',
        '-C',
        'spike-0b',
        '-N',
        passphrase,
        '-f',
        '${tmp.path}/$name',
        ...type,
      ]);
      if (r.exitCode != 0) throw StateError('ssh-keygen $name failed: ${r.stderr}');
    }

    await keygen('ed25519', ['-t', 'ed25519']);
    await keygen('rsa3072', ['-t', 'rsa', '-b', '3072']);
    await keygen('ecdsa256', ['-t', 'ecdsa', '-b', '256']);
    await keygen('ecdsa384', ['-t', 'ecdsa', '-b', '384']);
    await keygen('ecdsa521', ['-t', 'ecdsa', '-b', '521']);
    await keygen('ed25519-enc', ['-t', 'ed25519'], passphrase: 'spike-passphrase');

    // --- agent ----------------------------------------------------------------------------------------------------
    agent = await Process.start('ssh-agent', ['-D', '-a', agentSock]);
    unawaited(agent.stdout.drain<void>());
    unawaited(agent.stderr.drain<void>());
    for (var i = 0; i < 100 && !File(agentSock).existsSync(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    final env = {'SSH_AUTH_SOCK': agentSock};
    for (final name in ['ed25519', 'rsa3072', 'ecdsa256', 'ecdsa384', 'ecdsa521']) {
      final r = await _run('ssh-add', ['${tmp.path}/$name'], env: env);
      if (r.exitCode != 0) throw StateError('ssh-add $name failed: ${r.stderr}');
    }

    final message = Uint8List.fromList(utf8.encode('Kee Vault 0B spike message ${DateTime.now().toUtc()}'));
    final tampered = Uint8List.fromList([...message, 0x21]);
    const namespace = 'kv-spike-0b';

    // --- load, public blobs -----------------------------------------------------------------------------------------
    final handles = <String, int>{};
    final pubBlobs = <String, Uint8List>{};
    for (final name in ['ed25519', 'rsa3072', 'ecdsa256', 'ecdsa384', 'ecdsa521']) {
      final text = Uint8List.fromList(File('${tmp.path}/$name').readAsBytesSync());
      final (rc, h) = native.load(text);
      _check(rc == _ok, 'load $name (unencrypted OpenSSH key) -> status $rc');
      handles[name] = h;
      final pubFields = File('${tmp.path}/$name.pub').readAsStringSync().trim().split(' ');
      final expected = base64.decode(pubFields[1]);
      final (brc, blob) = native.publicBlob(h);
      pubBlobs[name] = blob;
      _check(brc == _ok && _bytesEqual(blob, expected), 'public blob matches $name.pub (${pubFields[0]})');
    }

    // --- signatures -----------------------------------------------------------------------------------------------
    final cases = <(String, int, String)>[
      ('ed25519', 0, 'ssh-ed25519'),
      ('ecdsa256', 0, 'ecdsa-sha2-nistp256'),
      ('ecdsa384', 0, 'ecdsa-sha2-nistp384'),
      ('ecdsa521', 0, 'ecdsa-sha2-nistp521'),
      ('rsa3072', _flagRsaSha256, 'rsa-sha2-256'),
      ('rsa3072', _flagRsaSha512, 'rsa-sha2-512'),
    ];
    for (final (name, flags, alg) in cases) {
      final h = handles[name]!;
      final label = '$name flags=$flags';
      final (rc, ours) = native.sign(h, message, flags);
      _check(rc == _ok, 'sign $label -> status $rc');
      if (rc != _ok) continue;
      _check(utf8.decode(_readStr(ours, 0).$1) == alg, 'signature algorithm for $label is $alg');

      // (2) Agent comparison: the deterministic schemes must match byte for byte.
      if (!name.startsWith('ecdsa')) {
        final agentSig = await _agentSign(agentSock, pubBlobs[name]!, message, flags);
        _check(_bytesEqual(ours, agentSig), 'signature for $label is byte-identical to ssh-agent');
      }

      // (3) SSHSIG envelope, checked by OpenSSH. Signing the SSHSIG signed-data uses the same native path.
      final (src, sshsigSig) = native.sign(h, _sshsigSignedData(namespace, 'sha512', message), flags);
      _check(src == _ok, 'sign SSHSIG signed-data for $label -> status $src');
      if (src != _ok) continue;
      final armor = _sshsigArmor(pubBlobs[name]!, namespace, 'sha512', sshsigSig);
      final sigFile = File('${tmp.path}/sig_${name}_$flags.sig')..writeAsStringSync(armor);
      final accepted = await _run('ssh-keygen', [
        '-Y',
        'check-novalidate',
        '-n',
        namespace,
        '-s',
        sigFile.path,
      ], stdin: utf8.decode(message));
      _check(accepted.exitCode == 0, 'ssh-keygen -Y check-novalidate accepts the SSHSIG for $label');
      final rejected = await _run('ssh-keygen', [
        '-Y',
        'check-novalidate',
        '-n',
        namespace,
        '-s',
        sigFile.path,
      ], stdin: utf8.decode(tampered));
      _check(rejected.exitCode != 0, 'ssh-keygen rejects the same SSHSIG over a changed message for $label');
    }

    // --- error codes and lifecycle --------------------------------------------------------------------------------
    final (encRc, _) = native.load(Uint8List.fromList(File('${tmp.path}/ed25519-enc').readAsBytesSync()));
    _check(encRc == _errEncrypted, 'passphrase-protected key is refused with KV_ERR_ENCRYPTED (status $encRc)');
    final (garbRc, _) = native.load(Uint8List.fromList(utf8.encode('not a key')));
    _check(garbRc == _errParse, 'garbage input is refused with KV_ERR_PARSE (status $garbRc)');
    // Stage 4D changed this: flags 0 is ssh-rsa (SHA-1, RFC 9987) and both hash bits select rsa-sha2-256, as OpenSSH.
    final (sha1Rc, sha1Blob) = native.sign(handles['rsa3072']!, message, 0);
    _check(
      sha1Rc == _ok && utf8.decode(_readStr(sha1Blob, 0).$1) == 'ssh-rsa',
      'RSA with flags 0 signs as ssh-rsa (status $sha1Rc)',
    );
    final (bothRc, bothBlob) = native.sign(handles['rsa3072']!, message, _flagRsaSha256 | _flagRsaSha512);
    _check(
      bothRc == _ok && utf8.decode(_readStr(bothBlob, 0).$1) == 'rsa-sha2-256',
      'RSA with both hash flags signs as rsa-sha2-256 (status $bothRc)',
    );
    final (unknownRc, _) = native.sign(handles['rsa3072']!, message, 0x08);
    _check(unknownRc == _errUnsupportedFlags, 'unknown flag bit 0x08 is refused (status $unknownRc)');
    _check(native.free(handles['ed25519']!) == _ok, 'free of a live handle');
    _check(
      native.free(handles['ed25519']!) == _errInvalidHandle,
      'second free of the same handle is KV_ERR_INVALID_HANDLE',
    );
    final (freedRc, _) = native.sign(handles['ed25519']!, message, 0);
    _check(freedRc == _errInvalidHandle, 'signing with a freed handle is refused (status $freedRc)');
    _check(native.freeAll() == _ok, 'free_all');
    final (afterRc, _) = native.sign(handles['rsa3072']!, message, _flagRsaSha256);
    _check(afterRc == _errInvalidHandle, 'every handle is gone after free_all (status $afterRc)');

    // --- timing -----------------------------------------------------------------------------------------------------
    final edH = native.load(Uint8List.fromList(File('${tmp.path}/ed25519').readAsBytesSync())).$2;
    final rsaH = native.load(Uint8List.fromList(File('${tmp.path}/rsa3072').readAsBytesSync())).$2;
    final sw = Stopwatch()..start();
    const edOps = 1000;
    for (var i = 0; i < edOps; i++) {
      native.sign(edH, message, 0);
    }
    stdout.writeln('timing: ed25519 sign ${(sw.elapsedMicroseconds / edOps).toStringAsFixed(1)} us/op ($edOps ops)');
    sw
      ..reset()
      ..start();
    const rsaOps = 200;
    for (var i = 0; i < rsaOps; i++) {
      native.sign(rsaH, message, _flagRsaSha256);
    }
    stdout.writeln(
      'timing: rsa3072 sha256 sign ${(sw.elapsedMicroseconds / rsaOps / 1000).toStringAsFixed(2)} ms/op ($rsaOps ops)',
    );
    native.freeAll();
  } finally {
    agent?.kill();
    await agent?.exitCode;
    tmp.deleteSync(recursive: true);
  }
  stdout.writeln(_failures == 0 ? 'ALL CHECKS PASSED' : '$_failures CHECK(S) FAILED');
  if (_failures != 0) exitCode = 1;
}
