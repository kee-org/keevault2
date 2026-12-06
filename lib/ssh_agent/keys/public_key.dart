import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:keevault/ssh_agent/keys/key_type.dart';
import 'package:keevault/ssh_agent/protocol/ssh_wire.dart';
import 'package:pointycastle/ecc/ecc_fp.dart' as pc_fp;
import 'package:pointycastle/export.dart' as pc;

/// Largest RSA modulus accepted, in bits (OpenSSH's own limit).
const int sshRsaMaxModulusBits = 16384;

/// Smallest RSA modulus accepted by default. Callers that sign pass a larger [minimumRsaBits] (2048) to parseBlob.
const int sshRsaMinModulusBits = 1024;

/// Largest certificate `valid before` / `valid after` value: all ones means "no limit".
final BigInt _maxUint64 = (BigInt.one << 64) - BigInt.one;

/// The NIST curves the agent supports, with the names used on the wire and in PointyCastle.
enum SshEcdsaCurve {
  nistp256('nistp256', 'secp256r1', SshKeyType.ecdsaP256, 32),
  nistp384('nistp384', 'secp384r1', SshKeyType.ecdsaP384, 48),
  nistp521('nistp521', 'secp521r1', SshKeyType.ecdsaP521, 66);

  const SshEcdsaCurve(this.curveName, this.domainName, this.keyType, this.coordinateBytes);

  /// The curve identifier inside an ecdsa key blob (RFC 5656 section 3.1).
  final String curveName;

  /// The PointyCastle domain name (`ECDomainParameters(domainName)`).
  final String domainName;

  final SshKeyType keyType;

  /// Length of one affine coordinate in bytes.
  final int coordinateBytes;

  /// The curve for a plain ecdsa key type.
  static SshEcdsaCurve forKeyType(SshKeyType type) {
    for (final curve in SshEcdsaCurve.values) {
      if (curve.keyType == type) return curve;
    }
    throw ArgumentError.value(type, 'type', 'not an ecdsa key type');
  }
}

/// A public key or OpenSSH certificate, as stored in `.pub` files, `authorized_keys` lines and agent identities.
///
/// [blob] is the exact wire encoding; for a certificate it is the whole certificate blob, which is what the agent
/// returns in IDENTITIES_ANSWER. [plainKey] is the key that the blob certifies (for a plain key, this key itself);
/// fingerprints are taken over that key, as `ssh-keygen -lf` does.
sealed class SshPublicKey {
  SshPublicKey._(this.blob, this.comment);

  /// The exact wire bytes.
  final Uint8List blob;

  /// The comment from an authorized_keys or `.pub` line. Empty when there is none.
  final String comment;

  /// The key type, including the certificate form for a certificate.
  SshKeyType get type;

  /// The plain key this blob carries (itself for a plain key).
  SshPlainPublicKey get plainKey;

  /// `SHA256:` followed by the base64 SHA-256 of the plain key blob, without padding.
  String fingerprintSha256() {
    final digest = sha256.convert(plainKey.blob).bytes;
    return 'SHA256:${base64.encode(digest).replaceAll('=', '')}';
  }

  /// One authorized_keys style line: `<type> <base64 blob>[ <comment>]`.
  String authorizedKeysLine() {
    final line = '${type.wireName} ${base64.encode(blob)}';
    return comment.isEmpty ? line : '$line $comment';
  }

  /// Parses a public key blob. Throws [SshUnsupportedKeyTypeException] for a recognised but unsupported type and
  /// [SshWireException] for anything malformed.
  static SshPublicKey parseBlob(Uint8List blob, {String comment = '', int minimumRsaBits = sshRsaMinModulusBits}) {
    final copy = Uint8List.fromList(blob);
    final reader = SshReader(copy);
    final name = reader.readStringUtf8();
    final type = _keyTypeForName(name);
    if (!type.supported) throw SshUnsupportedKeyTypeException(name);
    final plainType = type.plainType!;
    if (!type.certificate) {
      final plain = _readPlainFields(reader, plainType, copy, minimumRsaBits, comment);
      reader.expectEnd();
      return plain;
    }
    return _readCertificate(reader, type, plainType, copy, minimumRsaBits, comment);
  }

  /// Parses one authorized_keys style line (`<type> <base64>[ <comment>]`). The type in the line must match the
  /// type inside the blob. A line with the leading `.pub` format is the same thing.
  static SshPublicKey parseAuthorizedKeysLine(String line, {int minimumRsaBits = sshRsaMinModulusBits}) {
    final match = RegExp(r'^\s*(\S+)\s+(\S+)(?:\s+(.*?))?\s*$').firstMatch(line);
    if (match == null) throw const SshWireException('malformed public key line');
    final lineType = match.group(1)!;
    final known = SshKeyType.fromWireName(lineType);
    if (known != null && !known.supported) throw SshUnsupportedKeyTypeException(lineType);
    final Uint8List blob;
    try {
      blob = base64.decode(match.group(2)!);
    } on FormatException {
      throw const SshWireException('public key is not valid base64');
    }
    final key = parseBlob(blob, comment: match.group(3) ?? '', minimumRsaBits: minimumRsaBits);
    if (key.type.wireName != lineType) {
      throw const SshWireException('key type on the line does not match the key blob');
    }
    return key;
  }
}

SshKeyType _keyTypeForName(String name) {
  final type = SshKeyType.fromWireName(name);
  if (type == null) throw const SshWireException('unknown key type');
  return type;
}

/// A plain (non-certificate) public key: Ed25519, ECDSA on a NIST curve, or RSA.
final class SshPlainPublicKey extends SshPublicKey {
  SshPlainPublicKey._(
    this._type,
    Uint8List blob,
    String comment, {
    this.ed25519Key,
    this.curve,
    this.ecdsaX,
    this.ecdsaY,
    this.rsaExponent,
    this.rsaModulus,
  }) : super._(blob, comment);

  final SshKeyType _type;

  /// The 32-byte Ed25519 public key, for [SshKeyType.ed25519].
  final Uint8List? ed25519Key;

  /// The curve, for the ECDSA types.
  final SshEcdsaCurve? curve;

  /// Affine coordinates of Q, for the ECDSA types (both in [0, p)).
  final BigInt? ecdsaX;
  final BigInt? ecdsaY;

  /// Public exponent and modulus, for `ssh-rsa`.
  final BigInt? rsaExponent;
  final BigInt? rsaModulus;

  @override
  SshKeyType get type => _type;

  @override
  SshPlainPublicKey get plainKey => this;

  /// Bit length of the RSA modulus; null for other types.
  int? get rsaModulusBits => rsaModulus?.bitLength;

  /// Builds an Ed25519 public key from its 32 raw bytes.
  factory SshPlainPublicKey.ed25519(Uint8List key, {String comment = ''}) {
    final writer = SshWriter()
      ..writeStringUtf8(SshKeyType.ed25519.wireName)
      ..writeString(key);
    return SshPublicKey.parseBlob(writer.toBytes(), comment: comment) as SshPlainPublicKey;
  }

  /// Builds an ECDSA public key from the uncompressed point `0x04 || X || Y`.
  factory SshPlainPublicKey.ecdsa(SshEcdsaCurve curve, Uint8List point, {String comment = ''}) {
    final writer = SshWriter()
      ..writeStringUtf8(curve.keyType.wireName)
      ..writeStringUtf8(curve.curveName)
      ..writeString(point);
    return SshPublicKey.parseBlob(writer.toBytes(), comment: comment) as SshPlainPublicKey;
  }

  /// Builds an RSA public key. [minimumBits] is the smallest modulus accepted.
  factory SshPlainPublicKey.rsa(
    BigInt exponent,
    BigInt modulus, {
    String comment = '',
    int minimumBits = sshRsaMinModulusBits,
  }) {
    final writer = SshWriter()
      ..writeStringUtf8(SshKeyType.rsa.wireName)
      ..writeMpint(exponent)
      ..writeMpint(modulus);
    return SshPublicKey.parseBlob(writer.toBytes(), comment: comment, minimumRsaBits: minimumBits) as SshPlainPublicKey;
  }
}

/// An OpenSSH certificate (`*-cert-v01@openssh.com`). The fields follow PROTOCOL.certkeys.
final class SshCertificate extends SshPublicKey {
  SshCertificate._({
    required Uint8List blob,
    required String comment,
    required this.plainKey,
    required this.nonce,
    required this.serial,
    required this.certificateKind,
    required this.keyId,
    required this.validPrincipals,
    required this.validAfter,
    required this.validBefore,
    required this.criticalOptions,
    required this.extensions,
    required this.signatureKeyBlob,
    required this.signature,
    required this.signedData,
    required this.type,
  }) : super._(blob, comment);

  @override
  final SshKeyType type;

  @override
  final SshPlainPublicKey plainKey;

  /// Random nonce chosen by the CA.
  final Uint8List nonce;

  final BigInt serial;

  /// 1 for a user certificate, 2 for a host certificate.
  final int certificateKind;

  final String keyId;

  final List<String> validPrincipals;

  /// Seconds since the epoch; 0 means no lower bound.
  final BigInt validAfter;

  /// Seconds since the epoch; 2^64 - 1 means no upper bound.
  final BigInt validBefore;

  /// Critical options and extensions as name to raw data (the data is the inner SSH string, as stored).
  final Map<String, Uint8List> criticalOptions;
  final Map<String, Uint8List> extensions;

  /// The CA public key blob that signed this certificate. Parse it with [signatureKey].
  final Uint8List signatureKeyBlob;

  /// The CA signature over [signedData].
  final Uint8List signature;

  /// The certificate bytes that the signature covers (everything before the signature field).
  final Uint8List signedData;

  bool get isUser => certificateKind == 1;

  bool get isHost => certificateKind == 2;

  /// The CA key, parsed. Throws like [SshPublicKey.parseBlob] (a CA of an unsupported type throws
  /// [SshUnsupportedKeyTypeException]).
  SshPublicKey get signatureKey => SshPublicKey.parseBlob(signatureKeyBlob);

  /// Whether [time] falls inside the validity window. Does not check the CA signature.
  bool isValidAt(DateTime time) {
    final seconds = BigInt.from(time.millisecondsSinceEpoch ~/ 1000);
    if (validAfter != BigInt.zero && seconds < validAfter) return false;
    if (validBefore != _maxUint64 && seconds > validBefore) return false;
    return true;
  }
}

/// Reads the public-key fields of [plainType] from [reader] and returns the key. [source] is the buffer the reader
/// was built on, so the plain key's blob can be copied exactly from the input.
SshPlainPublicKey _readPlainFields(
  SshReader reader,
  SshKeyType plainType,
  Uint8List source,
  int minimumRsaBits,
  String comment,
) {
  final start = reader.position;
  switch (plainType) {
    case SshKeyType.ed25519:
      final key = reader.readString();
      if (key.length != 32) throw const SshWireException('ed25519 public key is not 32 bytes');
      return _plain(source, start, reader.position, SshKeyType.ed25519, comment, ed25519Key: Uint8List.fromList(key));
    case SshKeyType.ecdsaP256:
    case SshKeyType.ecdsaP384:
    case SshKeyType.ecdsaP521:
      final curve = SshEcdsaCurve.forKeyType(plainType);
      final curveName = reader.readStringUtf8();
      if (curveName != curve.curveName) throw const SshWireException('ecdsa curve does not match the key type');
      final point = reader.readString();
      final coords = _checkEcPoint(curve, point);
      return _plain(
        source,
        start,
        reader.position,
        plainType,
        comment,
        curve: curve,
        ecdsaX: coords.$1,
        ecdsaY: coords.$2,
      );
    case SshKeyType.rsa:
      final exponent = reader.readMpint(unsigned: true);
      final modulus = reader.readMpint(unsigned: true);
      if (exponent.isEven || exponent < BigInt.from(3)) {
        throw const SshWireException('RSA public exponent must be odd and greater than 1');
      }
      final bits = modulus.bitLength;
      if (bits < minimumRsaBits) throw const SshWireException('RSA modulus is too small');
      if (bits > sshRsaMaxModulusBits) throw const SshWireException('RSA modulus is too large');
      if (exponent >= modulus) throw const SshWireException('RSA exponent is not smaller than the modulus');
      return _plain(
        source,
        start,
        reader.position,
        SshKeyType.rsa,
        comment,
        rsaExponent: exponent,
        rsaModulus: modulus,
      );
    default:
      throw SshUnsupportedKeyTypeException(plainType.wireName);
  }
}

/// Builds the plain key whose blob is the type string followed by the field bytes `source[start, end)`.
SshPlainPublicKey _plain(
  Uint8List source,
  int start,
  int end,
  SshKeyType type,
  String comment, {
  Uint8List? ed25519Key,
  SshEcdsaCurve? curve,
  BigInt? ecdsaX,
  BigInt? ecdsaY,
  BigInt? rsaExponent,
  BigInt? rsaModulus,
}) {
  // The blob is the type name followed by the field bytes. A certificate's embedded key has no type name of its own,
  // so it is rebuilt here from the type and the field bytes, which are a copy of the certificate's own bytes.
  final writer = SshWriter()
    ..writeStringUtf8(type.wireName)
    ..writeRaw(source.sublist(start, end));
  return SshPlainPublicKey._(
    type,
    writer.toBytes(),
    comment,
    ed25519Key: ed25519Key,
    curve: curve,
    ecdsaX: ecdsaX,
    ecdsaY: ecdsaY,
    rsaExponent: rsaExponent,
    rsaModulus: rsaModulus,
  );
}

/// Checks that [point] is an uncompressed point on [curve] with both coordinates in [0, p). Returns X and Y.
(BigInt, BigInt) _checkEcPoint(SshEcdsaCurve curve, Uint8List point) {
  final length = curve.coordinateBytes;
  if (point.length != 1 + 2 * length || point[0] != 0x04) {
    throw const SshWireException('ecdsa point is not an uncompressed point of the right length');
  }
  final x = bigIntFromBytes(point.sublist(1, 1 + length));
  final y = bigIntFromBytes(point.sublist(1 + length));
  final domain = pc.ECDomainParameters(curve.domainName);
  final ecCurve = domain.curve as pc_fp.ECCurve;
  final p = ecCurve.q!;
  if (x >= p || y >= p) throw const SshWireException('ecdsa coordinate is out of range');
  final a = ecCurve.a!.toBigInteger()!;
  final b = ecCurve.b!.toBigInteger()!;
  final lhs = (y * y) % p;
  final rhs = ((x * x % p) * x + a * x + b) % p;
  if (lhs != rhs) throw const SshWireException('ecdsa point is not on the curve');
  return (x, y);
}

/// Reads a certificate after its type string has been read. [plainType] is the type of the embedded key.
SshCertificate _readCertificate(
  SshReader reader,
  SshKeyType type,
  SshKeyType plainType,
  Uint8List blob,
  int minimumRsaBits,
  String comment,
) {
  final nonce = Uint8List.fromList(reader.readString());
  final plain = _readPlainFields(reader, plainType, blob, minimumRsaBits, '');
  final serial = reader.readUint64();
  final kind = reader.readUint32();
  if (kind != 1 && kind != 2) throw const SshWireException('certificate type is neither user nor host');
  final keyId = reader.readStringUtf8();
  final principals = _readStringList(reader.readString());
  final validAfter = reader.readUint64();
  final validBefore = reader.readUint64();
  final critical = _readOptions(reader.readString());
  final extensions = _readOptions(reader.readString());
  reader.readString(); // reserved, must be ignored by parsers
  final signatureKeyBlob = Uint8List.fromList(reader.readString());
  final signedEnd = reader.position;
  final signature = Uint8List.fromList(reader.readString());
  reader.expectEnd();
  return SshCertificate._(
    blob: blob,
    comment: comment,
    plainKey: plain,
    nonce: nonce,
    serial: serial,
    certificateKind: kind,
    keyId: keyId,
    validPrincipals: principals,
    validAfter: validAfter,
    validBefore: validBefore,
    criticalOptions: critical,
    extensions: extensions,
    signatureKeyBlob: signatureKeyBlob,
    signature: signature,
    signedData: Uint8List.fromList(blob.sublist(0, signedEnd)),
    type: type,
  );
}

List<String> _readStringList(Uint8List bytes) {
  final reader = SshReader(bytes);
  final names = <String>[];
  while (!reader.isAtEnd) {
    names.add(reader.readStringUtf8());
  }
  return names;
}

Map<String, Uint8List> _readOptions(Uint8List bytes) {
  final reader = SshReader(bytes);
  final options = <String, Uint8List>{};
  while (!reader.isAtEnd) {
    final name = reader.readStringUtf8();
    if (options.containsKey(name)) throw const SshWireException('duplicate certificate option');
    options[name] = Uint8List.fromList(reader.readString());
  }
  return options;
}
