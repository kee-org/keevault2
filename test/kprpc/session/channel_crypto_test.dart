import 'dart:convert';
import 'dart:typed_data';

import 'package:convert/convert.dart' show hex;
import 'package:crypto/crypto.dart' as digest;
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kprpc/session/channel_crypto.dart';
import 'package:keevault/kprpc/session/constant_time.dart';
import 'package:pointycastle/export.dart';

import 'session_support.dart';

/// Builds a container with the given raw plaintext bytes, bypassing [KprpcChannelCrypto.encrypt], so tests can make
/// messages with bad padding or non-UTF-8 content that still carry a valid MAC.
KprpcEncryptedContainer _rawContainer(String keyHex, Uint8List iv, Uint8List plaintext, {bool pkcs7 = true}) {
  final key = Uint8List.fromList(hex.decode(keyHex));
  final Uint8List ciphertext;
  if (pkcs7) {
    final cipher = PaddedBlockCipherImpl(PKCS7Padding(), CBCBlockCipher(AESEngine()))
      ..init(
        true,
        PaddedBlockCipherParameters<ParametersWithIV<KeyParameter>, Null>(
          ParametersWithIV(KeyParameter(key), iv),
          null,
        ),
      );
    ciphertext = cipher.process(plaintext);
  } else {
    // No padding: the caller passes whole blocks.
    final cbc = CBCBlockCipher(AESEngine())..init(true, ParametersWithIV(KeyParameter(key), iv));
    ciphertext = Uint8List(plaintext.length);
    for (var offset = 0; offset < plaintext.length; offset += 16) {
      cbc.processBlock(plaintext, offset, ciphertext, offset);
    }
  }
  final keyDigest = digest.sha1.convert(key).bytes;
  final mac = digest.sha1.convert([...keyDigest, ...ciphertext, ...iv]).bytes;
  return KprpcEncryptedContainer(message: base64.encode(ciphertext), iv: base64.encode(iv), hmac: base64.encode(mac));
}

void main() {
  group('encryption vectors', () {
    for (final id in ['enc-1-short', 'enc-2-multi-block', 'enc-3-unicode', 'enc-4-exact-block']) {
      final e = encCase(id);
      final keyHex = (e['key'] as Map<String, dynamic>)['K'] as String;
      final clientContainer = KprpcEncryptedContainer.fromJson(
        (e['clientToServer'] as Map<String, dynamic>)['container'],
      )!;
      final clientIv = bytesOf(((e['clientToServer'] as Map<String, dynamic>)['ivHex']) as String);

      test('$id: client-to-server container is reproduced exactly with the vector IV', () {
        final crypto = KprpcChannelCrypto(keyHex: keyHex, random: ScriptedRandom([hex.encode(clientIv)]).draw);
        final container = crypto.encrypt(e['plaintext'] as String);
        expect(container.toJson(), clientContainer.toJson());
      });

      test('$id: client-to-server container decrypts to the plaintext', () {
        final crypto = KprpcChannelCrypto(keyHex: keyHex, random: ScriptedRandom([]).draw);
        expect(crypto.decrypt(clientContainer), e['plaintext']);
      });

      test('$id: the MAC key derivation matches the vector hmacKeyHex', () {
        final keyBytes = bytesOf(keyHex);
        expect(hex.encode(digest.sha1.convert(keyBytes).bytes), (e['key'] as Map<String, dynamic>)['hmacKeyHex']);
      });

      final server = e['serverToClientDeterministic'] as Map<String, dynamic>;
      final serverContainer = KprpcEncryptedContainer.fromJson(server['container'])!;
      test('$id: server-to-client container is reproduced with the vector IV, and decrypts', () {
        final crypto = KprpcChannelCrypto(
          keyHex: keyHex,
          random: ScriptedRandom([server['serverIvHex'] as String]).draw,
        );
        expect(crypto.encrypt(server['plaintext'] as String).toJson(), serverContainer.toJson());
        expect(crypto.decrypt(serverContainer), server['plaintext']);
      });
    }

    test('the vector plaintexts are JSON, apart from the trailing spaces in enc-2', () {
      final enc2 = encCase('enc-2-multi-block')['serverToClientDeterministic'] as Map<String, dynamic>;
      expect(jsonDecode(enc2['plaintext'] as String), {'id': 2, 'result': <Object>[]});
    });
  });

  group('decrypt refuses bad input', () {
    const keyHex = 'ad1020cf087afce0be9fc0e8d638deed54529f0b1dab1ec7581ef9f987ed30c2';
    final iv = Uint8List.fromList(List.generate(16, (i) => i + 1));
    final valid = KprpcChannelCrypto(keyHex: keyHex, random: ScriptedRandom([hex.encode(iv)]).draw).encrypt('{"id":1}');
    KprpcChannelCrypto crypto() => KprpcChannelCrypto(keyHex: keyHex, random: ScriptedRandom([]).draw);

    test('a valid container decrypts (control)', () {
      expect(crypto().decrypt(valid), '{"id":1}');
    });

    test('a changed ciphertext byte fails the MAC', () {
      final bytes = base64.decode(valid.message);
      bytes[0] ^= 0x01;
      final tampered = KprpcEncryptedContainer(message: base64.encode(bytes), iv: valid.iv, hmac: valid.hmac);
      expect(crypto().decrypt(tampered), isNull);
    });

    test('a changed IV or MAC fails', () {
      final otherIv = base64.encode(Uint8List.fromList(List.filled(16, 0)));
      expect(crypto().decrypt(KprpcEncryptedContainer(message: valid.message, iv: otherIv, hmac: valid.hmac)), isNull);
      final mac = base64.decode(valid.hmac);
      mac[19] ^= 0x80;
      expect(
        crypto().decrypt(KprpcEncryptedContainer(message: valid.message, iv: valid.iv, hmac: base64.encode(mac))),
        isNull,
      );
    });

    test('a MAC of the wrong length is refused without a crash', () {
      expect(crypto().decrypt(KprpcEncryptedContainer(message: valid.message, iv: valid.iv, hmac: 'AAAA')), isNull);
    });

    test('empty or non-base64 fields are refused', () {
      expect(crypto().decrypt(KprpcEncryptedContainer(message: '', iv: valid.iv, hmac: valid.hmac)), isNull);
      expect(crypto().decrypt(KprpcEncryptedContainer(message: '!!!', iv: valid.iv, hmac: valid.hmac)), isNull);
      expect(crypto().decrypt(KprpcEncryptedContainer(message: valid.message, iv: 'x', hmac: valid.hmac)), isNull);
    });

    test('an IV that is not 16 bytes is refused', () {
      final shortIv = KprpcEncryptedContainer(
        message: valid.message,
        iv: base64.encode(Uint8List(8)),
        hmac: valid.hmac,
      );
      expect(crypto().decrypt(shortIv), isNull);
    });

    test('a ciphertext that is not a whole number of blocks is refused', () {
      // Truncating a valid message leaves a length that is not a multiple of 16. The MAC is wrong too, but the length is
      // checked first, so this only needs to be refused.
      final bytes = base64.decode(valid.message);
      final truncated = KprpcEncryptedContainer(
        message: base64.encode(bytes.sublist(0, bytes.length - 6)),
        iv: valid.iv,
        hmac: valid.hmac,
      );
      expect(crypto().decrypt(truncated), isNull);
    });

    test('invalid PKCS#7 padding with a valid MAC is refused, not thrown', () {
      // A final byte of 0x00 is never valid padding.
      final badPadding = _rawContainer(keyHex, iv, Uint8List.fromList(List.filled(16, 0x41)), pkcs7: false);
      expect(crypto().decrypt(badPadding), isNull);
    });

    test('a valid MAC over bytes that are not UTF-8 is refused', () {
      final notUtf8 = _rawContainer(keyHex, iv, Uint8List.fromList([0xff, 0xfe, 0xfd]));
      expect(crypto().decrypt(notUtf8), isNull);
    });

    test('a container missing a field is refused by fromJson', () {
      expect(KprpcEncryptedContainer.fromJson({'message': 'a', 'iv': 'b'}), isNull);
      expect(KprpcEncryptedContainer.fromJson('not a map'), isNull);
      expect(KprpcEncryptedContainer.fromJson({'message': 1, 'iv': 'b', 'hmac': 'c'}), isNull);
    });
  });

  group('encrypt', () {
    const keyHex = 'ad1020cf087afce0be9fc0e8d638deed54529f0b1dab1ec7581ef9f987ed30c2';

    test('an empty plaintext is refused', () {
      final crypto = KprpcChannelCrypto(keyHex: keyHex, random: ScriptedRandom([]).draw);
      expect(() => crypto.encrypt(''), throwsArgumentError);
    });

    test('a key that is not 64 hex characters is refused', () {
      expect(() => KprpcChannelCrypto(keyHex: 'abcd'), throwsArgumentError);
      expect(() => KprpcChannelCrypto(keyHex: 'g' * 64), throwsArgumentError);
    });

    test('a fresh random IV is used per message', () {
      final random = ScriptedRandom(['00000000000000000000000000000001', '00000000000000000000000000000002']);
      final crypto = KprpcChannelCrypto(keyHex: keyHex, random: random.draw);
      final first = crypto.encrypt('same');
      final second = crypto.encrypt('same');
      expect(first.iv, isNot(second.iv));
      expect(first.message, isNot(second.message));
      expect(random.unused, 0);
    });

    test('the round trip works for multi-byte text', () {
      final random = ScriptedRandom(['0102030405060708090a0b0c0d0e0f10']);
      final crypto = KprpcChannelCrypto(keyHex: keyHex, random: random.draw);
      const text = '{"title":"Café – 日本語 🔑"}';
      final container = crypto.encrypt(text);
      expect(crypto.decrypt(container), text);
    });
  });

  group('constantTimeEquals', () {
    test('compares contents, not identity, and handles lengths', () {
      expect(constantTimeEquals([1, 2, 3], [1, 2, 3]), isTrue);
      expect(constantTimeEquals([1, 2, 3], [1, 2, 4]), isFalse);
      expect(constantTimeEquals([1, 2], [1, 2, 3]), isFalse);
      expect(constantTimeEquals(const <int>[], const <int>[]), isTrue);
    });
  });
}
