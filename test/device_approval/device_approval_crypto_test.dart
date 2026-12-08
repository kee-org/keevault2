import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/device_approval/device_approval_crypto.dart';
import 'package:keevault/device_approval/device_approval_payload.dart';
import 'package:keevault/device_approval/device_approval_relay.dart';

DeviceApprovalPayload _payload({String userId = 'user-1', String userPassKey = 'secret-pass-key-value'}) {
  return DeviceApprovalPayload(
    userId: userId,
    emailHashed: 'email-hashed-1',
    kdbxBase64Hash: 'kdbx-hash',
    kdbxKdfCacheKey: 'kdf-cache-key',
    kdbxKdfResultBase64: 'kdf-result',
    userPassKey: userPassKey,
  );
}

Map<String, dynamic> _validJson() => _payload().toJson();

Matcher _corrupt() => throwsA(isA<DeviceApprovalException>().having((e) => e.code, 'code', 'corrupt'));

void main() {
  group('sasCode', () {
    test('is deterministic and six digits', () {
      final pubR = List<int>.filled(32, 7);
      final pubA = List<int>.filled(32, 8);
      final code = sasCode('req-a', pubR, pubA);
      expect(sasCode('req-a', pubR, pubA), code);
      expect(code, matches(RegExp(r'^\d{6}$')));
    });

    test('depends on the request id and on both public keys', () {
      final pubR = List<int>.filled(32, 1);
      final pubA = List<int>.filled(32, 2);
      final other = List<int>.filled(32, 3);
      // Each pair below differs in one input. A collision is possible at 1e-6 but these fixed values do not collide.
      expect(sasCode('r2', pubR, pubA), isNot(sasCode('r1', pubR, pubA)));
      expect(sasCode('r1', other, pubA), isNot(sasCode('r1', pubR, pubA)));
      expect(sasCode('r1', pubR, other), isNot(sasCode('r1', pubR, pubA)));
    });

    test('matches the specified formula (known answer)', () {
      // h = SHA-256('kv-approve-v2|sas|r1|' || 32 x 0x01 || 32 x 0x02), code = uint32be(h[0..4)) % 1000000.
      final pubR = List<int>.filled(32, 1);
      final pubA = List<int>.filled(32, 2);
      final h = crypto.sha256.convert([...utf8.encode('kv-approve-v2|sas|r1|'), ...pubR, ...pubA]).bytes;
      final n = ByteData.sublistView(Uint8List.fromList(h.sublist(0, 4))).getUint32(0, Endian.big);
      expect(sasCode('r1', pubR, pubA), (n % 1000000).toString().padLeft(6, '0'));
    });

    test('rejects a public key that is not 32 bytes', () {
      expect(() => sasCode('r1', List<int>.filled(31, 1), List<int>.filled(32, 2)), _corrupt());
    });

    test('formatApprovalCode splits into two groups of three', () {
      expect(formatApprovalCode('123456'), '123 456');
      expect(formatApprovalCode('000042'), '000 042');
    });
  });

  group('commitment', () {
    test('is deterministic and matches only its own key', () {
      final pubR = List<int>.filled(32, 4);
      final commitment = requesterCommitment(pubR);
      expect(requesterCommitment(pubR), commitment);
      expect(commitmentMatches(commitment, pubR), isTrue);
      expect(commitmentMatches(commitment, List<int>.filled(32, 5)), isFalse);
    });

    test('matches the specified formula (known answer)', () {
      final pubR = List<int>.filled(32, 4);
      final expected = approvalBase64UrlFromBytes(
        crypto.sha256.convert([...utf8.encode('kv-approve-v2|commit|'), ...pubR]).bytes,
      );
      expect(requesterCommitment(pubR), expected);
    });

    test('a commitment to a short key is corrupt', () {
      expect(() => requesterCommitment(List<int>.filled(31, 4)), _corrupt());
    });
  });

  group('base64url', () {
    test('decoding accepts missing padding', () {
      final bytes = [1, 2, 3, 4, 5];
      final encoded = approvalBase64Url(bytes);
      expect(encoded.contains('='), isFalse);
      expect(approvalBase64UrlDecode(encoded), bytes);
      final padded = '$encoded${'=' * ((4 - encoded.length % 4) % 4)}';
      expect(approvalBase64UrlDecode(padded), bytes);
    });
  });

  group('sealPayload / openPayload', () {
    late SimpleKeyPair requesterPair;
    late List<int> requesterPublic;
    late SimpleKeyPair approverPair;
    late List<int> approverPublic;

    setUp(() async {
      requesterPair = await X25519().newKeyPair();
      requesterPublic = (await requesterPair.extractPublicKey()).bytes;
      approverPair = await X25519().newKeyPair();
      approverPublic = (await approverPair.extractPublicKey()).bytes;
    });

    Future<SealedApprovalPayload> seal({String requestId = 'r1', DeviceApprovalPayload? payload}) {
      return sealPayload(
        requestId: requestId,
        approverKeyPair: approverPair,
        requesterPublicKey: requesterPublic,
        payload: payload ?? _payload(),
      );
    }

    test('round trip gives back the same payload', () async {
      final sealed = await seal();
      final opened = await openPayload(
        requestId: 'r1',
        requesterKeyPair: requesterPair,
        approverPublicKey: approverPublic,
        sealed: sealed,
      );
      expect(opened.toJson(), _payload().toJson());
    });

    test('the sealed object carries the approver static public key and a 12-byte iv', () async {
      final sealed = await seal();
      expect(approvalBase64UrlDecode(sealed.approverPublicKey), approverPublic);
      expect(approvalBase64UrlDecode(sealed.iv).length, 12);
      expect(SealedApprovalPayload.fromJson(sealed.toJson()).ciphertext, sealed.ciphertext);
    });

    test('a sealed object under a different approver key is corrupt (the requester rejects a swapped pubA)', () async {
      final sealed = await seal();
      final otherApprover = (await (await X25519().newKeyPair()).extractPublicKey()).bytes;
      await expectLater(
        openPayload(requestId: 'r1', requesterKeyPair: requesterPair, approverPublicKey: otherApprover, sealed: sealed),
        _corrupt(),
      );
    });

    test('opening with another requester key is corrupt', () async {
      final sealed = await seal();
      final other = await X25519().newKeyPair();
      await expectLater(
        openPayload(requestId: 'r1', requesterKeyPair: other, approverPublicKey: approverPublic, sealed: sealed),
        _corrupt(),
      );
    });

    test('a tampered ciphertext is corrupt', () async {
      final sealed = await seal();
      final bytes = approvalBase64UrlDecode(sealed.ciphertext);
      bytes[0] ^= 0x01;
      final tampered = SealedApprovalPayload(
        approverPublicKey: sealed.approverPublicKey,
        iv: sealed.iv,
        ciphertext: approvalBase64Url(bytes),
      );
      await expectLater(
        openPayload(
          requestId: 'r1',
          requesterKeyPair: requesterPair,
          approverPublicKey: approverPublic,
          sealed: tampered,
        ),
        _corrupt(),
      );
    });

    test('a different request id is corrupt', () async {
      final sealed = await seal();
      await expectLater(
        openPayload(
          requestId: 'r2',
          requesterKeyPair: requesterPair,
          approverPublicKey: approverPublic,
          sealed: sealed,
        ),
        _corrupt(),
      );
    });
  });

  group('DeviceApprovalPayload', () {
    test('fromJson accepts a valid payload', () {
      expect(DeviceApprovalPayload.fromJson(_validJson()).userId, 'user-1');
    });

    test('fromJson rejects v=2', () {
      final json = _validJson()..['v'] = 2;
      expect(() => DeviceApprovalPayload.fromJson(json), _corrupt());
    });

    test('fromJson rejects an empty or missing field', () {
      final empty = _validJson()..['userPassKey'] = '';
      expect(() => DeviceApprovalPayload.fromJson(empty), throwsA(isA<DeviceApprovalException>()));
      final missing = _validJson()..remove('kdbxBase64Hash');
      expect(() => DeviceApprovalPayload.fromJson(missing), throwsA(isA<DeviceApprovalException>()));
    });

    test('toString does not contain the secrets', () {
      final text = _payload(userPassKey: 'very-secret-pass-key').toString();
      expect(text, isNot(contains('very-secret-pass-key')));
      expect(text, isNot(contains('kdbx-hash')));
    });
  });
}

/// Test-side base64url, written independently of the library helper.
String approvalBase64UrlFromBytes(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');
