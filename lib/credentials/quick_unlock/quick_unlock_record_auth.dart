// How the wrapped quick unlock record (WrappedBlobBackend) is authenticated.
//
// The record is a file (or a browser database entry) that another program could replace, and credentials are encrypted to
// the public key it holds without any prompt. So whoever writes must know that the record was made by someone who could
// open the vault. The proof is a tag keyed by the vault's Argon2 result, which the app holds whenever it has credentials
// to store.
//
// Never key the tag with the password hash itself: the tag sits beside the vault, so that would let a guess be checked
// without paying for Argon2. Keyed by the Argon2 result, a guess costs what it costs against the vault file.
//
// The derivation, the field order and the strings are a stored format: change them only with a new record version.
// Never log anything from this file.

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:argon2_ffi_base/argon2_ffi_base.dart';
import 'package:cryptography/cryptography.dart';

/// The Argon2 parameters a tag was made with. Not secret (the vault file's header has the same in plain text).
class QuickUnlockKdfParams {
  const QuickUnlockKdfParams({
    required this.type,
    required this.version,
    required this.salt,
    required this.memoryKiB,
    required this.iterations,
    required this.parallelism,
  });

  factory QuickUnlockKdfParams.of(Argon2Arguments arguments) => QuickUnlockKdfParams(
    type: arguments.type,
    version: arguments.version,
    salt: arguments.salt,
    memoryKiB: arguments.memory,
    iterations: arguments.iterations,
    parallelism: arguments.parallelism,
  );

  /// Throws when [json] is not what [toJson] writes.
  factory QuickUnlockKdfParams.fromJson(Map<String, Object?> json) => QuickUnlockKdfParams(
    type: json['type'] as int,
    version: json['version'] as int,
    salt: base64Url.decode(base64Url.normalize(json['salt'] as String)),
    memoryKiB: json['memory'] as int,
    iterations: json['iterations'] as int,
    parallelism: json['parallelism'] as int,
  );

  final int type;
  final int version;
  final List<int> salt;
  final int memoryKiB;
  final int iterations;
  final int parallelism;

  // Parameters read from a record are not trusted, so they must not be able to make the app run Argon2 for minutes or
  // take all the memory. Anything the open vault itself costs is always allowed. The rest covers every preset and
  // ordinary custom values.
  static const _maxMemoryKiB = 75 * 1024;
  static const _maxCost = _maxMemoryKiB * 10;
  static const _maxParallelism = 16;

  int get _cost => memoryKiB * iterations;

  /// Whether deriving with these (untrusted) parameters is acceptable when the open vault uses [vault].
  bool isAcceptableFor(QuickUnlockKdfParams vault) =>
      (type == 0 || type == 2) &&
      (version == 0x10 || version == 0x13) &&
      salt.length >= 8 &&
      salt.length <= 64 &&
      iterations >= 1 &&
      parallelism >= 1 &&
      parallelism <= max(_maxParallelism, vault.parallelism) &&
      memoryKiB >= 8 * parallelism &&
      memoryKiB <= max(_maxMemoryKiB, vault.memoryKiB) &&
      iterations <= max(_maxCost, vault._cost) &&
      _cost <= max(_maxCost, vault._cost);

  Map<String, Object?> toJson() => {
    'type': type,
    'version': version,
    'salt': _b64(salt),
    'memory': memoryKiB,
    'iterations': iterations,
    'parallelism': parallelism,
  };

  @override
  bool operator ==(Object other) =>
      other is QuickUnlockKdfParams &&
      other.type == type &&
      other.version == version &&
      other.memoryKiB == memoryKiB &&
      other.iterations == iterations &&
      other.parallelism == parallelism &&
      constantTimeBytesEqual(other.salt, salt);

  @override
  int get hashCode => Object.hash(type, version, memoryKiB, iterations, parallelism, Object.hashAll(salt));
}

/// What a writer can prove about the vault it has open: the Argon2 result for [kdf] and, if a record was tagged when the
/// vault had other parameters, a way to derive with those.
class QuickUnlockRecordAuth {
  const QuickUnlockRecordAuth({
    required this.userId,
    required this.kdf,
    required this.kdfResult,
    required this.deriveWith,
  });

  final String userId;
  final QuickUnlockKdfParams kdf;
  final List<int> kdfResult;

  /// Runs Argon2 over the open vault's credentials with other parameters.
  final Future<Uint8List> Function(QuickUnlockKdfParams kdf) deriveWith;
}

/// One user's tag, as stored in the record.
class QuickUnlockRecordTag {
  const QuickUnlockRecordTag({required this.kdf, required this.salt, required this.tag});

  /// Throws when [json] is not what [toJson] writes.
  factory QuickUnlockRecordTag.fromJson(Map<String, Object?> json) => QuickUnlockRecordTag(
    kdf: QuickUnlockKdfParams.fromJson(Map<String, Object?>.from(json['kdf'] as Map)),
    salt: base64Url.decode(base64Url.normalize(json['salt'] as String)),
    tag: base64Url.decode(base64Url.normalize(json['tag'] as String)),
  );

  final QuickUnlockKdfParams kdf;
  final List<int> salt;
  final List<int> tag;

  Map<String, Object?> toJson() => {'kdf': kdf.toJson(), 'salt': _b64(salt), 'tag': _b64(tag)};

  /// The tag over [sealed] (the public key and slots, from [canonicalRecordFields]) for the user stored as [userKey].
  static Future<QuickUnlockRecordTag> create({
    required String stage,
    required String userKey,
    required List<int> sealed,
    required QuickUnlockKdfParams kdf,
    required List<int> kdfResult,
    required List<int> salt,
  }) async => QuickUnlockRecordTag(
    kdf: kdf,
    salt: salt,
    tag: await _compute(stage: stage, userKey: userKey, sealed: sealed, kdf: kdf, kdfResult: kdfResult, salt: salt),
  );

  /// [kdfResult] must have been derived with [kdf].
  Future<bool> verify({
    required String stage,
    required String userKey,
    required List<int> sealed,
    required List<int> kdfResult,
  }) async => constantTimeBytesEqual(
    tag,
    await _compute(stage: stage, userKey: userKey, sealed: sealed, kdf: kdf, kdfResult: kdfResult, salt: salt),
  );

  static Future<List<int>> _compute({
    required String stage,
    required String userKey,
    required List<int> sealed,
    required QuickUnlockKdfParams kdf,
    required List<int> kdfResult,
    required List<int> salt,
  }) async {
    final key = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: SecretKey(kdfResult),
      nonce: salt,
      info: utf8.encode('keevault quick unlock v2 auth|$stage|$userKey'),
    );
    final message = lengthPrefixed([
      sealed,
      utf8.encode(userKey),
      utf8.encode('${kdf.type}'),
      utf8.encode('${kdf.version}'),
      kdf.salt,
      utf8.encode('${kdf.memoryKiB}'),
      utf8.encode('${kdf.iterations}'),
      utf8.encode('${kdf.parallelism}'),
    ]);
    return (await Hmac.sha256().calculateMac(message, secretKey: key)).bytes;
  }
}

/// The parts of a record that decide who can read what is written to it, in one unambiguous byte string.
/// [slots] are the slots' JSON maps.
Uint8List canonicalRecordFields({
  required int version,
  required String stage,
  required String publicKey,
  required List<Map<String, Object?>> slots,
}) => lengthPrefixed([
  utf8.encode('kvqu2|record'),
  utf8.encode('$version'),
  utf8.encode(stage),
  utf8.encode(publicKey),
  utf8.encode('${slots.length}'),
  for (final slot in slots) utf8.encode(_canonicalJson(slot)),
]);

/// Each field after its length (4 bytes, big endian), so that no two lists of fields give the same bytes.
Uint8List lengthPrefixed(List<List<int>> fields) {
  final out = BytesBuilder(copy: false);
  for (final field in fields) {
    out.add(Uint8List(4)..buffer.asByteData().setUint32(0, field.length));
    out.add(Uint8List.fromList(field));
  }
  return out.takeBytes();
}

bool constantTimeBytesEqual(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}

/// JSON with the keys of every map in order, so that it does not depend on how the record was written.
String _canonicalJson(Object? value) {
  if (value is Map) {
    final keys = value.keys.cast<String>().toList()..sort();
    return '{${keys.map((k) => '${jsonEncode(k)}:${_canonicalJson(value[k])}').join(',')}}';
  }
  if (value is List) return '[${value.map(_canonicalJson).join(',')}]';
  return jsonEncode(value);
}

String _b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');
