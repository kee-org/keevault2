import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/keys/key_type.dart';
import 'package:keevault/ssh_agent/keys/public_key.dart';
import 'package:keevault/ssh_agent/protocol/ssh_wire.dart';

const _vectorDir = 'test/ssh_agent/vectors';

Map<String, dynamic> _manifest() =>
    jsonDecode(File('$_vectorDir/manifest.json').readAsStringSync()) as Map<String, dynamic>;

List<Map<String, dynamic>> _entries() => (_manifest()['files'] as List).cast<Map<String, dynamic>>();

/// The manifest entry for [file]. Plain keys are listed without the `.pub` suffix, so both names are accepted.
Map<String, dynamic>? _findEntry(String file) {
  final bare = file.replaceAll(RegExp(r'\.pub$'), '');
  for (final entry in _entries()) {
    if (entry['file'] == file || entry['file'] == bare) return entry;
  }
  return null;
}

Map<String, dynamic> _entry(String file) => _findEntry(file)!;

/// The public key bytes of a manifest entry, from its authorized_keys line.
Uint8List _blobOf(Map<String, dynamic> entry) {
  final line = (entry['public_key'] as String).trim();
  final base64Part = line.split(' ')[1];
  return base64.decode(base64Part);
}

void main() {
  group('manifest vectors', () {
    test('every manifest public_key line parses with the manifest fingerprint and type', () {
      for (final entry in _entries()) {
        final file = entry['file'] as String;
        final line = entry['public_key'] as String;
        if (entry['expect'] == 'unsupported') {
          expect(
            () => SshPublicKey.parseAuthorizedKeysLine(line),
            throwsA(isA<SshUnsupportedKeyTypeException>()),
            reason: file,
          );
          continue;
        }
        final key = SshPublicKey.parseAuthorizedKeysLine(line);
        expect(key.type.wireName, entry['key_type'], reason: file);
        expect(key.fingerprintSha256(), entry['fingerprint'], reason: file);
        expect(key is SshCertificate, entry['certificate'], reason: file);
      }
    });

    test('every .pub and -cert.pub file under openssh/ parses with the manifest fingerprint', () {
      final dir = Directory('$_vectorDir/openssh');
      final pubFiles = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.pub')).toList();
      expect(pubFiles, isNotEmpty);
      var checked = 0;
      for (final file in pubFiles) {
        final name = file.uri.pathSegments.last;
        final key = SshPublicKey.parseAuthorizedKeysLine(file.readAsStringSync());
        final entry = _findEntry('openssh/$name');
        if (entry != null) {
          expect(key.fingerprintSha256(), entry['fingerprint'], reason: 'openssh/$name');
          checked++;
        }
      }
      // The CA key (ca-ed25519.pub) is parsed but has no manifest entry; every other .pub is checked.
      expect(checked, pubFiles.length - 1);
    });

    test('the unsupported DSA and sk-* samples give an unsupported type, not an invalid result', () {
      for (final name in ['unsupported/dsa-1024_plain.pub', 'unsupported/sk-ssh-ed25519.pub']) {
        final text = File('$_vectorDir/$name').readAsStringSync();
        expect(
          () => SshPublicKey.parseAuthorizedKeysLine(text),
          throwsA(isA<SshUnsupportedKeyTypeException>()),
          reason: name,
        );
      }
    });

    test('certificate fields: CA key, validity, certificate kind, and the embedded key matches the source key', () {
      final certs = _entries().where((e) => e['certificate'] == true).toList();
      expect(certs.length, 7);
      for (final entry in certs) {
        final file = entry['file'] as String;
        final cert = SshPublicKey.parseBlob(_blobOf(entry)) as SshCertificate;
        expect(cert.isUser, isTrue, reason: file);
        expect(cert.validPrincipals, ['user'], reason: file);
        expect(cert.keyId, isNotEmpty, reason: file);
        expect(cert.isValidAt(DateTime.now()), isTrue, reason: file);
        expect(cert.signatureKey.type, SshKeyType.ed25519, reason: file);
        expect(cert.signature, isNotEmpty, reason: file);
        // The signed part is the blob minus the trailing signature string.
        expect(cert.signedData.length, cert.blob.length - 4 - cert.signature.length, reason: file);

        final source = SshPublicKey.parseAuthorizedKeysLine(
          File('$_vectorDir/${entry['certificate_of']}').readAsStringSync(),
        );
        expect(cert.plainKey.blob, source.blob, reason: file);
        expect(cert.fingerprintSha256(), source.fingerprintSha256(), reason: file);
        expect(cert.type.plainType, source.type, reason: file);
        expect(cert.blob, _blobOf(entry), reason: file);
      }
    });

    test('a certificate reports its validity window', () {
      final cert = SshPublicKey.parseBlob(_blobOf(_entry('openssh/ed25519-256_plain-cert.pub'))) as SshCertificate;
      expect(cert.isValidAt(DateTime.fromMillisecondsSinceEpoch(0)), isTrue, reason: 'valid after 0 is no lower bound');
      expect(cert.validBefore, (BigInt.one << 64) - BigInt.one);
      expect(cert.isValidAt(DateTime(2100)), isTrue);
    });

    test('plain key blobs and authorized_keys lines round-trip exactly', () {
      for (final entry in _entries()) {
        if (entry['expect'] == 'unsupported') continue;
        final line = (entry['public_key'] as String).trim();
        final key = SshPublicKey.parseAuthorizedKeysLine(line);
        expect(key.authorizedKeysLine(), line, reason: entry['file'] as String);
        expect(SshPublicKey.parseBlob(key.blob).blob, key.blob, reason: entry['file'] as String);
      }
    });
  });

  group('plain key structure', () {
    test('ed25519 must be 32 bytes', () {
      final good = _blobOf(_entry('openssh/ed25519-256_plain.pub'));
      expect(SshPublicKey.parseBlob(good).type, SshKeyType.ed25519);
      final w = SshWriter()
        ..writeStringUtf8('ssh-ed25519')
        ..writeString(Uint8List(31));
      expect(() => SshPublicKey.parseBlob(w.toBytes()), throwsA(isA<SshWireException>()));
    });

    test('ecdsa point must be uncompressed, on the curve and in range', () {
      final blob = _blobOf(_entry('openssh/ecdsa-256_plain.pub'));
      expect(SshPublicKey.parseBlob(blob).type, SshKeyType.ecdsaP256);

      // Flip the last byte of Y: the point is no longer on the curve.
      final offCurve = Uint8List.fromList(blob)..[blob.length - 1] ^= 0x01;
      expect(() => SshPublicKey.parseBlob(offCurve), throwsA(isA<SshWireException>()));

      // Compressed encoding (0x02 prefix, shorter point) is rejected.
      final r = SshReader(blob);
      r.readString();
      r.readString();
      final point = r.readString();
      final compressed = SshWriter()
        ..writeStringUtf8('ecdsa-sha2-nistp256')
        ..writeStringUtf8('nistp256')
        ..writeString([0x02, ...point.sublist(1, 33)]);
      expect(() => SshPublicKey.parseBlob(compressed.toBytes()), throwsA(isA<SshWireException>()));

      // A coordinate equal to p is out of range, even though it reduces to a valid value mod p.
      final p256 = (BigInt.one << 256) - (BigInt.one << 224) + (BigInt.one << 192) + (BigInt.one << 96) - BigInt.one;
      final pBytes = List<int>.generate(32, (i) => ((p256 >> (8 * (31 - i))) & BigInt.from(0xFF)).toInt());
      final outOfRange = SshWriter()
        ..writeStringUtf8('ecdsa-sha2-nistp256')
        ..writeStringUtf8('nistp256')
        ..writeString([0x04, ...pBytes, ...point.sublist(33)]);
      expect(() => SshPublicKey.parseBlob(outOfRange.toBytes()), throwsA(isA<SshWireException>()));
    });

    test('ecdsa curve name must match the key type', () {
      final w = SshWriter()
        ..writeStringUtf8('ecdsa-sha2-nistp256')
        ..writeStringUtf8('nistp384')
        ..writeString([0x04, ...List.filled(64, 1)]);
      expect(() => SshPublicKey.parseBlob(w.toBytes()), throwsA(isA<SshWireException>()));
    });

    test('rsa: exponent must be odd and above 1, and the modulus has a minimum size', () {
      final blob = _blobOf(_entry('openssh/rsa-2048_plain.pub'));
      final key = SshPublicKey.parseBlob(blob) as SshPlainPublicKey;
      expect(key.rsaModulusBits, 2048);

      SshWriter rsa(BigInt e, BigInt n) => SshWriter()
        ..writeStringUtf8('ssh-rsa')
        ..writeMpint(e)
        ..writeMpint(n);
      final n = key.rsaModulus!;
      expect(() => SshPublicKey.parseBlob(rsa(BigInt.from(4), n).toBytes()), throwsA(isA<SshWireException>()));
      expect(() => SshPublicKey.parseBlob(rsa(BigInt.one, n).toBytes()), throwsA(isA<SshWireException>()));

      // A 1024-bit modulus is accepted by default but rejected when the caller needs signing strength.
      final small = (BigInt.one << 1023) + BigInt.from(12345);
      expect(SshPublicKey.parseBlob(rsa(BigInt.from(65537), small).toBytes()), isA<SshPlainPublicKey>());
      expect(
        () => SshPublicKey.parseBlob(rsa(BigInt.from(65537), small).toBytes(), minimumRsaBits: 2048),
        throwsA(isA<SshWireException>()),
      );
    });

    test('a negative mpint is rejected for rsa', () {
      final w = SshWriter()
        ..writeStringUtf8('ssh-rsa')
        ..writeMpint(BigInt.from(65537))
        ..writeString([0x80, 0x01]);
      expect(() => SshPublicKey.parseBlob(w.toBytes()), throwsA(isA<SshWireException>()));
    });

    test('unknown type names are invalid, not unsupported', () {
      final w = SshWriter()
        ..writeStringUtf8('ssh-nope')
        ..writeString([1, 2, 3]);
      expect(
        () => SshPublicKey.parseBlob(w.toBytes()),
        throwsA(allOf(isA<SshWireException>(), isNot(isA<SshUnsupportedKeyTypeException>()))),
      );
    });

    test('truncated blobs throw SshWireException at every offset, never a RangeError', () {
      final blob = _blobOf(_entry('openssh/ecdsa-256_plain.pub'));
      for (var i = 0; i < blob.length; i++) {
        expect(
          () => SshPublicKey.parseBlob(Uint8List.sublistView(blob, 0, i)),
          throwsA(isA<SshWireException>()),
          reason: 'length $i',
        );
      }
    });

    test('a blob with trailing bytes is rejected', () {
      final blob = _blobOf(_entry('openssh/ed25519-256_plain.pub'));
      final padded = Uint8List.fromList([...blob, 0]);
      expect(() => SshPublicKey.parseBlob(padded), throwsA(isA<SshWireException>()));
    });

    test('an authorized_keys line whose type disagrees with the blob is rejected', () {
      final line = _entry('openssh/ed25519-256_plain.pub')['public_key'] as String;
      final wrong = line.replaceFirst('ssh-ed25519', 'ssh-rsa');
      expect(() => SshPublicKey.parseAuthorizedKeysLine(wrong), throwsA(isA<SshWireException>()));
      expect(() => SshPublicKey.parseAuthorizedKeysLine('ssh-ed25519'), throwsA(isA<SshWireException>()));
    });

    test('error messages never contain key material', () {
      final blob = _blobOf(_entry('openssh/ed25519-256_plain.pub'));
      final truncated = Uint8List.sublistView(blob, 0, blob.length - 4);
      final encoded = base64.encode(truncated);
      try {
        SshPublicKey.parseBlob(truncated);
        fail('expected a failure');
      } on SshWireException catch (e) {
        expect(e.toString(), isNot(contains(encoded.substring(12, 40))));
      }
    });
  });

  group('fingerprints and constructors', () {
    test('fingerprint is SHA256 base64 without padding', () {
      final key = SshPublicKey.parseAuthorizedKeysLine(_entry('openssh/rsa-2048_plain.pub')['public_key'] as String);
      expect(key.fingerprintSha256(), startsWith('SHA256:'));
      expect(key.fingerprintSha256().contains('='), isFalse);
    });

    test('SshPlainPublicKey factories build the same blob as parsing', () {
      final raw = Uint8List.fromList(List.generate(32, (i) => i + 1));
      final made = SshPlainPublicKey.ed25519(raw, comment: 'me@host');
      expect(made.type, SshKeyType.ed25519);
      expect(made.ed25519Key, raw);
      expect(made.authorizedKeysLine(), startsWith('ssh-ed25519 '));
      expect(made.authorizedKeysLine(), endsWith(' me@host'));
      expect(SshPublicKey.parseBlob(made.blob).blob, made.blob);
    });

    test('SshEcdsaCurve.forKeyType gives the curve for each ecdsa type', () {
      expect(SshEcdsaCurve.forKeyType(SshKeyType.ecdsaP521).domainName, 'secp521r1');
      expect(SshEcdsaCurve.forKeyType(SshKeyType.ecdsaP521).coordinateBytes, 66);
    });
  });
}
