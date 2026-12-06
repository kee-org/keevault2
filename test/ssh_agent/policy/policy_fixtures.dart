// Shared helpers for the policy tests: real host keys loaded from the unencrypted vectors and signed through
// DartSshSigner, so session-bind verification runs for real, plus builders for SIGN_REQUEST payloads.
import 'dart:math';
import 'dart:typed_data';

import 'package:keevault/ssh_agent/crypto/dart_ssh_signer.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signer.dart';
import 'package:keevault/ssh_agent/keys/private_key.dart';
import 'package:keevault/ssh_agent/policy/session_bind.dart';
import 'package:keevault/ssh_agent/protocol/extensions.dart';
import 'package:keevault/ssh_agent/protocol/ssh_wire.dart';

import '../crypto/test_key_loader.dart';

const String ed25519Vector = 'openssh/ed25519-256_plain';
const String ecdsaVector = 'openssh/ecdsa-256_plain';
const String rsaVector = 'openssh/rsa-2048_plain';

/// A loaded vector key with its public blob, fingerprint and signer handle.
final class TestKey {
  TestKey._(this.path, this.key, this.handle);

  final String path;
  final SshPrivateKey key;
  final SshKeyHandle handle;

  Uint8List get blob => key.publicKey.blob;
  String get fingerprint => key.publicKey.fingerprintSha256();
  bool get isRsa => key.type.isRsa;

  /// The userauth algorithm name for this key (`rsa-sha2-512` for RSA, which OpenSSH clients use).
  String get userAuthAlgorithm => switch (key.type.wireName) {
    'ssh-rsa' => 'rsa-sha2-512',
    final name => name,
  };
}

/// Loads each vector once per test file and signs with one shared [DartSshSigner].
final class PolicyKeys {
  PolicyKeys() : signer = DartSshSigner(random: Random(7));

  final DartSshSigner signer;
  final Map<String, TestKey> _loaded = {};

  Future<TestKey> load(String vector) async {
    final existing = _loaded[vector];
    if (existing != null) return existing;
    final key = loadPlainOpensshKeyFile('$vectorsDirectory/$vector');
    final handle = await signer.load(key);
    return _loaded[vector] = TestKey._(vector, key, handle);
  }

  /// Signs [data] with [host]'s key the way an OpenSSH server does (RSA with rsa-sha2-512).
  Future<Uint8List> sign(TestKey host, Uint8List data) =>
      signer.sign(host.handle, data, flags: host.isRsa ? sshSignFlagRsaSha512 : 0);

  void wipe() {
    for (final key in _loaded.values) {
      key.key.wipe();
    }
    _loaded.clear();
    signer.releaseAll();
  }
}

/// A deterministic 32-byte session identifier. Different [seed] values give different ids.
Uint8List sessionIdFor(int seed) => Uint8List.fromList(List.generate(32, (i) => (seed * 31 + i * 7) & 0xff));

/// A session-bind message from [host] over [sessionId], signed as an OpenSSH server signs its exchange hash.
Future<SessionBindMessage> signedBind(
  PolicyKeys keys,
  TestKey host,
  Uint8List sessionId, {
  bool isForwarding = false,
}) async {
  final signature = await keys.sign(host, sessionId);
  return SessionBindMessage(hostKey: host.blob, sessionId: sessionId, signature: signature, isForwarding: isForwarding);
}

/// The data of a `publickey` userauth SIGN_REQUEST (`hostKey` null) or a `publickey-hostbound-v00@openssh.com` one.
Uint8List userAuthData({
  required Uint8List sessionId,
  required String user,
  required Uint8List keyBlob,
  required String algorithm,
  Uint8List? hostKey,
  String method = 'publickey',
  String service = 'ssh-connection',
  bool sigFollows = true,
  int messageType = 50,
}) {
  final writer = SshWriter()
    ..writeString(sessionId)
    ..writeByte(messageType)
    ..writeStringUtf8(user)
    ..writeStringUtf8(service)
    ..writeStringUtf8(hostKey == null ? method : 'publickey-hostbound-v00@openssh.com')
    ..writeBool(sigFollows)
    ..writeStringUtf8(algorithm)
    ..writeString(keyBlob);
  if (hostKey != null) writer.writeString(hostKey);
  return writer.toBytes();
}

/// The signed data of an SSHSIG message for [namespace] (PROTOCOL.sshsig layout, with a dummy hash).
Uint8List sshSigData({String namespace = 'git', String hashAlgorithm = 'sha512'}) {
  final writer = SshWriter()
    ..writeRaw('SSHSIG'.codeUnits)
    ..writeStringUtf8(namespace)
    ..writeString(const <int>[])
    ..writeStringUtf8(hashAlgorithm)
    ..writeString(List<int>.filled(64, 7));
  return writer.toBytes();
}

/// A connection whose bindings are [hops] in order: each entry is a host key and whether that bind is forwarding.
/// Every hop gets its own session id, so hops are distinct.
Future<ConnectionBindings> bindingsFor(
  PolicyKeys keys,
  List<(TestKey host, bool forwarding)> hops, {
  int seedBase = 1,
}) async {
  final bindings = ConnectionBindings();
  for (var i = 0; i < hops.length; i++) {
    final message = await signedBind(keys, hops[i].$1, sessionIdFor(seedBase + i), isForwarding: hops[i].$2);
    final result = await bindings.addSessionBind(message);
    if (result is! SessionBindAccepted) {
      throw StateError('test bind was refused: ${(result as SessionBindRejected).reason}');
    }
  }
  return bindings;
}
