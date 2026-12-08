import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';
import 'package:keevault/device_approval/device_approval_payload.dart';
import 'package:keevault/device_approval/device_approval_relay.dart';

// These strings and layouts are a wire format shared with the approving app and the relay. Do not change
// them without a new version. docs/device_approval_relay.md describes them for the backend.

const _commitPrefix = 'kv-approve-v2|commit|';
const _sasPrefix = 'kv-approve-v2|sas|';
const _payloadPrefix = 'kv-approve-v2|payload|';

/// Base64url without padding, the encoding of every binary value on the wire.
String approvalBase64Url(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

/// Decodes base64url with or without padding. Throws [DeviceApprovalException] 'corrupt' when invalid.
List<int> approvalBase64UrlDecode(String value) {
  try {
    final padding = (4 - value.length % 4) % 4;
    return base64Url.decode(value + ('=' * padding));
  } on FormatException {
    throw DeviceApprovalException('corrupt');
  }
}

/// The requester's commitment to its public key: base64url(SHA-256('kv-approve-v2|commit|' || pubR)).
/// The requester sends it when it creates the request, before the approver has picked anything.
/// That fixes pubR before the approver's key is known.
String requesterCommitment(List<int> requesterPublicKey) {
  if (requesterPublicKey.length != 32) {
    throw DeviceApprovalException('corrupt');
  }
  return approvalBase64Url(crypto.sha256.convert([...utf8.encode(_commitPrefix), ...requesterPublicKey]).bytes);
}

/// Whether [requesterPublicKey] is the key that [commitment] was made to.
bool commitmentMatches(String commitment, List<int> requesterPublicKey) {
  try {
    return requesterCommitment(requesterPublicKey) == commitment;
  } on DeviceApprovalException {
    return false;
  }
}

/// The 6-digit short authentication string both screens show:
/// h = SHA-256('kv-approve-v2|sas|' + requestId + '|' || pubR || pubA), code = uint32be(h[0..4)) % 1000000.
String sasCode(String requestId, List<int> requesterPublicKey, List<int> approverPublicKey) {
  if (requesterPublicKey.length != 32 || approverPublicKey.length != 32) {
    throw DeviceApprovalException('corrupt');
  }
  final digest = crypto.sha256.convert([
    ...utf8.encode('$_sasPrefix$requestId|'),
    ...requesterPublicKey,
    ...approverPublicKey,
  ]).bytes;
  final n = ByteData.sublistView(Uint8List.fromList(digest.sublist(0, 4))).getUint32(0, Endian.big);
  return (n % 1000000).toString().padLeft(6, '0');
}

/// '123456' becomes '123 456'.
String formatApprovalCode(String code) => '${code.substring(0, 3)} ${code.substring(3)}';

/// The approver's ciphertext as it travels through the relay.
class SealedApprovalPayload {
  /// The approver's static X25519 public key pubA (base64url). The requester checks it against the key it accepted.
  final String approverPublicKey;

  /// The 12-byte AES-GCM nonce (base64url).
  final String iv;

  /// The AES-GCM ciphertext followed by its 16-byte tag (base64url).
  final String ciphertext;

  const SealedApprovalPayload({required this.approverPublicKey, required this.iv, required this.ciphertext});

  Map<String, dynamic> toJson() => {'approverPublicKey': approverPublicKey, 'iv': iv, 'ciphertext': ciphertext};

  factory SealedApprovalPayload.fromJson(Map<String, dynamic> json) {
    final epk = json['approverPublicKey'];
    final iv = json['iv'];
    final ct = json['ciphertext'];
    if (epk is! String || iv is! String || ct is! String || epk.isEmpty || iv.isEmpty || ct.isEmpty) {
      throw DeviceApprovalException('corrupt');
    }
    return SealedApprovalPayload(approverPublicKey: epk, iv: iv, ciphertext: ct);
  }
}

final _random = Random.secure();

List<int> _randomBytes(int length) => List<int>.generate(length, (_) => _random.nextInt(256));

Future<SecretKey> _deriveKey({
  required SecretKey shared,
  required List<int> approverPublicKey,
  required List<int> requesterPublicKey,
  required String requestId,
}) {
  return Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
    secretKey: shared,
    nonce: [...approverPublicKey, ...requesterPublicKey],
    info: utf8.encode('$_payloadPrefix$requestId'),
  );
}

List<int> _aad(String requestId, String approverPublicKeyB64) =>
    utf8.encode('$_payloadPrefix$requestId|$approverPublicKeyB64');

/// Encrypts [payload] to the requester (approver side). The sealing key is the approver's own static pair
/// (privA, pubA), the pair whose public half was accepted and shown to the requester. The shared secret is
/// X25519(privA, pubR), which the requester computes as X25519(privR, pubA).
Future<SealedApprovalPayload> sealPayload({
  required String requestId,
  required SimpleKeyPair approverKeyPair,
  required List<int> requesterPublicKey,
  required DeviceApprovalPayload payload,
}) async {
  if (requesterPublicKey.length != 32) {
    throw DeviceApprovalException('corrupt');
  }
  final approverPublicKey = (await approverKeyPair.extractPublicKey()).bytes;
  final shared = await X25519().sharedSecretKey(
    keyPair: approverKeyPair,
    remotePublicKey: SimplePublicKey(requesterPublicKey, type: KeyPairType.x25519),
  );
  final key = await _deriveKey(
    shared: shared,
    approverPublicKey: approverPublicKey,
    requesterPublicKey: requesterPublicKey,
    requestId: requestId,
  );
  final pubAB64 = approvalBase64Url(approverPublicKey);
  final iv = _randomBytes(12);
  final box = await AesGcm.with256bits().encrypt(
    utf8.encode(jsonEncode(payload.toJson())),
    secretKey: key,
    nonce: iv,
    aad: _aad(requestId, pubAB64),
  );
  return SealedApprovalPayload(
    approverPublicKey: pubAB64,
    iv: approvalBase64Url(iv),
    ciphertext: approvalBase64Url([...box.cipherText, ...box.mac.bytes]),
  );
}

/// Decrypts a sealed payload (requester side). [approverPublicKey] is the pubA the requester accepted and used for
/// its code. A sealed object with any other key is refused. Any failure is 'corrupt'.
Future<DeviceApprovalPayload> openPayload({
  required String requestId,
  required SimpleKeyPair requesterKeyPair,
  required List<int> approverPublicKey,
  required SealedApprovalPayload sealed,
}) async {
  try {
    final sealedPublicKey = approvalBase64UrlDecode(sealed.approverPublicKey);
    final iv = approvalBase64UrlDecode(sealed.iv);
    final ctAndTag = approvalBase64UrlDecode(sealed.ciphertext);
    if (approverPublicKey.length != 32 || !_sameBytes(sealedPublicKey, approverPublicKey)) {
      throw DeviceApprovalException('corrupt');
    }
    if (iv.length != 12 || ctAndTag.length < 16) {
      throw DeviceApprovalException('corrupt');
    }
    final requesterPublicKey = (await requesterKeyPair.extractPublicKey()).bytes;
    final shared = await X25519().sharedSecretKey(
      keyPair: requesterKeyPair,
      remotePublicKey: SimplePublicKey(approverPublicKey, type: KeyPairType.x25519),
    );
    final key = await _deriveKey(
      shared: shared,
      approverPublicKey: approverPublicKey,
      requesterPublicKey: requesterPublicKey,
      requestId: requestId,
    );
    final cipherText = ctAndTag.sublist(0, ctAndTag.length - 16);
    final mac = Mac(ctAndTag.sublist(ctAndTag.length - 16));
    final clear = await AesGcm.with256bits().decrypt(
      SecretBox(cipherText, nonce: iv, mac: mac),
      secretKey: key,
      aad: _aad(requestId, sealed.approverPublicKey),
    );
    final json = jsonDecode(utf8.decode(clear));
    if (json is! Map<String, dynamic>) {
      throw DeviceApprovalException('corrupt');
    }
    return DeviceApprovalPayload.fromJson(json);
  } catch (_) {
    // Authentication failures, bad JSON, a wrong key and anything else are all the same to the caller.
    throw DeviceApprovalException('corrupt');
  }
}

bool _sameBytes(List<int> a, List<int> b) {
  if (a.length != b.length) {
    return false;
  }
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}

/// The requester's per-request secrets. Only the commitment, the poll token hash and (on reveal) the public key
/// leave the device. The private key and the poll secret never do.
class DeviceApprovalRequesterKeys {
  final SimpleKeyPair keyPair;
  final List<int> publicKey;
  final List<int> pollSecret;

  const DeviceApprovalRequesterKeys._(this.keyPair, this.publicKey, this.pollSecret);

  static Future<DeviceApprovalRequesterKeys> generate() async {
    final keyPair = await X25519().newKeyPair();
    final publicKey = (await keyPair.extractPublicKey()).bytes;
    return DeviceApprovalRequesterKeys._(keyPair, publicKey, _randomBytes(32));
  }

  /// Sent when the request is created, before any approver is known.
  String get commitment => requesterCommitment(publicKey);

  /// base64url(SHA-256(pollSecret)), sent when the request is created.
  String get pollTokenHash => approvalBase64Url(crypto.sha256.convert(pollSecret).bytes);
}
