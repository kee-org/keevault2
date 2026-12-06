import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/crypto/rsa_pkcs1_v15.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signature.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signer.dart';
import 'package:keevault/ssh_agent/keys/public_key.dart';
import 'package:keevault/ssh_agent/protocol/ssh_wire.dart';

import 'test_key_loader.dart';

Uint8List _blob(String algorithm, List<int> signature) =>
    encodeSshSignatureBlob(algorithm, Uint8List.fromList(signature));

void main() {
  final vectors = loadAgentSignatureVectors();

  group('verifySshSignature on recorded OpenSSH signatures', () {
    test('all 26 recorded signatures verify', () async {
      for (final vector in vectors) {
        final keyFile = vector['key_file'] as String;
        final ok = await verifySshSignature(
          publicKeyBlobOfFile(keyFile),
          hexBytes(vector['data_hex'] as String),
          hexBytes(vector['signature_hex'] as String),
        );
        expect(ok, isTrue, reason: '$keyFile flags ${vector['flags']}');
      }
    });

    test('changing one data byte fails for every key type', () async {
      final seen = <String>{};
      for (final vector in vectors) {
        final keyFile = vector['key_file'] as String;
        if (!seen.add(keyFile)) continue;
        final data = hexBytes(vector['data_hex'] as String);
        data[0] ^= 0x01;
        final ok = await verifySshSignature(
          publicKeyBlobOfFile(keyFile),
          data,
          hexBytes(vector['signature_hex'] as String),
        );
        expect(ok, isFalse, reason: keyFile);
      }
    });

    test('a signature from another key of the same type fails', () async {
      final vector = vectors.firstWhere((v) => v['key_file'] == 'openssh/rsa-3072_plain.pub' && v['flags'] == 2);
      final ok = await verifySshSignature(
        publicKeyBlobOfFile('openssh/rsa-2048_plain.pub'),
        hexBytes(vector['data_hex'] as String),
        hexBytes(vector['signature_hex'] as String),
      );
      expect(ok, isFalse);
    });

    test('an algorithm name that does not match the RSA hash fails', () async {
      final vector = vectors.firstWhere((v) => v['key_file'] == 'openssh/rsa-2048_plain.pub' && v['flags'] == 2);
      final key = publicKeyBlobOfFile('openssh/rsa-2048_plain.pub');
      final data = hexBytes(vector['data_hex'] as String);
      final signature = decodeSshSignatureBlob(hexBytes(vector['signature_hex'] as String)).signature;
      expect(await verifySshSignature(key, data, _blob('rsa-sha2-256', signature)), isTrue);
      expect(
        await verifySshSignature(key, data, _blob('ssh-rsa', signature)),
        isFalse,
        reason: 'SHA-1 for a SHA-256 sig',
      );
      expect(await verifySshSignature(key, data, _blob('rsa-sha2-512', signature)), isFalse);
      expect(
        await verifySshSignature(key, data, _blob('rsa-sha2-256-cert-v01@openssh.com', signature)),
        isFalse,
        reason: 'the certificate name never appears in a signature blob',
      );
      expect(await verifySshSignature(key, data, _blob('ssh-dss', signature)), isFalse);
    });

    test('an algorithm that does not match the key type fails', () async {
      final ed = vectors.firstWhere((v) => v['key_file'] == 'openssh/ed25519-256_plain.pub');
      final ecdsa = vectors.firstWhere((v) => v['key_file'] == 'openssh/ecdsa-384_plain.pub');
      final edSig = decodeSshSignatureBlob(hexBytes(ed['signature_hex'] as String)).signature;
      final edData = hexBytes(ed['data_hex'] as String);
      expect(
        await verifySshSignature(
          publicKeyBlobOfFile('openssh/ed25519-256_plain.pub'),
          edData,
          _blob('ecdsa-sha2-nistp256', edSig),
        ),
        isFalse,
      );
      final ecSig = decodeSshSignatureBlob(hexBytes(ecdsa['signature_hex'] as String)).signature;
      expect(
        await verifySshSignature(
          publicKeyBlobOfFile('openssh/ecdsa-384_plain.pub'),
          hexBytes(ecdsa['data_hex'] as String),
          _blob('ecdsa-sha2-nistp256', ecSig),
        ),
        isFalse,
      );
    });

    test('ECDSA with r or s out of range fails', () async {
      final key = publicKeyBlobOfFile('openssh/ecdsa-256_plain.pub');
      final data = hexBytes(vectors.first['data_hex'] as String);
      final zero = SshWriter()
        ..writeMpint(BigInt.zero)
        ..writeMpint(BigInt.one);
      expect(await verifySshSignature(key, data, _blob('ecdsa-sha2-nistp256', zero.toBytes())), isFalse);
      final tooBig = SshWriter()
        ..writeMpint(BigInt.one << 300)
        ..writeMpint(BigInt.one);
      expect(await verifySshSignature(key, data, _blob('ecdsa-sha2-nistp256', tooBig.toBytes())), isFalse);
    });

    test('an RSA signature of the wrong length or with s >= n fails', () async {
      final vector = vectors.firstWhere((v) => v['key_file'] == 'openssh/rsa-2048_plain.pub' && v['flags'] == 0);
      final key = publicKeyBlobOfFile('openssh/rsa-2048_plain.pub');
      final data = hexBytes(vector['data_hex'] as String);
      final sig = decodeSshSignatureBlob(hexBytes(vector['signature_hex'] as String)).signature;
      expect(await verifySshSignature(key, data, _blob('ssh-rsa', sig.sublist(1))), isFalse, reason: 'short');
      final padded = Uint8List.fromList([0, ...sig]);
      expect(await verifySshSignature(key, data, _blob('ssh-rsa', padded)), isFalse, reason: 'long');
      expect(await verifySshSignature(key, data, _blob('ssh-rsa', List.filled(sig.length, 0xFF))), isFalse);
    });

    test('malformed input returns false and never throws', () async {
      final vector = vectors.firstWhere((v) => v['key_file'] == 'openssh/ed25519-256_plain.pub');
      final key = publicKeyBlobOfFile('openssh/ed25519-256_plain.pub');
      final data = hexBytes(vector['data_hex'] as String);
      final sig = hexBytes(vector['signature_hex'] as String);
      final trailing = Uint8List.fromList([...sig, 0]);
      expect(await verifySshSignature(key, data, trailing), isFalse);
      for (var cut = 0; cut < sig.length; cut++) {
        expect(await verifySshSignature(key, data, Uint8List.sublistView(sig, 0, cut)), isFalse, reason: 'cut $cut');
      }
      expect(await verifySshSignature(Uint8List(0), data, sig), isFalse);
      expect(await verifySshSignature(key, data, Uint8List(0)), isFalse);
      expect(await verifySshSignature(Uint8List.fromList([0, 0, 0, 200]), data, sig), isFalse);
    });

    test('random bytes on either side never throw', () async {
      final random = Random(11);
      final key = publicKeyBlobOfFile('openssh/rsa-2048_plain.pub');
      final data = Uint8List.fromList(List<int>.generate(20, (i) => i));
      for (var i = 0; i < 200; i++) {
        final garbage = Uint8List.fromList(List<int>.generate(random.nextInt(400), (_) => random.nextInt(256)));
        expect(await verifySshSignature(garbage, data, garbage), isFalse);
        expect(await verifySshSignature(key, data, garbage), isFalse);
      }
    });
  });

  group('signatureAlgorithmFor', () {
    test('RSA follows the flags, others keep their plain name', () {
      final rsa = publicKeyBlobOfFile('openssh/rsa-2048_plain.pub');
      final rsaKey = SshPublicKey.parseBlob(rsa).plainKey;
      expect(signatureAlgorithmFor(rsaKey, 0), 'ssh-rsa');
      expect(signatureAlgorithmFor(rsaKey, 2), 'rsa-sha2-256');
      expect(signatureAlgorithmFor(rsaKey, 4), 'rsa-sha2-512');
      expect(signatureAlgorithmFor(rsaKey, 6), 'rsa-sha2-256');
      final certificate = SshPublicKey.parseBlob(publicKeyBlobOfFile('openssh/rsa-2048_plain-cert.pub'));
      expect(signatureAlgorithmFor(certificate.plainKey, 4), 'rsa-sha2-512');
      final ec = SshPublicKey.parseBlob(publicKeyBlobOfFile('openssh/ecdsa-256_plain-cert.pub')).plainKey;
      expect(signatureAlgorithmFor(ec, 4), 'ecdsa-sha2-nistp256');
      final ed = SshPublicKey.parseBlob(publicKeyBlobOfFile('openssh/ed25519-256_plain.pub')).plainKey;
      expect(signatureAlgorithmFor(ed, 2), 'ssh-ed25519');
    });

    test('an unknown flag throws', () {
      final ed = SshPublicKey.parseBlob(publicKeyBlobOfFile('openssh/ed25519-256_plain.pub')).plainKey;
      expect(() => signatureAlgorithmFor(ed, 8), throwsA(isA<SshSignFlagsException>()));
    });
  });

  group('EMSA-PKCS1-v1_5 encoding', () {
    test('has the block type 1 layout and the DigestInfo for SHA-256', () {
      final message = Uint8List.fromList('abc'.codeUnits);
      final em = emsaPkcs1v15Encode(SshRsaHash.sha256, message, 128);
      expect(em, hasLength(128));
      expect(em.sublist(0, 2), [0x00, 0x01]);
      final separator = 128 - 19 - 32 - 1;
      for (var i = 2; i < separator; i++) {
        expect(em[i], 0xFF);
      }
      expect(em[separator], 0x00);
      expect(em.sublist(separator + 1, separator + 20), [
        0x30,
        0x31,
        0x30,
        0x0d,
        0x06,
        0x09,
        0x60,
        0x86,
        0x48,
        0x01,
        0x65,
        0x03,
        0x04,
        0x02,
        0x01,
        0x05,
        0x00,
        0x04,
        0x20,
      ]);
      expect(em.sublist(128 - 32), SshRsaHash.sha256.digest(message));
    });

    test('a modulus too small for the digest is an ArgumentError', () {
      expect(() => emsaPkcs1v15Encode(SshRsaHash.sha512, Uint8List(0), 93), throwsArgumentError);
    });
  });

  group('SSHSIG', () {
    final sshsig = loadSshSigVectors();

    test('there are 14 SSHSIG vectors', () {
      expect(sshsig, hasLength(14));
    });

    for (final vector in sshsig) {
      test(vector['message'] as String, () async {
        final sig = parseSshSig(File('$vectorsDirectory/${vector['signature']}').readAsStringSync());
        final message = File('$vectorsDirectory/${vector['message']}').readAsBytesSync();
        final publicBlob = SshPublicKey.parseAuthorizedKeysLine(vector['public_key'] as String).blob;
        expect(sig.namespace, vector['namespace']);
        expect(
          await verifySshSig(
            sig: sig,
            publicKeyBlob: publicBlob,
            namespace: vector['namespace'] as String,
            message: message,
          ),
          isTrue,
        );
        // Each negative check is a separate way to get a valid signature to fail.
        expect(
          await verifySshSig(sig: sig, publicKeyBlob: publicBlob, namespace: 'other', message: message),
          isFalse,
          reason: 'namespace',
        );
        final changed = Uint8List.fromList([...message, 0x0A]);
        expect(
          await verifySshSig(
            sig: sig,
            publicKeyBlob: publicBlob,
            namespace: vector['namespace'] as String,
            message: changed,
          ),
          isFalse,
          reason: 'message',
        );
      });
    }

    test('a different key than the one in the SSHSIG fails', () async {
      final vector = sshsig.first;
      final sig = parseSshSig(File('$vectorsDirectory/${vector['signature']}').readAsStringSync());
      final message = File('$vectorsDirectory/${vector['message']}').readAsBytesSync();
      final other = SshPublicKey.parseAuthorizedKeysLine(sshsig.last['public_key'] as String).blob;
      expect(
        await verifySshSig(sig: sig, publicKeyBlob: other, namespace: vector['namespace'] as String, message: message),
        isFalse,
      );
    });

    test('malformed armor throws SshWireException', () {
      expect(() => parseSshSig('not a signature'), throwsA(isA<SshWireException>()));
      expect(
        () => parseSshSig('-----BEGIN SSH SIGNATURE-----\n!!!!\n-----END SSH SIGNATURE-----\n'),
        throwsA(isA<SshWireException>()),
      );
      final wrongMagic = encodeSshSignatureBlob('x', Uint8List(0));
      final armored = '-----BEGIN SSH SIGNATURE-----\n${base64Line(wrongMagic)}-----END SSH SIGNATURE-----\n';
      expect(() => parseSshSig(armored), throwsA(isA<SshWireException>()));
    });
  });
}

/// Armor body for [bytes]: base64, one line, newline terminated.
String base64Line(Uint8List bytes) => '${base64.encode(bytes)}\n';
