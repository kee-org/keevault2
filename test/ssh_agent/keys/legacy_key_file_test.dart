import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/keys/der.dart';
import 'package:keevault/ssh_agent/keys/key_file.dart';

// Rejections and edge cases of the PEM, PKCS#8 and PPK readers, and the strict DER reader. The fixtures are the
// manifest vectors, edited in memory. Native Argon2 is not needed: the cap tests fail before any Argon2 runs.

const _passphrase = 'correct horse';

final List<Map<String, dynamic>> _entries =
    (jsonDecode(File('test/ssh_agent/vectors/manifest.json').readAsStringSync())['files'] as List)
        .cast<Map<String, dynamic>>();

Uint8List _vector(String file) => File('test/ssh_agent/vectors/$file').readAsBytesSync();

Uint8List _text(String text) => Uint8List.fromList(latin1.encode(text));

String _ppkText(String file) => latin1.decode(_vector(file));

/// Standard DER TLV with minimal length.
Uint8List _tlv(int tag, List<int> content) {
  final length = content.length;
  final header = length < 0x80
      ? [length]
      : length < 0x100
      ? [0x81, length]
      : [0x82, length >> 8, length & 0xff];
  return Uint8List.fromList([tag, ...header, ...content]);
}

Uint8List _oid(List<int> encoded) => _tlv(0x06, encoded);

/// A PKCS#8 EncryptedPrivateKeyInfo with PBES2 (PBKDF2 HMAC-SHA256, AES-256-CBC) around [data], as PEM.
String _pbes2Pem({
  required int iterations,
  List<int> salt = const [1, 2, 3, 4, 5, 6, 7, 8],
  int? keyLength,
  List<int> iv = const [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15],
  Uint8List? data,
}) {
  final encryptedData = data ?? Uint8List(16);
  final iterBytes = [
    for (var shift = 24; shift >= 0; shift -= 8)
      if (iterations >> shift != 0 || shift == 0) (iterations >> shift) & 0xff,
  ];
  if (iterBytes.first >= 0x80) iterBytes.insert(0, 0);
  final kdfParams = _tlv(0x30, [
    ..._tlv(0x04, salt),
    ..._tlv(0x02, iterBytes),
    if (keyLength != null) ..._tlv(0x02, [keyLength]),
    ..._tlv(0x30, [
      ..._oid([0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x02, 0x09]),
      ..._tlv(0x05, []),
    ]),
  ]);
  final kdf = _tlv(0x30, [
    ..._oid([0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x05, 0x0c]),
    ...kdfParams,
  ]);
  final cipher = _tlv(0x30, [
    ..._oid([0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x01, 0x2a]),
    ..._tlv(0x04, iv),
  ]);
  final params = _tlv(0x30, [...kdf, ...cipher]);
  final scheme = _tlv(0x30, [
    ..._oid([0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x05, 0x0d]),
    ...params,
  ]);
  final body = _tlv(0x30, [...scheme, ..._tlv(0x04, encryptedData)]);
  final b64 = base64.encode(body);
  return '-----BEGIN ENCRYPTED PRIVATE KEY-----\n$b64\n-----END ENCRYPTED PRIVATE KEY-----\n';
}

void _expectInvalid(SshKeyParseResult result) => expect(result, isA<SshKeyInvalid>(), reason: result.toString());

void main() {
  group('strict DER reader', () {
    test('reads a definite-length SEQUENCE of INTEGERs and an OID', () {
      final reader = DerReader(
        _tlv(0x30, [
          ..._tlv(0x02, [0x05]),
          ..._tlv(0x02, [0x80]),
          ..._oid([0x2a, 0x86, 0x48]),
        ]),
      ).sequence();
      expect(reader.integer(), BigInt.from(5));
      expect(reader.integer(), BigInt.from(-128));
      expect(reader.oid(), '1.2.840');
    });

    test('rejects indefinite length, non-minimal length, and lengths past the data', () {
      expect(() => DerReader(Uint8List.fromList([0x30, 0x80, 0x00, 0x00])).readElement(), throwsA(isA<DerException>()));
      expect(
        () => DerReader(Uint8List.fromList([0x30, 0x81, 0x05, 0, 0, 0, 0, 0])).readElement(),
        throwsA(isA<DerException>()),
      );
      expect(() => DerReader(Uint8List.fromList([0x04, 0x05, 1, 2])).readElement(), throwsA(isA<DerException>()));
    });

    test('rejects non-minimal INTEGERs, empty INTEGERs and trailing data', () {
      expect(() => DerReader(_tlv(0x02, [0x00, 0x05])).integer(), throwsA(isA<DerException>()));
      expect(() => DerReader(_tlv(0x02, [0xff, 0x80])).integer(), throwsA(isA<DerException>()));
      expect(() => DerReader(_tlv(0x02, [])).integer(), throwsA(isA<DerException>()));
      final reader = DerReader(
        Uint8List.fromList([
          ..._tlv(0x02, [1]),
          0x00,
        ]),
      );
      reader.integer();
      expect(() => reader.expectEnd(), throwsA(isA<DerException>()));
    });

    test('rejects high tag numbers and malformed OIDs', () {
      expect(() => DerReader(Uint8List.fromList([0x1f, 0x01, 0x00])).readElement(), throwsA(isA<DerException>()));
      expect(() => DerReader(_oid([0x2a, 0x80, 0x01])).oid(), throwsA(isA<DerException>()));
      expect(() => DerReader(_oid([0x2a, 0x86])).oid(), throwsA(isA<DerException>()));
    });
  });

  group('legacy PEM', () {
    test('an encrypted PEM without a passphrase needs one; a wrong one is a wrong passphrase', () {
      final bytes = _vector('pem/rsa-2048_openssl-aes256.pem');
      expect(parseSshKeyFile(bytes), isA<SshKeyNeedsPassphrase>());
      expect(parseSshKeyFile(bytes, passphrase: ''), isA<SshKeyNeedsPassphrase>());
      expect(parseSshKeyFile(bytes, passphrase: 'wrong horse'), isA<SshKeyWrongPassphrase>());
    });

    test('an unsupported DEK cipher, a bad IV length and a bad Proc-Type are invalid', () {
      final text = _ppkText('pem/rsa-2048_openssl-aes256.pem');
      _expectInvalid(
        parseSshKeyFile(_text(text.replaceFirst('AES-256-CBC', 'CAMELLIA-256-CBC')), passphrase: _passphrase),
      );
      final iv = RegExp(r'DEK-Info: AES-256-CBC,([0-9A-F]+)').firstMatch(text)!.group(1)!;
      _expectInvalid(parseSshKeyFile(_text(text.replaceFirst(iv, iv.substring(0, 30))), passphrase: _passphrase));
      _expectInvalid(parseSshKeyFile(_text(text.replaceFirst('4,ENCRYPTED', '5,ENCRYPTED')), passphrase: _passphrase));
    });

    test('a DEK-Info without Proc-Type, or a Proc-Type without DEK-Info, is invalid', () {
      final text = _ppkText('pem/rsa-2048_openssl-aes256.pem');
      _expectInvalid(
        parseSshKeyFile(_text(text.replaceFirst('Proc-Type: 4,ENCRYPTED\n', '')), passphrase: _passphrase),
      );
      final noDek = text.replaceFirst(RegExp(r'DEK-Info: [^\n]*\n'), '');
      _expectInvalid(parseSshKeyFile(_text(noDek), passphrase: _passphrase));
    });

    test('an unencrypted PEM whose DER is damaged is invalid, not a wrong passphrase', () {
      final text = _ppkText('pem/rsa-2048_plain.pem');
      final lines = text.split('\n');
      final bodyStart = lines.indexWhere((l) => l.startsWith('MII'));
      lines[bodyStart] = 'AAAA${lines[bodyStart].substring(4)}';
      final result = parseSshKeyFile(_text(lines.join('\n')));
      _expectInvalid(result);
    });
  });

  group('legacy PEM ciphers the manifest does not cover (openssl output in test/ssh_agent/fixtures/pem)', () {
    final fingerprint = _entries.firstWhere((e) => e['file'] == 'pem/rsa-2048_plain.pem')['fingerprint'];
    for (final file in ['pem/rsa-2048_des3.pem', 'pem/rsa-2048_aes192.pem']) {
      test(file, () {
        final bytes = File('test/ssh_agent/fixtures/$file').readAsBytesSync();
        expect(parseSshKeyFile(bytes), isA<SshKeyNeedsPassphrase>());
        expect(parseSshKeyFile(bytes, passphrase: 'wrong horse'), isA<SshKeyWrongPassphrase>());
        final result = parseSshKeyFile(bytes, passphrase: _passphrase);
        expect(result, isA<SshKeyParsed>(), reason: result.toString());
        expect((result as SshKeyParsed).key.publicKey.fingerprintSha256(), fingerprint);
      });
    }
  });

  group('PKCS#8 encrypted (PBES2)', () {
    test('needs a passphrase, and a wrong one is a wrong passphrase', () {
      final bytes = _vector('pkcs8/rsa-2048_pbes2.pem');
      expect(parseSshKeyFile(bytes), isA<SshKeyNeedsPassphrase>());
      expect(parseSshKeyFile(bytes, passphrase: 'wrong horse'), isA<SshKeyWrongPassphrase>());
    });

    test('an iteration count above the cap is refused before PBKDF2 runs', () {
      final text = _pbes2Pem(iterations: 1000001);
      _expectInvalid(parseSshKeyFile(_text(text), passphrase: _passphrase));
      _expectInvalid(parseSshKeyFile(_text(_pbes2Pem(iterations: 0)), passphrase: _passphrase));
    });

    test('an empty salt, a bad IV, a bad key length and data that is not whole blocks are invalid', () {
      _expectInvalid(parseSshKeyFile(_text(_pbes2Pem(iterations: 1, salt: const [])), passphrase: _passphrase));
      _expectInvalid(parseSshKeyFile(_text(_pbes2Pem(iterations: 1, iv: const [1, 2])), passphrase: _passphrase));
      _expectInvalid(parseSshKeyFile(_text(_pbes2Pem(iterations: 1, keyLength: 16)), passphrase: _passphrase));
      _expectInvalid(parseSshKeyFile(_text(_pbes2Pem(iterations: 1, data: Uint8List(15))), passphrase: _passphrase));
    });

    test('garbage that decrypts to bad padding is a wrong passphrase, not invalid', () {
      // A random 16-byte block: almost always fails the PKCS#7 check.
      final result = parseSshKeyFile(
        _text(_pbes2Pem(iterations: 1, data: Uint8List.fromList(List.filled(16, 7)))),
        passphrase: _passphrase,
      );
      expect(result, isA<SshKeyWrongPassphrase>());
    });
  });

  group('PuTTY PPK', () {
    test('a v2 plain file with an edited comment fails the MAC', () {
      final text = _ppkText('ppk/ecdsa-256_v2_plain.ppk').replaceFirst('kee-vault-test-key', 'changed-comment');
      _expectInvalid(parseSshKeyFile(_text(text)));
    });

    test('a v2 encrypted file with a changed MAC is a wrong passphrase', () {
      final text = _ppkText('ppk/ecdsa-256_v2_encrypted.ppk');
      final mac = RegExp(r'Private-MAC: ([0-9a-f]+)').firstMatch(text)!.group(1)!;
      final flipped = mac.replaceRange(0, 1, mac[0] == '0' ? '1' : '0');
      final result = parseSshKeyFile(_text(text.replaceFirst(mac, flipped)), passphrase: _passphrase);
      expect(result, isA<SshKeyWrongPassphrase>());
    });

    test('a MAC of the wrong length is invalid', () {
      final text = _ppkText('ppk/rsa-2048_v3_plain.ppk');
      final mac = RegExp(r'Private-MAC: ([0-9a-f]+)').firstMatch(text)!.group(1)!;
      _expectInvalid(parseSshKeyFile(_text(text.replaceFirst(mac, mac.substring(0, 60)))));
    });

    test('Argon2 parameters above the caps are refused before Argon2 runs', () {
      final text = _ppkText('ppk/ecdsa-256_v3_argon2id.ppk');
      _expectInvalid(
        parseSshKeyFile(
          _text(text.replaceFirst('Argon2-Memory: 8192', 'Argon2-Memory: 2000000')),
          passphrase: _passphrase,
        ),
      );
      _expectInvalid(
        parseSshKeyFile(_text(text.replaceFirst('Argon2-Passes: 2', 'Argon2-Passes: 99')), passphrase: _passphrase),
      );
      _expectInvalid(
        parseSshKeyFile(
          _text(text.replaceFirst('Argon2-Parallelism: 1', 'Argon2-Parallelism: 0')),
          passphrase: _passphrase,
        ),
      );
    });

    test('a DSA PPK is an unsupported type', () {
      final text = _ppkText('ppk/rsa-2048_v2_plain.ppk').replaceFirst('ssh-rsa', 'ssh-dss');
      final result = parseSshKeyFile(_text(text));
      expect(result, isA<SshKeyUnsupportedType>());
      expect((result as SshKeyUnsupportedType).wireName, 'ssh-dss');
    });

    test('an encrypted v3 PPK needs a passphrase and reports async work when one is given', () {
      final bytes = _vector('ppk/ecdsa-256_v3_argon2i.ppk');
      expect(parseSshKeyFile(bytes), isA<SshKeyNeedsPassphrase>());
      expect(parseSshKeyFile(bytes, passphrase: _passphrase), isA<SshKeyNeedsAsync>());
    });
  });

  group('Ed25519 from PKCS#8 and PPK', () {
    // A PKCS#8 v2 Ed25519 key with the public key embedded, built from the fixture's seed and public key.
    String ed25519Pkcs8(List<int> seed, List<int> publicKey) {
      final der = _tlv(0x30, [
        ..._tlv(0x02, [1]),
        ..._tlv(0x30, _oid([0x2b, 0x65, 0x70])),
        ..._tlv(0x04, _tlv(0x04, seed)),
        ..._tlv(0x81, [0x00, ...publicKey]),
      ]);
      return '-----BEGIN PRIVATE KEY-----\n${base64.encode(der)}\n-----END PRIVATE KEY-----\n';
    }

    late List<int> seed;
    late List<int> publicKey;
    setUpAll(() {
      final text = latin1.decode(_vector('pkcs8/ed25519-256_plain.pem'));
      final der = base64.decode(text.split('\n').where((l) => l.isNotEmpty && !l.startsWith('-')).join());
      expect(der.length, 48);
      seed = der.sublist(16, 48);
      final entry = _entries.firstWhere((e) => e['file'] == 'pkcs8/ed25519-256_plain.pem');
      final blob = base64.decode((entry['public_key'] as String).split(' ')[1]);
      publicKey = blob.sublist(blob.length - 32);
    });

    test('a PKCS#8 v2 Ed25519 key with its public key parses to the manifest fingerprint', () async {
      final entry = _entries.firstWhere((e) => e['file'] == 'pkcs8/ed25519-256_plain.pem');
      final result = await parseSshKeyFileAsync(_text(ed25519Pkcs8(seed, publicKey)));
      expect(result, isA<SshKeyParsed>());
      expect((result as SshKeyParsed).key.publicKey.fingerprintSha256(), entry['fingerprint']);
    });

    test('an embedded public key that does not match the seed is invalid', () async {
      final wrong = [...publicKey]..[0] ^= 0x01;
      final result = await parseSshKeyFileAsync(_text(ed25519Pkcs8(seed, wrong)));
      expect(result, isA<SshKeyInvalid>());
    });
  });
}
