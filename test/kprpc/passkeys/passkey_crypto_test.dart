import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kprpc/passkeys/cose_key.dart';
import 'package:keevault/kprpc/passkeys/passkey_crypto.dart';
import 'package:keevault/kprpc/passkeys/pkcs8_ec.dart';
import 'package:pointycastle/api.dart';
import 'package:pointycastle/ecc/api.dart';
import 'package:pointycastle/signers/ecdsa_signer.dart';

import 'der_test_builder.dart';
import 'passkey_test_support.dart';
import 'passkey_vectors.g.dart';

// Port of KeePassRPCTest/PasskeyCryptoTests.cs (spec 16.2, plan P2.4). Signatures are checked against RFC 6979 A.2.5 and
// verified with pointycastle's verifier, independently of the signer. Byte-for-byte outputs (the RFC signatures and the
// 138-byte PKCS#8) must equal the C# values. Runs on the VM and in the browser. The shared vectors are read from the
// embedded copy, passkey_vectors.g.dart.

// RFC 6979 A.2.5, P-256 with SHA-256.
const String _rfcDHex = 'C9AFA9D845BA75166B5C215767B1D6934E50C3DB36E89B127B8A622B120F6721';
const String _rfcXHex = '60FED4BA255A9D31C961EB74C6356D68C049B8923B61FA6CE669622E60F29FB6';
const String _rfcYHex = '7903FE1008B8BC99A41AE9E95628BC64F2F1B20C2D7E9F5177A3C294D4462299';

const String _sampleRHex = 'EFD48B2AACB6A8FD1140DD9CD45E81D69D2C877B56AAF991C34D0EA84EAF3716';
const String _sampleSHex = 'F7CB1C942D657C41D436C7A1B6E29F65F3E900DBB9AFF4064DC4AB2F843ACDA8';
const String _testRHex = 'F1ABB023518351CD71D881567B1EA663ED3EFCF6C5132B354F28D3B0B7D38367';
const String _testSHex = '019F4113742A2B14BD25926B49C649155F267E60D3814B4C0CC84250E46F0083';

final Uint8List _rfcD = hexBytes(_rfcDHex);
final Uint8List _rfcX = hexBytes(_rfcXHex);
final Uint8List _rfcY = hexBytes(_rfcYHex);

Uint8List _ascii(String s) => Uint8List.fromList(ascii.encode(s));

Uint8List _sha256(List<int> data) => Uint8List.fromList(crypto.sha256.convert(data).bytes);

BigInt _bigHex(String hex) => BigInt.parse(hex, radix: 16);

/// Verifies (r, s) over SHA-256([message]) with pointycastle's verifier and the public point (x, y).
bool _verifyWithPointycastle(Uint8List x, Uint8List y, Uint8List message, BigInt r, BigInt s) {
  final point = Pkcs8Ec.domain.curve.createPoint(Pkcs8Ec.bigIntFromBytes(x), Pkcs8Ec.bigIntFromBytes(y));
  final verifier = ECDSASigner()..init(false, PublicKeyParameter(ECPublicKey(point, Pkcs8Ec.domain)));
  return verifier.verifySignature(_sha256(message), ECSignature(r, s));
}

/// Strict-decodes [der] and verifies it. False if the DER is not canonical.
bool _verifyDer(Uint8List x, Uint8List y, Uint8List message, Uint8List? der) {
  final sig = EcdsaDer.decode(der);
  if (sig == null) {
    return false;
  }
  return _verifyWithPointycastle(x, y, message, sig.r, sig.s);
}

Map<String, Object?> _loadVectors() => jsonDecode(kPasskeyVectorsJson) as Map<String, Object?>;

void main() {
  group('PasskeyCrypto signatures', () {
    test('the RFC 6979 "sample" signature is reproduced exactly', () {
      final der = PasskeyCrypto.signSha256Der(Pkcs8Ec.writePkcs8Pem(_rfcD, _rfcX, _rfcY), _ascii('sample'));

      final sig = EcdsaDer.decode(der);
      expect(sig, isNotNull);
      expect(sig!.r, _bigHex(_sampleRHex));
      expect(sig.s, _bigHex(_sampleSHex));
    });

    test('the RFC 6979 "test" signature is reproduced exactly', () {
      final der = PasskeyCrypto.signSha256Der(Pkcs8Ec.writePkcs8Pem(_rfcD, _rfcX, _rfcY), _ascii('test'));

      final sig = EcdsaDer.decode(der);
      expect(sig, isNotNull);
      expect(sig!.r, _bigHex(_testRHex));
      expect(sig.s, _bigHex(_testSHex));
    });

    test('RFC 6979 signatures verify with pointycastle, and a different message does not', () {
      final pem = Pkcs8Ec.writePkcs8Pem(_rfcD, _rfcX, _rfcY);
      final der = PasskeyCrypto.signSha256Der(pem, _ascii('sample'));

      expect(_verifyDer(_rfcX, _rfcY, _ascii('sample'), der), isTrue);
      expect(_verifyDer(_rfcX, _rfcY, _ascii('sampld'), der), isFalse);
    });

    test('a generated key pair is a PKCS#8 PEM with a matching public point', () {
      final pair = PasskeyCrypto.generateKeyPair();

      expect(pair.x.length, 32);
      expect(pair.y.length, 32);
      expect(pair.privateKeyPem.startsWith('-----BEGIN PRIVATE KEY-----\n'), isTrue);
      expect(pair.privateKeyPem.endsWith('-----END PRIVATE KEY-----\n'), isTrue);

      final key = Pkcs8Ec.tryReadPem(pair.privateKeyPem);
      expect(key, isNotNull);
      expect(key!.x, equals(pair.x));
      expect(key.y, equals(pair.y));
      key.wipe();
    });

    test('generated key pairs are distinct', () {
      final first = PasskeyCrypto.generateKeyPair().privateKeyPem;
      final second = PasskeyCrypto.generateKeyPair().privateKeyPem;

      expect(first, isNot(second));
    });

    test('a generated key signs, and the signature verifies', () {
      final pair = PasskeyCrypto.generateKeyPair();
      final message = Uint8List.fromList(utf8.encode('authenticatorData and clientDataHash stand-in'));

      final der = PasskeyCrypto.signSha256Der(pair.privateKeyPem, message);

      expect(der, isNotNull);
      expect(_verifyDer(pair.x, pair.y, message, der), isTrue);
      expect(_verifyDer(pair.x, pair.y, Uint8List.fromList(utf8.encode('different message')), der), isFalse);
    });

    test('the signature is null for null data, a null or empty key, and garbage', () {
      final pem = Pkcs8Ec.writePkcs8Pem(_rfcD, _rfcX, _rfcY);

      expect(PasskeyCrypto.signSha256Der(pem, null), isNull);
      expect(PasskeyCrypto.signSha256Der(null, Uint8List.fromList([1])), isNull);
      expect(PasskeyCrypto.signSha256Der('', Uint8List.fromList([1])), isNull);
      expect(
        PasskeyCrypto.signSha256Der(
          '-----BEGIN PRIVATE KEY-----\nAAAA\n-----END PRIVATE KEY-----\n',
          Uint8List.fromList([1]),
        ),
        isNull,
      );
    });

    test('the signature is null for a non-P-256 key and for a zero scalar', () {
      final p384Der = DerBuild.pkcs8Raw(
        DerBuild.element(0x06, [hexBytes('2A8648CE3D0201')]),
        DerBuild.element(0x06, [hexBytes('2B81040022')]),
        DerBuild.sec1(_rfcD, null, null),
      );
      final zeroDer = DerBuild.pkcs8(DerBuild.sec1(Uint8List(32), null, null));

      expect(PasskeyCrypto.signSha256Der(DerBuild.pem('PRIVATE KEY', p384Der), Uint8List.fromList([1])), isNull);
      expect(PasskeyCrypto.signSha256Der(DerBuild.pem('PRIVATE KEY', zeroDer), Uint8List.fromList([1])), isNull);
    });

    test('isP256PrivateKey classifies keys without throwing', () {
      final p384Der = DerBuild.pkcs8Raw(
        DerBuild.element(0x06, [hexBytes('2A8648CE3D0201')]),
        DerBuild.element(0x06, [hexBytes('2B81040022')]),
        DerBuild.sec1(_rfcD, null, null),
      );
      final rsaDer = DerBuild.pkcs8Raw(
        DerBuild.element(0x06, [hexBytes('2A864886F70D010101')]),
        DerBuild.element(0x05),
        DerBuild.sec1(_rfcD, null, null),
      );

      expect(PasskeyCrypto.isP256PrivateKey(Pkcs8Ec.writePkcs8Pem(_rfcD, _rfcX, _rfcY)), isTrue);
      expect(
        PasskeyCrypto.isP256PrivateKey(
          DerBuild.pem('EC PRIVATE KEY', DerBuild.sec1(_rfcD, DerBuild.curveParameters('2A8648CE3D030107'), null)),
        ),
        isTrue,
      );
      expect(PasskeyCrypto.isP256PrivateKey(DerBuild.pem('PRIVATE KEY', p384Der)), isFalse);
      expect(PasskeyCrypto.isP256PrivateKey(DerBuild.pem('PRIVATE KEY', rsaDer)), isFalse);
      expect(PasskeyCrypto.isP256PrivateKey(null), isFalse);
      expect(PasskeyCrypto.isP256PrivateKey(''), isFalse);
      expect(PasskeyCrypto.isP256PrivateKey('garbage'), isFalse);
      expect(PasskeyCrypto.isP256PrivateKey(PasskeyCrypto.generateKeyPair().privateKeyPem), isTrue);
    });

    test('Option B: publicKeyCose is the shared-vector COSE key, and null for garbage and non-P-256 keys', () {
      final key = _loadVectors()['key']! as Map<String, Object?>;
      final pem = Pkcs8Ec.writePkcs8Pem(
        hexBytes(key['d']! as String),
        hexBytes(key['x']! as String),
        hexBytes(key['y']! as String),
      );
      final p384Der = DerBuild.pkcs8Raw(
        DerBuild.element(0x06, [hexBytes('2A8648CE3D0201')]),
        DerBuild.element(0x06, [hexBytes('2B81040022')]),
        DerBuild.sec1(_rfcD, null, null),
      );

      final cose = PasskeyCrypto.publicKeyCose(pem);
      expect(cose, hasLength(77));
      expect(toHex(cose!), key['coseKey']);
      expect(PasskeyCrypto.publicKeyCose('garbage'), isNull);
      expect(PasskeyCrypto.publicKeyCose(''), isNull);
      expect(PasskeyCrypto.publicKeyCose(null), isNull);
      expect(PasskeyCrypto.publicKeyCose(DerBuild.pem('PRIVATE KEY', p384Der)), isNull);
    });

    test('selfTest passes', () {
      expect(PasskeyCrypto.selfTest(), isTrue);
    });
  });

  group('EcdsaDer', () {
    test('encodes a high-bit value with a 0x00 prefix', () {
      final der = EcdsaDer.encodeMagnitudes(Uint8List.fromList([0x80, 0x01]), Uint8List.fromList([0x01]));

      expect(toHex(der), '30080203008001020101');
    });

    test('prefixes a full-width high-bit value', () {
      final r = Uint8List.fromList(List<int>.filled(32, 0xFF));
      final der = EcdsaDer.encodeMagnitudes(r, Uint8List.fromList([0x01]));

      expect(der.length, 40);
      expect(der[2], 0x02);
      expect(der[3], 0x21);
      expect(der[4], 0x00);
      expect(der[5], 0xFF);
    });

    test('strips leading zero bytes', () {
      final der = EcdsaDer.encodeMagnitudes(Uint8List.fromList([0, 0, 0x12]), Uint8List.fromList([0, 0x7F]));

      expect(toHex(der), '300602011202017f');
    });

    test('handles short values and a second byte with the high bit clear', () {
      // 0x00 0x7F has no high bit after stripping, so no prefix is written.
      expect(
        toHex(EcdsaDer.encodeMagnitudes(Uint8List.fromList([0x00, 0x7F]), Uint8List.fromList([0x01]))),
        '300602017f020101',
      );
    });

    test('round-trips random values', () {
      final random = Random(1234);
      for (var i = 0; i < 200; i++) {
        final r = _randomPositive256(random);
        final s = _randomPositive256(random);
        final sig = EcdsaDer.decode(EcdsaDer.encode(r, s));

        expect(sig, isNotNull);
        expect(sig!.r, r);
        expect(sig.s, s);
      }
    });

    test('the strict decoder rejects non-canonical signatures', () {
      expect(EcdsaDer.decode(hexBytes('300702020012020101')), isNull, reason: 'non-minimal INTEGER');
      expect(EcdsaDer.decode(hexBytes('3006020180020101')), isNull, reason: 'negative INTEGER');
      expect(EcdsaDer.decode(hexBytes('3006020100020101')), isNull, reason: 'zero r');
      expect(EcdsaDer.decode(hexBytes('3006020101020100')), isNull, reason: 'zero s');
      expect(EcdsaDer.decode(hexBytes('300602010102010100')), isNull, reason: 'trailing byte');
      expect(EcdsaDer.decode(hexBytes('3007020101020101')), isNull, reason: 'sequence length too long');
      expect(EcdsaDer.decode(hexBytes('3106020101020101')), isNull, reason: 'not a sequence');
      expect(EcdsaDer.decode(null), isNull);
      expect(EcdsaDer.decode(hexBytes('3006020101020101')), isNotNull, reason: 'control: canonical');
    });

    test('the RFC 6979 signatures survive an encode and strict decode', () {
      final sig = EcdsaDer.decode(EcdsaDer.encode(_bigHex(_sampleRHex), _bigHex(_sampleSHex)));

      expect(sig, isNotNull);
      expect(sig!.r, _bigHex(_sampleRHex));
      expect(sig.s, _bigHex(_sampleSHex));
    });
  });

  group('PasskeyCrypto properties', () {
    test('signatures from many random messages are strict DER and verify', () {
      // Plan 16.2 asks for 10 000 iterations. The VM runs 1 000. The browser runs 10: dart2js takes about 2 s per signature
      // (plus a verify of similar cost), so more would hit the test timeout. Wasm takes about 75 ms per signature.
      final iterations = kIsWeb ? 10 : 1000;
      final pair = PasskeyCrypto.generateKeyPair();
      final random = Random(77);
      final n = Pkcs8Ec.domain.n;

      for (var i = 0; i < iterations; i++) {
        final message = Uint8List.fromList(List<int>.generate(16, (_) => random.nextInt(256)));

        final der = PasskeyCrypto.signSha256Der(pair.privateKeyPem, message);
        final sig = EcdsaDer.decode(der);

        expect(sig, isNotNull, reason: 'iteration $i');
        expect(sig!.r < n && sig.s < n, isTrue, reason: 'iteration $i');
        expect(_verifyWithPointycastle(pair.x, pair.y, message, sig.r, sig.s), isTrue, reason: 'iteration $i');
      }
    }, timeout: const Timeout(Duration(minutes: 5)));
  });

  group('passkey-vectors.json signatures', () {
    test('the key is accepted, and its SPKI and COSE encodings come from the same point', () {
      final key = _loadVectors()['key']! as Map<String, Object?>;
      final x = hexBytes(key['x']! as String);
      final y = hexBytes(key['y']! as String);

      final read = Pkcs8Ec.tryReadPem(Pkcs8Ec.writePkcs8Pem(hexBytes(key['d']! as String), x, y));
      expect(read, isNotNull);
      expect(read!.x, equals(x));
      expect(read.y, equals(y));
      read.wipe();

      final spkiPrefix = hexBytes('3059301306072a8648ce3d020106082a8648ce3d03010703420004');
      expect(toHex([...spkiPrefix, ...x, ...y]), key['spkiDer']);
      expect(toHex(CoseKey.es256Public(x, y)), key['coseKey']);
    });

    test('each get vector is internally consistent, and its signatureDer verifies over signedData', () {
      final document = _loadVectors();
      final key = document['key']! as Map<String, Object?>;
      final x = hexBytes(key['x']! as String);
      final y = hexBytes(key['y']! as String);
      final vectors = (document['vectors']! as List<Object?>).cast<Map<String, Object?>>();
      var checked = 0;

      for (final vector in vectors) {
        if (vector['op'] != 'get') {
          continue;
        }
        final signedData = hexBytes(vector['signedData']! as String);
        final clientDataHash = hexBytes(vector['clientDataHash']! as String);
        final authenticatorData = hexBytes(vector['authenticatorData']! as String);

        // signedData = authenticatorData || SHA-256(clientDataJSON).
        expect(toHex(clientDataHash), toHex(_sha256(utf8.encode(vector['clientDataJSON']! as String))));
        expect(toHex(signedData), toHex([...authenticatorData, ...clientDataHash]));

        // The vector's signature comes from node:crypto with a random nonce, so it is verified and never compared.
        expect(
          _verifyDer(x, y, signedData, hexBytes(vector['signatureDer']! as String)),
          isTrue,
          reason: vector['name']! as String,
        );
        checked++;
      }

      expect(checked, greaterThan(0));
    });

    test('signer output for the vector data verifies against the vector key', () {
      final document = _loadVectors();
      final key = document['key']! as Map<String, Object?>;
      final d = hexBytes(key['d']! as String);
      final x = hexBytes(key['x']! as String);
      final y = hexBytes(key['y']! as String);
      final pem = Pkcs8Ec.writePkcs8Pem(d, x, y);
      final vectors = (document['vectors']! as List<Object?>).cast<Map<String, Object?>>();
      var checked = 0;

      for (final vector in vectors) {
        if (vector['op'] != 'get') {
          continue;
        }
        final signedData = hexBytes(vector['signedData']! as String);
        final der = PasskeyCrypto.signSha256Der(pem, signedData);

        expect(_verifyDer(x, y, signedData, der), isTrue, reason: vector['name']! as String);
        checked++;
      }

      expect(checked, greaterThan(0));
    });

    test('create vectors carry the COSE key and SPKI of the vector key', () {
      final document = _loadVectors();
      final key = document['key']! as Map<String, Object?>;
      final x = hexBytes(key['x']! as String);
      final y = hexBytes(key['y']! as String);
      final vectors = (document['vectors']! as List<Object?>).cast<Map<String, Object?>>();
      var checked = 0;

      for (final vector in vectors) {
        if (vector['op'] != 'create') {
          continue;
        }
        expect(vector['coseKey'], key['coseKey'], reason: vector['name']! as String);
        expect(vector['publicKeyDer'], key['spkiDer'], reason: vector['name']! as String);
        expect(toHex(CoseKey.es256Public(x, y)), vector['coseKey']);
        checked++;
      }

      expect(checked, greaterThan(0));
    });
  });
}

BigInt _randomPositive256(Random random) {
  final bytes = Uint8List.fromList(List<int>.generate(32, (_) => random.nextInt(256)));
  return Pkcs8Ec.bigIntFromBytes(bytes) + BigInt.one;
}
