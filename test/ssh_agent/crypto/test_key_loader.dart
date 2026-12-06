import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:keevault/ssh_agent/keys/key_type.dart';
import 'package:keevault/ssh_agent/keys/private_key.dart';
import 'package:keevault/ssh_agent/keys/public_key.dart';
import 'package:keevault/ssh_agent/protocol/ssh_wire.dart';

/// Test-only loader for UNENCRYPTED openssh-key-v1 private keys (cipher `none`), so the crypto tests do not depend on
/// stage 1D's parser. Format: PROTOCOL.key. Anything else throws [FormatException].
SshPrivateKey loadPlainOpensshKeyFile(String path) => loadPlainOpensshKey(File(path).readAsStringSync());

SshPrivateKey loadPlainOpensshKey(String pem) {
  const begin = '-----BEGIN OPENSSH PRIVATE KEY-----';
  const end = '-----END OPENSSH PRIVATE KEY-----';
  final lines = pem.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
  if (lines.first != begin || lines.last != end) throw const FormatException('not an openssh private key');
  final blob = base64.decode(lines.sublist(1, lines.length - 1).join());
  final magic = utf8.encode('openssh-key-v1\u0000');
  if (blob.length < magic.length || !_startsWith(blob, magic)) throw const FormatException('bad magic');

  final outer = SshReader(Uint8List.fromList(blob.sublist(magic.length)));
  final cipher = outer.readStringUtf8();
  final kdf = outer.readStringUtf8();
  outer.readString(); // kdfoptions
  if (cipher != 'none' || kdf != 'none') throw const FormatException('test loader handles unencrypted keys only');
  if (outer.readUint32() != 1) throw const FormatException('expected one key');
  outer.readString(); // public key blob
  final section = SshReader(outer.readString());
  outer.expectEnd();

  // The two check integers must match; an unencrypted key has no other integrity check.
  if (section.readUint32() != section.readUint32()) throw const FormatException('check integers differ');
  final keyType = SshKeyType.fromWireName(section.readStringUtf8());
  final SshPrivateKey key;
  switch (keyType) {
    case SshKeyType.ed25519:
      final publicKey = section.readString();
      final secret = section.readString(); // seed || public key
      if (secret.length != 64) throw const FormatException('ed25519 secret is not 64 bytes');
      key = SshEd25519PrivateKey(
        seed: Uint8List.fromList(secret.sublist(0, 32)),
        publicKey: Uint8List.fromList(publicKey),
        comment: _comment(section),
      );
    case SshKeyType.ecdsaP256:
    case SshKeyType.ecdsaP384:
    case SshKeyType.ecdsaP521:
      final curve = SshEcdsaCurve.forKeyType(keyType!);
      section.readStringUtf8(); // curve name
      final point = section.readString();
      final d = section.readMpint(unsigned: true);
      key = SshEcdsaPrivateKey(curve: curve, d: d, publicPoint: Uint8List.fromList(point), comment: _comment(section));
    case SshKeyType.rsa:
      final n = section.readMpint(unsigned: true);
      final e = section.readMpint(unsigned: true);
      final d = section.readMpint(unsigned: true);
      final iqmp = section.readMpint(unsigned: true);
      final p = section.readMpint(unsigned: true);
      final q = section.readMpint(unsigned: true);
      key = SshRsaPrivateKey(n: n, e: e, d: d, p: p, q: q, iqmp: iqmp, comment: _comment(section));
    default:
      throw FormatException('unsupported key type in test loader: $keyType');
  }
  return key;
}

String _comment(SshReader section) {
  final comment = section.readStringUtf8();
  // Padding is 1, 2, 3, ... up to the block size. Only check that what is left is that sequence.
  var expected = 1;
  while (!section.isAtEnd) {
    if (section.readByte() != expected) throw const FormatException('bad padding');
    expected++;
  }
  return comment;
}

bool _startsWith(Uint8List data, List<int> prefix) {
  for (var i = 0; i < prefix.length; i++) {
    if (data[i] != prefix[i]) return false;
  }
  return true;
}

/// Path of the plain key for a `.pub` file in the vectors: `openssh/rsa-2048_plain-cert.pub` and
/// `openssh/rsa-2048_plain.pub` both map to `openssh/rsa-2048_plain`.
String plainKeyPathFor(String publicKeyFile) => publicKeyFile.replaceAll(RegExp(r'(-cert)?\.pub$'), '');

/// Directory of the generated vectors (run from the package root, as `flutter test` does).
const String vectorsDirectory = 'test/ssh_agent/vectors';

/// The `signatures` list of `signatures.json`.
List<Map<String, dynamic>> loadAgentSignatureVectors() {
  final json = jsonDecode(File('$vectorsDirectory/signatures.json').readAsStringSync()) as Map<String, dynamic>;
  return (json['signatures'] as List).cast<Map<String, dynamic>>();
}

/// The `sshsig` list of `manifest.json`.
List<Map<String, dynamic>> loadSshSigVectors() {
  final json = jsonDecode(File('$vectorsDirectory/manifest.json').readAsStringSync()) as Map<String, dynamic>;
  return (json['sshsig'] as List).cast<Map<String, dynamic>>();
}

/// Decodes a lowercase hex string from a vector file.
Uint8List hexBytes(String hex) {
  final out = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(hex.substring(2 * i, 2 * i + 2), radix: 16);
  }
  return out;
}

/// The public key blob of an `.pub` file (a plain key or a certificate line).
Uint8List publicKeyBlobOfFile(String path) {
  final line = File('$vectorsDirectory/$path').readAsStringSync().trim();
  return SshPublicKey.parseAuthorizedKeysLine(line).blob;
}
