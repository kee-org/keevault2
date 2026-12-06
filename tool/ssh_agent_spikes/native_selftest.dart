// Stage 4D check (not part of the app): loads a built libkv_ssh_crypto and runs the same known-answer self-test that
// createSshSigner runs at startup (lib/ssh_agent/crypto/ssh_signer_self_test.dart).
//
//   fvm dart run tool/ssh_agent_spikes/native_selftest.dart [path to libkv_ssh_crypto.so/.dylib/.dll]
//
// Without an argument the path is KV_SSH_CRYPTO_LIB, or native/kv_ssh_crypto/target/release/libkv_ssh_crypto.so.
// Point it at the bundle to check what the app will load, e.g. build/linux/x64/debug/bundle/lib/libkv_ssh_crypto.so.
// Prints the library version, the self-test result and timings. No key material is printed.

import 'dart:io';

import 'package:keevault/ssh_agent/crypto/native_ssh_signer.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signer_self_test.dart';

Future<void> main(List<String> args) async {
  final path = args.isNotEmpty
      ? args.first
      : (Platform.environment['KV_SSH_CRYPTO_LIB'] ?? 'native/kv_ssh_crypto/target/release/libkv_ssh_crypto.so');
  final total = Stopwatch()..start();
  final NativeSshSigner native;
  try {
    native = NativeSshSigner.open(libraryPath: path);
  } on Object catch (e) {
    stdout.writeln('FAIL: could not open $path: $e');
    exitCode = 1;
    return;
  }
  stdout.writeln('loaded ${native.version} from $path');
  final selfTest = Stopwatch()..start();
  try {
    await runSshSignerSelfTest(native);
    stdout.writeln('PASS: self-test (${selfTest.elapsedMilliseconds} ms)');
  } on Object catch (e) {
    stdout.writeln('FAIL: self-test: $e');
    exitCode = 1;
  } finally {
    native.releaseAll();
  }
  stdout.writeln('total ${total.elapsedMilliseconds} ms');
}
