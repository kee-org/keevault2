// Stage 4D: chooses the signer for the SSH agent and checks the native one before it is used.
//
// createSshSigner tries NativeSshSigner (native/kv_ssh_crypto through dart:ffi). It loads the library, then runs
// runSshSignerSelfTest: the same fixed data is signed with fixed test keys by both signers, and the native result must
// equal the Dart result byte for byte (Ed25519 and RSA, which are deterministic), or verify (ECDSA, verified with
// verifySshSignature). Any failure releases the native keys and falls back to DartSshSigner, with one log line that
// names the stage and the reason and never holds key material. On web there is no native library, so DartSshSigner
// is returned.

import 'package:keevault/logging/logger.dart';
import 'package:keevault/ssh_agent/crypto/dart_ssh_signer.dart';
import 'package:keevault/ssh_agent/crypto/native_ssh_signer.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signer.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signer_self_test.dart';

/// Creates the signer the SSH agent should use. [log] receives the one-line fallback message (defaults to the app log).
/// [libraryPath] overrides the library search (tests); the environment variable KV_SSH_CRYPTO_LIB is honoured otherwise.
Future<SshSigner> createSshSigner({void Function(String)? log, String? libraryPath}) async {
  void say(String message) => log != null ? log(message) : l.w(message);

  if (!NativeSshSigner.supported) return DartSshSigner();

  final NativeSshSigner native;
  try {
    native = NativeSshSigner.open(libraryPath: libraryPath);
  } on Object catch (e) {
    say('SSH agent: native signer unavailable (${_reason(e)}); using the Dart signer.');
    return DartSshSigner();
  }

  try {
    await runSshSignerSelfTest(native);
  } on Object catch (e) {
    native.releaseAll();
    say('SSH agent: native signer failed its self-test (${_reason(e)}); using the Dart signer.');
    return DartSshSigner();
  }
  l.d('SSH agent: native signer ${native.version} passed its self-test');
  return native;
}

String _reason(Object e) => switch (e) {
  NativeSshLoadException(:final message) => message,
  SshSelfTestFailure(:final message) => message,
  _ => e.runtimeType.toString(),
};
