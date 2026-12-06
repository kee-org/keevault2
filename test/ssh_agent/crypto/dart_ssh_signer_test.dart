import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/crypto/dart_ssh_signer.dart';
import 'package:keevault/ssh_agent/crypto/rsa_pkcs1_v15.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signature.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signer.dart';
import 'package:keevault/ssh_agent/keys/private_key.dart';

import 'test_key_loader.dart';

void main() {
  // One handle per plain key file, loaded once for the whole file.
  late DartSshSigner signer;
  final handles = <String, SshKeyHandle>{};
  final keys = <String, SshPrivateKey>{};

  Future<SshKeyHandle> handleFor(String plainPath) async {
    final existing = handles[plainPath];
    if (existing != null) return existing;
    final key = keys.putIfAbsent(plainPath, () => loadPlainOpensshKeyFile('$vectorsDirectory/$plainPath'));
    final handle = await signer.load(key);
    handles[plainPath] = handle;
    return handle;
  }

  setUp(() {
    signer = DartSshSigner(random: Random(7));
    handles.clear();
  });

  tearDownAll(() {
    for (final key in keys.values) {
      key.wipe();
    }
  });

  group('recorded OpenSSH agent signatures (signatures.json)', () {
    final vectors = loadAgentSignatureVectors();

    test('there are 26 recorded signatures', () {
      expect(vectors, hasLength(26));
    });

    for (var i = 0; i < 26; i++) {
      test('vector $i', () async {
        final vector = loadAgentSignatureVectors()[i];
        final keyFile = vector['key_file'] as String;
        final flags = vector['flags'] as int;
        final recorded = hexBytes(vector['signature_hex'] as String);
        final data = hexBytes(vector['data_hex'] as String);
        final handle = await handleFor(plainKeyPathFor(keyFile));
        final publicBlob = publicKeyBlobOfFile(keyFile);

        final produced = await signer.sign(handle, data, flags: flags);
        final producedBlob = decodeSshSignatureBlob(produced);
        expect(producedBlob.algorithm, vector['signature_algorithm']);

        final keyType = vector['key_type'] as String;
        if (keyType == 'ssh-ed25519' || keyType == 'ssh-rsa') {
          // Ed25519 and PKCS#1 v1.5 are deterministic: the bytes must equal OpenSSH's.
          expect(produced, orderedEquals(recorded), reason: 'signature bytes differ from ssh-agent');
        } else {
          // ECDSA uses a random k in OpenSSH, so only verification can be compared. Our own output must also verify.
          expect(await verifySshSignature(publicBlob, data, recorded), isTrue, reason: 'recorded signature');
          expect(await verifySshSignature(publicBlob, data, produced), isTrue, reason: 'produced signature');
        }
      });
    }
  });

  group('signing behaviour', () {
    test('combined RSA flags 2 and 4 select rsa-sha2-256, as OpenSSH does', () async {
      final handle = await handleFor('openssh/rsa-2048_plain');
      final data = Uint8List.fromList('combined flags'.codeUnits);
      final both = await signer.sign(handle, data, flags: 6);
      final sha256Only = await signer.sign(handle, data, flags: 2);
      expect(decodeSshSignatureBlob(both).algorithm, 'rsa-sha2-256');
      expect(both, orderedEquals(sha256Only));
    });

    test('flags 2 and 4 are ignored for Ed25519 and ECDSA', () async {
      final data = Uint8List.fromList('not rsa'.codeUnits);
      final ed = await handleFor('openssh/ed25519-256_plain');
      expect(await signer.sign(ed, data, flags: 6), orderedEquals(await signer.sign(ed, data)));
      final ec = await handleFor('openssh/ecdsa-256_plain');
      final ecBlob = await signer.sign(ec, data, flags: 4);
      expect(decodeSshSignatureBlob(ecBlob).algorithm, 'ecdsa-sha2-nistp256');
    });

    test('an unknown flag bit throws SshSignFlagsException, even for a released handle', () async {
      final handle = await handleFor('openssh/ed25519-256_plain');
      final data = Uint8List(1);
      await expectLater(signer.sign(handle, data, flags: 1), throwsA(isA<SshSignFlagsException>()));
      await expectLater(signer.sign(handle, data, flags: 0x08), throwsA(isA<SshSignFlagsException>()));
      await expectLater(signer.sign(handle, data, flags: 0x80000000), throwsA(isA<SshSignFlagsException>()));
      signer.release(handle);
      await expectLater(signer.sign(handle, data, flags: 1), throwsA(isA<SshSignFlagsException>()));
    });

    test('ECDSA with RFC 6979 is deterministic', () async {
      final handle = await handleFor('openssh/ecdsa-521_plain');
      final data = Uint8List.fromList('same message'.codeUnits);
      final first = await signer.sign(handle, data);
      final second = await signer.sign(handle, data);
      expect(first, orderedEquals(second));
    });

    test('RSA output does not depend on the blinding factor', () async {
      final key = loadPlainOpensshKeyFile('$vectorsDirectory/openssh/rsa-4096_plain') as SshRsaPrivateKey;
      final crt = RsaCrtKey.fromKey(key);
      final data = Uint8List.fromList('blinding'.codeUnits);
      final em = emsaPkcs1v15Encode(SshRsaHash.sha512, data, rsaModulusBytes(key.n));
      final m = bigIntFromBigEndian(em);
      final expected = m.modPow(key.d, key.n);
      final random = Random(3);
      for (var i = 0; i < 4; i++) {
        final r = BigInt.from(random.nextInt(1 << 30)) + BigInt.two;
        expect(rsaPrivateOperation(crt, m, r), expected, reason: 'blinding factor $r');
      }
      key.wipe();
    });

    test('a CRT fault is caught by the self-check and no signature is returned', () {
      final key = loadPlainOpensshKeyFile('$vectorsDirectory/openssh/rsa-2048_plain') as SshRsaPrivateKey;
      final good = RsaCrtKey.fromKey(key);
      final faulty = RsaCrtKey(
        n: good.n,
        e: good.e,
        d: good.d,
        p: good.p,
        q: good.q,
        iqmp: good.iqmp + BigInt.one,
        dP: good.dP,
        dQ: good.dQ,
      );
      final m = bigIntFromBigEndian(emsaPkcs1v15Encode(SshRsaHash.sha1, Uint8List(3), rsaModulusBytes(good.n)));
      expect(() => rsaPrivateOperation(faulty, m, BigInt.from(5)), throwsA(isA<SshSignException>()));
      expect(rsaPrivateOperation(good, m, BigInt.from(5)), m.modPow(good.d, good.n));
      key.wipe();
    });

    test('an Ed25519 key whose public key does not match its seed is refused', () async {
      final real = loadPlainOpensshKeyFile('$vectorsDirectory/openssh/ed25519-256_plain') as SshEd25519PrivateKey;
      final wrongPublic = Uint8List.fromList(real.publicKey.ed25519Key!);
      wrongPublic[0] ^= 0x01;
      final mismatched = SshEd25519PrivateKey(seed: real.seed, publicKey: wrongPublic);
      await expectLater(signer.load(mismatched), throwsA(isA<SshSignException>()));
      mismatched.wipe();
      real.wipe();
    });

    test('a wiped key cannot be loaded', () async {
      final key = loadPlainOpensshKeyFile('$vectorsDirectory/openssh/ecdsa-256_plain');
      key.wipe();
      await expectLater(signer.load(key), throwsA(isA<SshSignException>()));
    });

    test('a released or unknown handle cannot sign; releaseAll clears every key', () async {
      final a = await handleFor('openssh/ed25519-256_plain');
      final b = await handleFor('openssh/ecdsa-256_plain');
      final data = Uint8List(4);
      signer.release(a);
      await expectLater(signer.sign(a, data), throwsA(isA<SshSignException>()));
      signer.release(a); // releasing twice is harmless
      signer.release(const SshKeyHandle(999)); // unknown handles are ignored
      expect(await signer.sign(b, data), isNotEmpty);
      signer.releaseAll();
      await expectLater(signer.sign(b, data), throwsA(isA<SshSignException>()));
    });

    test('a handle from one signer is unknown to another', () async {
      final other = DartSshSigner(random: Random(1));
      final key = loadPlainOpensshKeyFile('$vectorsDirectory/openssh/ed25519-256_plain');
      final handle = await other.load(key);
      await expectLater(signer.sign(handle, Uint8List(1)), throwsA(isA<SshSignException>()));
      other.releaseAll();
    });
  });

  group('SSHSIG (re-signed with the Dart signer)', () {
    final vectors = loadSshSigVectors().where(
      (v) => (v['public_key'] as String).startsWith('ssh-ed25519') || (v['public_key'] as String).startsWith('ssh-rsa'),
    );

    for (final vector in vectors) {
      final name = vector['message'] as String;
      test(name, () async {
        final sig = parseSshSig(File('$vectorsDirectory/${vector['signature']}').readAsStringSync());
        final message = File('$vectorsDirectory/$name').readAsBytesSync();
        final digest = sig.hashAlgorithm == 'sha256'
            ? Uint8List.fromList(crypto.sha256.convert(message).bytes)
            : Uint8List.fromList(crypto.sha512.convert(message).bytes);
        final signed = sshSigSignedData(
          namespace: sig.namespace,
          reserved: sig.reserved,
          hashAlgorithm: sig.hashAlgorithm,
          messageDigest: digest,
        );
        final inner = decodeSshSignatureBlob(sig.signatureBlob);
        final flags = switch (inner.algorithm) {
          'rsa-sha2-256' => 2,
          'rsa-sha2-512' => 4,
          _ => 0,
        };
        final handle = await handleFor(plainKeyPathFor(vector['signed_with_key_file'] as String));
        final produced = await signer.sign(handle, signed, flags: flags);
        expect(produced, orderedEquals(sig.signatureBlob));
      });
    }
  });
}
