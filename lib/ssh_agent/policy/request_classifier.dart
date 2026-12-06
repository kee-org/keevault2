// Classifies the data of a SIGN_REQUEST before any prompt is shown, so that the approval layer knows what is being
// signed. Follows OpenSSH's ssh-agent.c: parse_userauth_request (SSH user authentication, with or without the host
// key of publickey-hostbound-v00@openssh.com) and parse_sshsig_request (SSHSIG, PROTOCOL.sshsig). Anything else is
// "other", the confused-deputy channel that is denied by default.
//
// Pure Dart, web-safe, and nothing here is logged: the payload holds session ids and user names only as values for the
// policy to compare.
import 'dart:typed_data';

import 'package:keevault/ssh_agent/crypto/bytes.dart';
import 'package:keevault/ssh_agent/keys/key_type.dart';
import 'package:keevault/ssh_agent/keys/public_key.dart';
import 'package:keevault/ssh_agent/protocol/ssh_wire.dart';

/// SSH2_MSG_USERAUTH_REQUEST (RFC 4252).
const int sshMsgUserAuthRequest = 50;

/// The method name for plain public key authentication.
const String sshUserAuthMethodPublicKey = 'publickey';

/// The method name for public key authentication bound to the server host key (OpenSSH 9.5 and later).
const String sshUserAuthMethodHostBound = 'publickey-hostbound-v00@openssh.com';

/// The service name a userauth request must name.
const String sshUserAuthService = 'ssh-connection';

/// The magic that starts every SSHSIG signed message (PROTOCOL.sshsig).
const String sshSigMagic = 'SSHSIG';

/// What a SIGN_REQUEST asks the agent to sign.
sealed class SshSignPayload {
  const SshSignPayload();
}

/// An SSH user authentication request (`publickey` or `publickey-hostbound-v00@openssh.com`) for the key being signed.
final class UserAuthPayload extends SshSignPayload {
  const UserAuthPayload({
    required this.sessionId,
    required this.user,
    required this.method,
    required this.algorithm,
    required this.keyBlob,
    this.hostKey,
  });

  /// The session identifier the request is bound to (the exchange hash the client saw).
  final Uint8List sessionId;

  /// The user name the client wants to log in as.
  final String user;

  /// [sshUserAuthMethodPublicKey] or [sshUserAuthMethodHostBound].
  final String method;

  /// The signature algorithm name, for example `ssh-ed25519` or `rsa-sha2-512`.
  final String algorithm;

  /// The public key blob. Always equal to the key being signed.
  final Uint8List keyBlob;

  /// The server host key of a hostbound request, or null for plain `publickey`.
  final Uint8List? hostKey;
}

/// An SSHSIG message (`ssh-keygen -Y sign`, git signing, and similar).
final class SshSigPayload extends SshSignPayload {
  const SshSigPayload({required this.namespace, required this.hashAlgorithm});

  /// The application namespace (for example `git` or `file`). Shown to the user, not checked against a list.
  final String namespace;

  /// The hash algorithm name in the message (`sha256` or `sha512` for the SSHSIG tools).
  final String hashAlgorithm;
}

/// Anything that is neither a userauth request nor an SSHSIG message.
final class OtherPayload extends SshSignPayload {
  const OtherPayload();
}

/// Classifies [data] for the key with public blob [keyBlob].
///
/// A userauth request counts only when its key blob equals [keyBlob], its algorithm belongs to the same key type, its
/// service is `ssh-connection`, its signature-follows flag is TRUE, and nothing follows the last field. Anything that
/// fails to parse is [OtherPayload]; this never throws.
SshSignPayload classifySignPayload(Uint8List data, {required Uint8List keyBlob}) {
  final userAuth = _parseUserAuth(data, keyBlob);
  if (userAuth != null) return userAuth;
  final sshSig = _parseSshSig(data);
  if (sshSig != null) return sshSig;
  return const OtherPayload();
}

UserAuthPayload? _parseUserAuth(Uint8List data, Uint8List keyBlob) {
  try {
    final reader = SshReader(data);
    final sessionId = Uint8List.fromList(reader.readString());
    if (sessionId.isEmpty) return null;
    if (reader.readByte() != sshMsgUserAuthRequest) return null;
    final user = reader.readStringUtf8();
    if (reader.readStringUtf8() != sshUserAuthService) return null;
    final method = reader.readStringUtf8();
    if (method != sshUserAuthMethodPublicKey && method != sshUserAuthMethodHostBound) return null;
    if (!reader.readBool()) return null;
    final algorithm = reader.readStringUtf8();
    final embeddedKey = Uint8List.fromList(reader.readString());
    if (!bytesEqual(embeddedKey, keyBlob)) return null;
    if (!_algorithmMatchesKey(algorithm, keyBlob)) return null;
    Uint8List? hostKey;
    if (method == sshUserAuthMethodHostBound) {
      hostKey = Uint8List.fromList(reader.readString());
      // The host key must be a key this code can parse, as OpenSSH's sshkey_froms does.
      SshPublicKey.parseBlob(hostKey);
    }
    reader.expectEnd();
    return UserAuthPayload(
      sessionId: sessionId,
      user: user,
      method: method,
      algorithm: algorithm,
      keyBlob: Uint8List.fromList(keyBlob),
      hostKey: hostKey,
    );
  } catch (_) {
    return null;
  }
}

SshSigPayload? _parseSshSig(Uint8List data) {
  try {
    final reader = SshReader(data);
    if (String.fromCharCodes(reader.readBytes(sshSigMagic.length)) != sshSigMagic) return null;
    final namespace = reader.readStringUtf8();
    reader.readString(); // reserved, must be present but its value is not checked (OpenSSH does not either)
    final hashAlgorithm = reader.readStringUtf8();
    reader.readString(); // H(message)
    reader.expectEnd();
    return SshSigPayload(namespace: namespace, hashAlgorithm: hashAlgorithm);
  } catch (_) {
    return null;
  }
}

/// Whether [algorithm] names the key type of [keyBlob]. RSA accepts `ssh-rsa`, `rsa-sha2-256` and `rsa-sha2-512`, as
/// OpenSSH's sshkey_type_from_name does. Certificate names map to the certificate type of the blob.
bool _algorithmMatchesKey(String algorithm, Uint8List keyBlob) {
  final SshKeyType? named = switch (algorithm) {
    'rsa-sha2-256' || 'rsa-sha2-512' => SshKeyType.rsa,
    _ => SshKeyType.fromWireName(algorithm),
  };
  if (named == null || !named.supported) return false;
  final blobType = SshPublicKey.parseBlob(keyBlob).type;
  return named == blobType;
}
