import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kprpc/passkeys/pkcs8_ec.dart';

import 'der_test_builder.dart';
import 'passkey_test_support.dart';

// Port of KeePassRPCTest/Pkcs8Tests.cs (spec 16.2, plan P2.4). The DER used by the negative cases is built by DerBuild,
// independently of the production writer. Same inputs, same expected outcomes.

// RFC 6979 A.2.5 key (shared with the signature tests).
const String _rfcDHex = 'C9AFA9D845BA75166B5C215767B1D6934E50C3DB36E89B127B8A622B120F6721';
const String _rfcXHex = '60FED4BA255A9D31C961EB74C6356D68C049B8923B61FA6CE669622E60F29FB6';
const String _rfcYHex = '7903FE1008B8BC99A41AE9E95628BC64F2F1B20C2D7E9F5177A3C294D4462299';

const String _ecPublicKeyContent = '2A8648CE3D0201';
const String _prime256v1Content = '2A8648CE3D030107';
const String _secp384r1Content = '2B81040022';
const String _secp256k1Content = '2B8104000A';
const String _rsaContent = '2A864886F70D010101';

final Uint8List _rfcD = hexBytes(_rfcDHex);
final Uint8List _rfcX = hexBytes(_rfcXHex);
final Uint8List _rfcY = hexBytes(_rfcYHex);

P256Key? _readPkcs8(Uint8List der) => Pkcs8Ec.tryReadPem(DerBuild.pem('PRIVATE KEY', der));

P256Key? _readSec1(Uint8List der) => Pkcs8Ec.tryReadPem(DerBuild.pem('EC PRIVATE KEY', der));

void _expectPkcs8Rejected(Uint8List der) {
  expect(_readPkcs8(der), isNull);
}

void _expectSec1Rejected(Uint8List der) {
  expect(_readSec1(der), isNull);
}

Uint8List _p256Order() => hexBytes('FFFFFFFF00000000FFFFFFFFFFFFFFFFBCE6FAADA7179E84F3B9CAC2FC632551');

// The public point of the scalar d, computed with pointycastle in the test.
({Uint8List x, Uint8List y}) _publicFor(BigInt d) {
  final q = Pkcs8Ec.domain.G * d;
  return (x: Pkcs8Ec.fixed32(q!.x!.toBigInteger()!), y: Pkcs8Ec.fixed32(q.y!.toBigInteger()!));
}

void main() {
  group('Pkcs8Ec writer', () {
    test('writer produces the exact 138-byte layout for a known scalar', () {
      // Hand-built from spec 14.4: 30 81 87 | 02 01 00 | 30 13 06 07 <ecPublicKey> 06 08 <prime256v1> |
      // 04 6D 30 6B 02 01 01 04 20 <d> A1 44 03 42 00 04 <x> <y>
      final expected =
          '308187'
          '020100'
          '3013'
          '0607'
          '$_ecPublicKeyContent'
          '0608'
          '$_prime256v1Content'
          '046D'
          '306B'
          '020101'
          '0420'
          '$_rfcDHex'
          'A144'
          '03420004'
          '$_rfcXHex'
          '$_rfcYHex';

      final der = Pkcs8Ec.encodePkcs8(_rfcD, _rfcX, _rfcY);

      expect(der.length, 138);
      expect(toHex(der), expected.toLowerCase());
    });

    test('PEM uses the Botan layout with 64-character lines', () {
      final pem = Pkcs8Ec.writePkcs8Pem(_rfcD, _rfcX, _rfcY);
      final lines = pem.split('\n');

      expect(pem.endsWith('\n'), isTrue);
      expect(lines[0], '-----BEGIN PRIVATE KEY-----');
      expect(lines[1].length, 64);
      expect(lines[2].length, 64);
      expect(lines[3].length, 56);
      expect(lines[4], '-----END PRIVATE KEY-----');
      expect(lines.length, 6, reason: 'header, three body lines, footer, and the empty piece after the trailing LF');
      expect(base64.decode(lines[1] + lines[2] + lines[3]), Pkcs8Ec.encodePkcs8(_rfcD, _rfcX, _rfcY));
    });

    test('reader round-trips writer output', () {
      final key = Pkcs8Ec.tryReadPem(Pkcs8Ec.writePkcs8Pem(_rfcD, _rfcX, _rfcY));

      expect(key, isNotNull);
      expect(key!.d, equals(_rfcD));
      expect(key.x, equals(_rfcX));
      expect(key.y, equals(_rfcY));
    });

    test('wipe zeroes the scalar', () {
      final key = Pkcs8Ec.tryReadPem(Pkcs8Ec.writePkcs8Pem(_rfcD, _rfcX, _rfcY))!;

      key.wipe();

      expect(key.d, equals(Uint8List(32)));
    });

    test('encodePkcs8 rejects coordinates that are not 32 bytes', () {
      expect(() => Pkcs8Ec.encodePkcs8(Uint8List(31), _rfcX, _rfcY), throwsArgumentError);
      expect(() => Pkcs8Ec.encodePkcs8(_rfcD, Uint8List(33), _rfcY), throwsArgumentError);
      expect(() => Pkcs8Ec.encodePkcs8(_rfcD, _rfcX, Uint8List(0)), throwsArgumentError);
    });
  });

  group('Pkcs8Ec reader accepts', () {
    test('SEC1 with parameters and public key', () {
      final der = DerBuild.sec1(_rfcD, DerBuild.curveParameters(_prime256v1Content), DerBuild.publicKey(_rfcX, _rfcY));

      final key = _readSec1(der);
      expect(key, isNotNull);
      expect(key!.d, equals(_rfcD));
      expect(key.x, equals(_rfcX));
      expect(key.y, equals(_rfcY));
    });

    test('SEC1 without optional fields, deriving the public key', () {
      final key = _readSec1(DerBuild.sec1(_rfcD, null, null));

      expect(key, isNotNull);
      expect(key!.x, equals(_rfcX));
      expect(key.y, equals(_rfcY));
    });

    test('PKCS#8 without a public key', () {
      final key = _readPkcs8(DerBuild.pkcs8(DerBuild.sec1(_rfcD, null, null)));

      expect(key, isNotNull);
      expect(key!.d, equals(_rfcD));
      expect(key.x, equals(_rfcX));
    });

    test('PKCS#8 with inner parameters and public key', () {
      final der = DerBuild.pkcs8(
        DerBuild.sec1(_rfcD, DerBuild.curveParameters(_prime256v1Content), DerBuild.publicKey(_rfcX, _rfcY)),
      );

      final key = _readPkcs8(der);
      expect(key, isNotNull);
      expect(key!.y, equals(_rfcY));
    });

    test('CRLF line endings', () {
      final pem = Pkcs8Ec.writePkcs8Pem(_rfcD, _rfcX, _rfcY).replaceAll('\n', '\r\n');

      final key = Pkcs8Ec.tryReadPem(pem);
      expect(key, isNotNull);
      expect(key!.x, equals(_rfcX));
    });

    test('a 31-byte scalar is left-padded to 32 bytes', () {
      final d31 = Uint8List.fromList(List<int>.generate(31, (i) => i + 1));
      final pub = _publicFor(Pkcs8Ec.bigIntFromBytes(d31));
      final der = DerBuild.pkcs8(
        DerBuild.sec1(d31, DerBuild.curveParameters(_prime256v1Content), DerBuild.publicKey(pub.x, pub.y)),
      );

      final key = _readPkcs8(der);
      expect(key, isNotNull);
      expect(key!.d.length, 32);
      expect(key.d[0], 0);
      expect(key.d[1], 1);
      expect(key.x, equals(pub.x));
    });

    test('a 1-byte scalar is left-padded to 32 bytes', () {
      final d1 = Uint8List.fromList([0x02]);
      final pub = _publicFor(BigInt.two);

      final key = _readSec1(DerBuild.sec1(d1, null, DerBuild.publicKey(pub.x, pub.y)));

      expect(key, isNotNull);
      final expected = Uint8List(32)..[31] = 0x02;
      expect(key!.d, equals(expected));
      expect(key.x, equals(pub.x));
    });
  });

  group('Pkcs8Ec reader rejects', () {
    test('a public key that does not equal d·G', () {
      final pub = _publicFor(BigInt.two);
      _expectSec1Rejected(
        DerBuild.sec1(_rfcD, DerBuild.curveParameters(_prime256v1Content), DerBuild.publicKey(pub.x, pub.y)),
      );
    });

    test('a compressed public key', () {
      final compressed = DerBuild.element(0xA1, [
        DerBuild.element(0x03, [
          [0x00, 0x02],
          _rfcX,
        ]),
      ]);

      _expectSec1Rejected(DerBuild.sec1(_rfcD, null, compressed));
    });

    test('a zero scalar', () {
      _expectSec1Rejected(DerBuild.sec1(Uint8List.fromList([0x00]), null, null));
      _expectSec1Rejected(DerBuild.sec1(Uint8List(32), null, null));
      _expectPkcs8Rejected(DerBuild.pkcs8(DerBuild.sec1(Uint8List(32), null, null)));
    });

    test('a scalar equal to the group order', () {
      final n = _p256Order();

      _expectSec1Rejected(DerBuild.sec1(n, null, null));
      _expectPkcs8Rejected(DerBuild.pkcs8(DerBuild.sec1(n, null, null)));
    });

    test('a scalar above the group order', () {
      final above = _p256Order()..[31] = _p256Order()[31] + 1;

      _expectSec1Rejected(DerBuild.sec1(above, null, null));
    });

    test('a scalar longer than 32 bytes', () {
      final longer = Uint8List(33)..[32] = 0x01;

      _expectSec1Rejected(DerBuild.sec1(longer, null, null));
    });

    test('an empty scalar', () {
      _expectSec1Rejected(DerBuild.sec1(Uint8List(0), null, null));
    });

    test('secp384r1 in PKCS#8 and SEC1', () {
      final sec1 = DerBuild.sec1(_rfcD, null, null);
      _expectPkcs8Rejected(
        DerBuild.pkcs8Raw(
          DerBuild.element(0x06, [hexBytes(_ecPublicKeyContent)]),
          DerBuild.element(0x06, [hexBytes(_secp384r1Content)]),
          sec1,
        ),
      );
      _expectSec1Rejected(DerBuild.sec1(_rfcD, DerBuild.curveParameters(_secp384r1Content), null));
    });

    test('secp256k1 in PKCS#8 and SEC1', () {
      _expectPkcs8Rejected(
        DerBuild.pkcs8Raw(
          DerBuild.element(0x06, [hexBytes(_ecPublicKeyContent)]),
          DerBuild.element(0x06, [hexBytes(_secp256k1Content)]),
          DerBuild.sec1(_rfcD, null, null),
        ),
      );
      _expectSec1Rejected(DerBuild.sec1(_rfcD, DerBuild.curveParameters(_secp256k1Content), null));
    });

    test('explicit curve parameters', () {
      final explicitParams = DerBuild.element(0x30, [
        DerBuild.integer(1),
        DerBuild.element(0x30, [
          DerBuild.element(0x04, [
            [0x01],
          ]),
        ]),
      ]);

      _expectPkcs8Rejected(
        DerBuild.pkcs8Raw(
          DerBuild.element(0x06, [hexBytes(_ecPublicKeyContent)]),
          explicitParams,
          DerBuild.sec1(_rfcD, null, null),
        ),
      );
      _expectSec1Rejected(DerBuild.sec1(_rfcD, DerBuild.element(0xA0, [explicitParams]), null));
    });

    test('non-EC key types', () {
      final sec1 = DerBuild.sec1(_rfcD, null, null);
      _expectPkcs8Rejected(
        DerBuild.pkcs8Raw(DerBuild.element(0x06, [hexBytes(_rsaContent)]), DerBuild.element(0x05), sec1),
      );
      _expectPkcs8Rejected(DerBuild.pkcs8Raw(DerBuild.element(0x06, [hexBytes('2B6570')]), null, sec1));
    });

    test('trailing data', () {
      final der = DerBuild.pkcs8(DerBuild.sec1(_rfcD, null, null));
      _expectPkcs8Rejected(
        DerBuild.concat([
          der,
          [0x00],
        ]),
      );

      _expectSec1Rejected(
        DerBuild.concat([
          DerBuild.sec1(_rfcD, null, null),
          [0x00],
        ]),
      );
    });

    test('an extra child in SEC1', () {
      _expectSec1Rejected(
        DerBuild.element(0x30, [
          DerBuild.integer(1),
          DerBuild.element(0x04, [_rfcD]),
          DerBuild.integer(1),
        ]),
      );
    });

    test('every truncation of the PKCS#8 DER', () {
      final der = Pkcs8Ec.encodePkcs8(_rfcD, _rfcX, _rfcY);

      for (var length = 0; length < der.length; length++) {
        _expectPkcs8Rejected(Uint8List.sublistView(der, 0, length));
      }
    });

    test('an overlong length', () {
      final der = Pkcs8Ec.encodePkcs8(_rfcD, _rfcX, _rfcY);
      der[2] = der[2] + 1;

      _expectPkcs8Rejected(der);
    });

    test('a non-minimal length encoding (30 82 00 87)', () {
      final der = Pkcs8Ec.encodePkcs8(_rfcD, _rfcX, _rfcY);
      // Replace 30 81 87 with the same length in a non-minimal two-byte form.
      final nonMinimal = DerBuild.concat([
        [0x30, 0x82, 0x00, 0x87],
        DerBuild.slice(der, 3),
      ]);

      _expectPkcs8Rejected(nonMinimal);
    });

    test('an indefinite length', () {
      final der = Pkcs8Ec.encodePkcs8(_rfcD, _rfcX, _rfcY);
      final indefinite = DerBuild.concat([
        [0x30, 0x80],
        DerBuild.slice(der, 2),
        [0x00, 0x00],
      ]);

      _expectPkcs8Rejected(indefinite);
    });

    test('an encrypted PKCS#8 PEM', () {
      final pem = DerBuild.pem('ENCRYPTED PRIVATE KEY', Pkcs8Ec.encodePkcs8(_rfcD, _rfcX, _rfcY));

      expect(Pkcs8Ec.tryReadPem(pem), isNull);
    });

    test('an encrypted SEC1 PEM with Proc-Type headers', () {
      final pem =
          '-----BEGIN EC PRIVATE KEY-----\n'
          'Proc-Type: 4,ENCRYPTED\n'
          'DEK-Info: AES-128-CBC,00112233445566778899AABBCCDDEEFF\n\n'
          '${base64.encode(DerBuild.sec1(_rfcD, null, null))}\n'
          '-----END EC PRIVATE KEY-----\n';

      expect(Pkcs8Ec.tryReadPem(pem), isNull);
    });

    test('malformed PEM layout', () {
      final body = base64.encode(Pkcs8Ec.encodePkcs8(_rfcD, _rfcX, _rfcY));

      expect(Pkcs8Ec.tryReadPem('junk\n-----BEGIN PRIVATE KEY-----\n$body\n-----END PRIVATE KEY-----\n'), isNull);
      expect(Pkcs8Ec.tryReadPem('-----BEGIN PRIVATE KEY-----\n$body\n-----END EC PRIVATE KEY-----\n'), isNull);
      expect(Pkcs8Ec.tryReadPem('-----BEGIN private key-----\n$body\n-----END private key-----\n'), isNull);
      expect(
        Pkcs8Ec.tryReadPem(
          '-----BEGIN PRIVATE KEY-----\n${body.substring(0, body.length - 1)}!\n-----END PRIVATE KEY-----\n',
        ),
        isNull,
      );
      expect(
        Pkcs8Ec.tryReadPem(
          '-----BEGIN PRIVATE KEY-----\n${body.substring(0, body.length - 1)}\n-----END PRIVATE KEY-----\n',
        ),
        isNull,
      );
      expect(
        Pkcs8Ec.tryReadPem(
          '-----BEGIN PRIVATE KEY-----\n$body\n-----END PRIVATE KEY-----\n'
          '-----BEGIN PRIVATE KEY-----\n$body\n-----END PRIVATE KEY-----\n',
        ),
        isNull,
      );
    });

    test('a wrong version', () {
      final sec1 = DerBuild.sec1(_rfcD, null, null);
      _expectPkcs8Rejected(
        DerBuild.element(0x30, [
          DerBuild.integer(1),
          DerBuild.element(0x30, [
            DerBuild.element(0x06, [hexBytes(_ecPublicKeyContent)]),
            DerBuild.element(0x06, [hexBytes(_prime256v1Content)]),
          ]),
          DerBuild.element(0x04, [sec1]),
        ]),
      );
      _expectSec1Rejected(
        DerBuild.element(0x30, [
          DerBuild.integer(0),
          DerBuild.element(0x04, [_rfcD]),
        ]),
      );
    });

    test('PKCS#8 with attributes', () {
      final der = DerBuild.element(0x30, [
        DerBuild.integer(0),
        DerBuild.element(0x30, [
          DerBuild.element(0x06, [hexBytes(_ecPublicKeyContent)]),
          DerBuild.element(0x06, [hexBytes(_prime256v1Content)]),
        ]),
        DerBuild.element(0x04, [DerBuild.sec1(_rfcD, null, null)]),
        DerBuild.element(0xA0, [DerBuild.integer(1)]),
      ]);

      _expectPkcs8Rejected(der);
    });

    test('garbage, empty and null input gives no key and no exception', () {
      final inputs = <String?>[
        null,
        '',
        '   ',
        'not a key',
        '-----BEGIN PRIVATE KEY-----\n-----END PRIVATE KEY-----\n',
        '-----BEGIN PRIVATE KEY-----\nAAAA\n-----END PRIVATE KEY-----\n',
      ];
      for (final input in inputs) {
        expect(() => Pkcs8Ec.tryReadPem(input), returnsNormally);
        expect(Pkcs8Ec.tryReadPem(input), isNull);
      }
    });

    test('single-byte corruption never throws', () {
      final der = Pkcs8Ec.encodePkcs8(_rfcD, _rfcX, _rfcY);
      // Every byte on the VM. The browser samples every 16th byte: a corruption that gets past the DER checks makes the reader
      // do a point multiplication, which takes about 2 s in dart2js.
      final stride = kIsWeb ? 16 : 1;

      for (var i = 0; i < der.length; i += stride) {
        for (final replacement in [0x00, 0x01, 0x30, 0x80, 0xFF]) {
          final corrupted = Uint8List.fromList(der)..[i] = replacement;
          expect(() => Pkcs8Ec.tryReadPem(DerBuild.pem('PRIVATE KEY', corrupted)), returnsNormally);
        }
      }
    });

    test('a point that is not on the curve is rejected when given as the public key', () {
      final badY = Uint8List.fromList(_rfcY)..[31] = _rfcY[31] ^ 0x01;

      _expectSec1Rejected(DerBuild.sec1(_rfcD, null, DerBuild.publicKey(_rfcX, badY)));
    });
  });
}
