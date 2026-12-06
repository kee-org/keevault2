import 'dart:typed_data';

import 'package:keevault/ssh_agent/keys/private_key.dart';

/// SIGN_REQUEST flag: use `rsa-sha2-256` for an RSA key (draft-miller-ssh-agent section 4.5, `SSH_AGENT_RSA_SHA2_256`).
const int sshSignFlagRsaSha256 = 0x02;

/// SIGN_REQUEST flag: use `rsa-sha2-512` for an RSA key (`SSH_AGENT_RSA_SHA2_512`).
const int sshSignFlagRsaSha512 = 0x04;

/// Every flag bit the signer understands. Any other bit is rejected with [SshSignFlagsException].
const int sshSignKnownFlags = sshSignFlagRsaSha256 | sshSignFlagRsaSha512;

/// Opaque reference to a key loaded into an [SshSigner]. Only the signer that issued it can resolve it, and it stops
/// working after [SshSigner.release] or [SshSigner.releaseAll].
final class SshKeyHandle {
  const SshKeyHandle(this.id);

  /// The signer's internal number. Callers must not interpret it.
  final int id;

  @override
  bool operator ==(Object other) => other is SshKeyHandle && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'SshKeyHandle(#$id)';
}

/// Private-key arithmetic behind the agent. The session decides whether to sign; the signer only computes.
///
/// [load] copies what it needs from [SshPrivateKey] and checks the key before it returns a handle. [sign] returns an
/// SSH signature blob (`string algorithm name, string signature bytes`), not the raw signature.
abstract interface class SshSigner {
  /// Loads [key] and returns a handle. Throws [SshSignException] when the key is wiped, inconsistent or unusable.
  Future<SshKeyHandle> load(SshPrivateKey key);

  /// Signs [data] with the key behind [handle]. [flags] are the SIGN_REQUEST flags; only the RSA hash bits are used.
  ///
  /// Throws [SshSignFlagsException] for an unknown flag bit (checked before the handle is looked up), and
  /// [SshSignException] for an unknown or released handle or a failed self-check.
  Future<Uint8List> sign(SshKeyHandle handle, Uint8List data, {int flags = 0});

  /// Forgets the key behind [handle] and wipes what the signer owns of it. Unknown handles are ignored.
  void release(SshKeyHandle handle);

  /// Releases every loaded key.
  void releaseAll();
}

/// A SIGN_REQUEST carried a flag bit this implementation does not know. The message names the value, not the data.
class SshSignFlagsException implements Exception {
  const SshSignFlagsException(this.flags);

  final int flags;

  @override
  String toString() => 'SshSignFlagsException: unsupported sign flags 0x${flags.toRadixString(16)}';
}

/// A signing operation could not be done: an unknown or released handle, a key that is wiped or does not match its
/// public key, or a signature that failed the self-check. The message never contains key material.
class SshSignException implements Exception {
  const SshSignException(this.message);

  final String message;

  @override
  String toString() => 'SshSignException: $message';
}

/// Throws [SshSignFlagsException] when [flags] has a bit outside [sshSignKnownFlags].
void checkSshSignFlags(int flags) {
  if (flags < 0 || flags > 0xFFFFFFFF || (flags & ~sshSignKnownFlags) != 0) {
    throw SshSignFlagsException(flags);
  }
}
