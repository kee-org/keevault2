import 'dart:convert';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/credentials/quick_unlock/quick_unlock_record_auth.dart';

const _userKey = 'AF2HSgNMEHr5Qjp4ZhSr-4iDIP69J5M9QqkSY9Qlxws'; // SHA-256 of 'kvqu1|dev|u1'

String _hex(List<int> bytes) => bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
String _b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

QuickUnlockKdfParams _kdf({
  int type = 0,
  int version = 0x13,
  int saltLength = 32,
  int memoryKiB = 25600,
  int iterations = 1,
  int parallelism = 4,
}) => QuickUnlockKdfParams(
  type: type,
  version: version,
  salt: List.filled(saltLength, 5),
  memoryKiB: memoryKiB,
  iterations: iterations,
  parallelism: parallelism,
);

void main() {
  final sealed = canonicalRecordFields(
    version: 2,
    stage: 'dev',
    publicKey: _b64(List.generate(32, (i) => i)),
    slots: [
      {
        'wrapped': _b64(List.filled(48, 2)),
        'id': 'slot-1',
        'kind': 'fake',
        'params': {'credentialId': 'fake-1', 'a': 'é"\\'},
        'iv': _b64(List.filled(12, 1)),
      },
    ],
  );

  // Computed independently (Python's hmac and hashlib) from the description of the format. Stored records depend on
  // these, so a change here needs a new record version.
  test('fixed vectors', () async {
    expect(
      crypto.sha256.convert(sealed).toString(),
      '687499c3a202382471a4022eba5953cb183383dd8824602636e5483592aff493',
    );
    final tag = await QuickUnlockRecordTag.create(
      stage: 'dev',
      userKey: _userKey,
      sealed: sealed,
      kdf: _kdf(),
      kdfResult: List.filled(32, 4),
      salt: List.filled(32, 3),
    );
    expect(_hex(tag.tag), '0a05170d819bacb47404d752fae22623d1415e4469482f16369ee2b0ef4212f7');

    final reread = QuickUnlockRecordTag.fromJson(jsonDecode(jsonEncode(tag.toJson())) as Map<String, Object?>);
    expect(reread.kdf, tag.kdf);
    Future<bool> verify({String stage = 'dev', String userKey = _userKey, int result = 4}) =>
        reread.verify(stage: stage, userKey: userKey, sealed: sealed, kdfResult: List.filled(32, result));
    expect(await verify(), isTrue);
    expect(await verify(stage: 'beta'), isFalse);
    expect(await verify(userKey: 'another'), isFalse);
    expect(await verify(result: 5), isFalse);
  });

  test('fields cannot run into each other', () {
    expect(
      lengthPrefixed([utf8.encode('ab'), utf8.encode('c')]),
      isNot(lengthPrefixed([utf8.encode('a'), utf8.encode('bc')])),
    );
  });

  group('parameters from a record', () {
    final vault = _kdf(memoryKiB: 10240);

    test('ordinary ones are accepted, whatever the vault uses now', () {
      expect(_kdf(memoryKiB: 75 * 1024, iterations: 2).isAcceptableFor(vault), isTrue);
      expect(_kdf(type: 2, memoryKiB: 3072).isAcceptableFor(vault), isTrue);
    });

    test('ones that cost too much are not, unless the vault costs as much', () {
      final memory = _kdf(memoryKiB: 4 * 1024 * 1024);
      final time = _kdf(iterations: 1000);
      expect(memory.isAcceptableFor(vault), isFalse);
      expect(time.isAcceptableFor(vault), isFalse);
      expect(memory.isAcceptableFor(memory), isTrue);
      expect(time.isAcceptableFor(time), isTrue);
    });

    test('ones Argon2 would refuse are not', () {
      for (final bad in [
        _kdf(type: 1),
        _kdf(version: 1),
        _kdf(saltLength: 4),
        _kdf(saltLength: 65),
        _kdf(iterations: 0),
        _kdf(iterations: -5),
        _kdf(parallelism: 0),
        _kdf(parallelism: 200),
        _kdf(memoryKiB: 8),
        _kdf(memoryKiB: -1),
      ]) {
        expect(bad.isAcceptableFor(vault), isFalse, reason: '${bad.toJson()}');
      }
    });
  });
}
