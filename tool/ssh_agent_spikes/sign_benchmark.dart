// Stage 1F, plan question 7, extended in stage 4D: how long signing takes, in Dart (DartSshSigner) and natively
// (NativeSshSigner over libkv_ssh_crypto), on the Dart VM.
//
// Run from the repository root:
//   fvm dart run tool/ssh_agent_spikes/sign_benchmark.dart [samples]
//   fvm dart compile exe tool/ssh_agent_spikes/sign_benchmark.dart -o <out>/sign_benchmark && <out>/sign_benchmark [samples]
// The native column needs the library: KV_SSH_CRYPTO_LIB, or native/kv_ssh_crypto/target/release/<library> (built with
// cargo build --release). Without it the native column says so and the Dart numbers are still printed.
//
// Keys are the unencrypted test vectors under test/ssh_agent/vectors/openssh (test data only). Each case loads its key
// once, does two warm-up signs, then reports the median, minimum and maximum of [samples] timed signs (default 20).
// The mode line says whether this is JIT (`dart run`) or AOT (`dart compile exe`, `dart.vm.product` is true).
import 'dart:io';
import 'dart:typed_data';

import 'package:keevault/ssh_agent/crypto/dart_ssh_signer.dart';
import 'package:keevault/ssh_agent/crypto/native_ssh_signer.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signer.dart';
import 'package:keevault/ssh_agent/keys/private_key.dart';

import '../../test/ssh_agent/crypto/test_key_loader.dart';

Future<void> main(List<String> args) async {
  final samples = args.isEmpty ? 20 : int.parse(args.first);
  final mode = const bool.fromEnvironment('dart.vm.product') ? 'AOT (compiled exe)' : 'JIT (dart run)';
  stdout.writeln(
    'mode: $mode, dart ${Platform.version.split(' ').first}, $samples signs per key, median of timed runs',
  );

  final native = _openNative();
  final cases = <({String name, String file, int flags})>[
    (name: 'ed25519', file: 'openssh/ed25519-256_plain', flags: 0),
    (name: 'ecdsa-p256', file: 'openssh/ecdsa-256_plain', flags: 0),
    (name: 'ecdsa-p521', file: 'openssh/ecdsa-521_plain', flags: 0),
    (name: 'rsa-2048 (rsa-sha2-256)', file: 'openssh/rsa-2048_plain', flags: sshSignFlagRsaSha256),
    (name: 'rsa-4096 (rsa-sha2-256)', file: 'openssh/rsa-4096_plain', flags: sshSignFlagRsaSha256),
    (name: 'rsa-4096 (ssh-rsa, SHA-1)', file: 'openssh/rsa-4096_plain', flags: 0),
  ];

  stdout.writeln(
    '${'case'.padRight(30)}${'dart median'.padLeft(14)}${'native median'.padLeft(16)}   native min to max',
  );
  final data = Uint8List.fromList(List<int>.generate(64, (i) => i));
  for (final c in cases) {
    final key = loadPlainOpensshKeyFile('$vectorsDirectory/${c.file}');
    final dart = DartSshSigner();
    final dartMicros = await _time(dart, key, data, c.flags, samples);
    dart.releaseAll();

    String nativeColumn = 'not built';
    if (native != null) {
      final nativeMicros = await _time(native, key, data, c.flags, samples);
      native.releaseAll();
      nativeColumn =
          '${_ms(_median(nativeMicros)).padLeft(10)} ms   ${_ms(nativeMicros.first)} to ${_ms(nativeMicros.last)} ms';
    }
    key.wipe();
    stdout.writeln(
      '${c.name.padRight(30)}${'${_ms(_median(dartMicros))} ms'.padLeft(14)}'
      '${nativeColumn.padLeft(native == null ? 14 : 0)}',
    );
  }
}

NativeSshSigner? _openNative() {
  final path = Platform.environment['KV_SSH_CRYPTO_LIB'] ?? _builtLibraryPath();
  if (path == null || !File(path).existsSync()) return null;
  try {
    return NativeSshSigner.open(libraryPath: path);
  } on Object catch (e) {
    stdout.writeln('native signer not used: $e');
    return null;
  }
}

String? _builtLibraryPath() {
  final name = Platform.isWindows
      ? 'kv_ssh_crypto.dll'
      : Platform.isMacOS
      ? 'libkv_ssh_crypto.dylib'
      : 'libkv_ssh_crypto.so';
  final path = 'native/kv_ssh_crypto/target/release/$name';
  return File(path).existsSync() ? path : null;
}

/// Loads [key] into [signer], warms up, and returns the sorted timings of [samples] signs in microseconds.
Future<List<int>> _time(SshSigner signer, SshPrivateKey key, Uint8List data, int flags, int samples) async {
  final handle = await signer.load(key);
  for (var i = 0; i < 2; i++) {
    await signer.sign(handle, data, flags: flags);
  }
  final micros = <int>[];
  for (var i = 0; i < samples; i++) {
    final watch = Stopwatch()..start();
    await signer.sign(handle, data, flags: flags);
    watch.stop();
    micros.add(watch.elapsedMicroseconds);
  }
  micros.sort();
  return micros;
}

int _median(List<int> sorted) {
  final n = sorted.length;
  return n.isOdd ? sorted[n ~/ 2] : (sorted[n ~/ 2 - 1] + sorted[n ~/ 2]) ~/ 2;
}

String _ms(int micros) => (micros / 1000).toStringAsFixed(2);
