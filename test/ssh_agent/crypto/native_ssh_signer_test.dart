@TestOn('vm')
library;

// Stage 4D: the native signer against the recorded OpenSSH vectors, and the factory's choice between the native and
// the Dart signer. The native tests need the built library (cargo build --release in native/kv_ssh_crypto, or the
// KV_SSH_CRYPTO_LIB environment variable); without it they are skipped with the reason.

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/crypto/bytes.dart';
import 'package:keevault/ssh_agent/crypto/dart_ssh_signer.dart';
import 'package:keevault/ssh_agent/crypto/native_ssh_signer.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signature.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signer.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signer_factory.dart';
import 'package:keevault/ssh_agent/crypto/ssh_signer_self_test.dart';
import 'package:keevault/ssh_agent/keys/private_key.dart';

import 'test_key_loader.dart';

/// The library built by `cargo build --release` in native/kv_ssh_crypto, or the path in KV_SSH_CRYPTO_LIB.
String? findNativeLibrary() {
  final fromEnvironment = Platform.environment['KV_SSH_CRYPTO_LIB'];
  if (fromEnvironment != null && fromEnvironment.isNotEmpty) {
    return File(fromEnvironment).existsSync() ? fromEnvironment : null;
  }
  final name = Platform.isWindows
      ? 'kv_ssh_crypto.dll'
      : Platform.isMacOS
      ? 'libkv_ssh_crypto.dylib'
      : 'libkv_ssh_crypto.so';
  final built = 'native/kv_ssh_crypto/target/release/$name';
  return File(built).existsSync() ? built : null;
}

void main() {
  final libraryPath = findNativeLibrary();
  final skip = libraryPath == null
      ? 'native library not found: run cargo build --release in native/kv_ssh_crypto or set KV_SSH_CRYPTO_LIB'
      : null;

  group('NativeSshSigner against the recorded OpenSSH vectors', skip: skip, () {
    late NativeSshSigner native;
    late DartSshSigner dart;
    final handles = <String, (SshKeyHandle, SshKeyHandle)>{};
    final keys = <String, SshPrivateKey>{};

    Future<(SshKeyHandle, SshKeyHandle)> handlesFor(String plainPath) async {
      final existing = handles[plainPath];
      if (existing != null) return existing;
      final key = keys.putIfAbsent(plainPath, () => loadPlainOpensshKeyFile('$vectorsDirectory/$plainPath'));
      final pair = (await native.load(key), await dart.load(key));
      handles[plainPath] = pair;
      return pair;
    }

    setUpAll(() {
      native = NativeSshSigner.open(libraryPath: libraryPath);
      dart = DartSshSigner(random: Random(11));
    });

    tearDownAll(() {
      native.releaseAll();
      for (final key in keys.values) {
        key.wipe();
      }
    });

    test('reports its version', () {
      expect(native.version, startsWith('kv_ssh_crypto '));
    });

    final vectors = loadAgentSignatureVectors();
    test('there are 26 recorded signatures', () {
      expect(vectors, hasLength(26));
    });

    for (var i = 0; i < 26; i++) {
      test('vector $i matches OpenSSH and the Dart signer', () async {
        final vector = loadAgentSignatureVectors()[i];
        final keyFile = vector['key_file'] as String;
        final flags = vector['flags'] as int;
        final keyType = vector['key_type'] as String;
        final recorded = hexBytes(vector['signature_hex'] as String);
        final data = hexBytes(vector['data_hex'] as String);
        final (nativeHandle, dartHandle) = await handlesFor(plainKeyPathFor(keyFile));

        final produced = await native.sign(nativeHandle, data, flags: flags);
        final producedBlob = decodeSshSignatureBlob(produced);
        expect(producedBlob.algorithm, vector['signature_algorithm']);

        if (keyType == 'ssh-ed25519' || keyType == 'ssh-rsa') {
          expect(produced, orderedEquals(recorded), reason: 'native signature differs from ssh-agent');
          final fromDart = await dart.sign(dartHandle, data, flags: flags);
          expect(produced, orderedEquals(fromDart), reason: 'native signature differs from the Dart signer');
        } else {
          final publicBlob = publicKeyBlobOfFile(keyFile);
          expect(await verifySshSignature(publicBlob, data, recorded), isTrue, reason: 'recorded signature');
          expect(await verifySshSignature(publicBlob, data, produced), isTrue, reason: 'native signature');
        }
      });
    }

    test('ECDSA signing is deterministic (RFC 6979)', () async {
      final (handle, _) = await handlesFor('openssh/ecdsa-256_plain');
      final data = Uint8List.fromList('same input'.codeUnits);
      expect(await native.sign(handle, data), orderedEquals(await native.sign(handle, data)));
    });

    test('RSA flags 0, 2 and 4 select ssh-rsa, rsa-sha2-256 and rsa-sha2-512', () async {
      final (handle, _) = await handlesFor('openssh/rsa-2048_plain');
      final data = Uint8List.fromList('hash choice'.codeUnits);
      expect(decodeSshSignatureBlob(await native.sign(handle, data)).algorithm, 'ssh-rsa');
      expect(decodeSshSignatureBlob(await native.sign(handle, data, flags: 2)).algorithm, 'rsa-sha2-256');
      expect(decodeSshSignatureBlob(await native.sign(handle, data, flags: 4)).algorithm, 'rsa-sha2-512');
      expect(decodeSshSignatureBlob(await native.sign(handle, data, flags: 6)).algorithm, 'rsa-sha2-256');
    });

    test('unknown flag bits throw SshSignFlagsException, even for a released handle', () async {
      final key = loadPlainOpensshKeyFile('$vectorsDirectory/openssh/ed25519-256_plain');
      final handle = await native.load(key);
      final data = Uint8List.fromList([1, 2, 3]);
      for (final flags in [0x01, 0x08, 0x10, 0x8000_0000]) {
        await expectLater(native.sign(handle, data, flags: flags), throwsA(isA<SshSignFlagsException>()));
      }
      native.release(handle);
      await expectLater(native.sign(handle, data, flags: 0x08), throwsA(isA<SshSignFlagsException>()));
      key.wipe();
    });

    test('sign after release throws', () async {
      final key = loadPlainOpensshKeyFile('$vectorsDirectory/openssh/ed25519-256_plain');
      final handle = await native.load(key);
      native.release(handle);
      await expectLater(native.sign(handle, Uint8List(4)), throwsA(isA<SshSignException>()));
      native.release(handle); // releasing twice is harmless
      key.wipe();
    });

    test('releaseAll invalidates every handle', () async {
      final key = loadPlainOpensshKeyFile('$vectorsDirectory/openssh/ed25519-256_plain');
      final first = await native.load(key);
      final second = await native.load(key);
      native.releaseAll();
      await expectLater(native.sign(first, Uint8List(4)), throwsA(isA<SshSignException>()));
      await expectLater(native.sign(second, Uint8List(4)), throwsA(isA<SshSignException>()));
      key.wipe();
    });

    test('a handle from another signer is not accepted', () async {
      final key = loadPlainOpensshKeyFile('$vectorsDirectory/openssh/ed25519-256_plain');
      final other = NativeSshSigner.open(libraryPath: libraryPath);
      final handle = await other.load(key);
      await expectLater(native.sign(handle, Uint8List(4)), throwsA(isA<SshSignException>()));
      other.release(handle);
      key.wipe();
    });

    test('the binding returns the public key blob and rejects bad text', () {
      final backend = openNativeSshBackend(libraryPath: libraryPath);
      final key = loadPlainOpensshKeyFile('$vectorsDirectory/openssh/ecdsa-384_plain');
      final text = Uint8List.fromList(File('$vectorsDirectory/openssh/ecdsa-384_plain').readAsBytesSync());
      final handle = backend.load(text);
      expect(bytesEqual(backend.publicBlob(handle), key.publicKey.blob), isTrue);
      backend.free(handle);
      expect(
        () => backend.load(Uint8List.fromList('not a key'.codeUnits)),
        throwsA(isA<NativeSshCallException>().having((e) => e.code, 'code', 2)),
      );
      key.wipe();
    });

    test('a signature from the native signer passes the self-test check', () async {
      await runSshSignerSelfTest(native);
    });

    test('the self-test rejects a signer that disagrees with the reference', () async {
      await expectLater(runSshSignerSelfTest(_CorruptingSigner(native)), throwsA(isA<SshSelfTestFailure>()));
    });
  });

  group('createSshSigner', () {
    test('returns the Dart signer with one log line when the library file is missing', () async {
      final lines = <String>[];
      final signer = await createSshSigner(
        libraryPath: '${Directory.systemTemp.path}/kv-no-such-library-${DateTime.now().microsecondsSinceEpoch}.so',
        log: lines.add,
      );
      expect(signer, isA<DartSshSigner>());
      expect(lines, hasLength(1));
      expect(lines.single, contains('unavailable'));
    });

    test('returns the Dart signer when the file is not a library', () async {
      final dir = Directory.systemTemp.createTempSync('kv_ssh_bad_lib');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/libkv_ssh_crypto.so')..writeAsBytesSync([1, 2, 3, 4]);
      final lines = <String>[];
      final signer = await createSshSigner(libraryPath: file.path, log: lines.add);
      expect(signer, isA<DartSshSigner>());
      expect(lines, hasLength(1));
    });

    test('returns the native signer when the library is present', () async {
      if (libraryPath == null) {
        markTestSkipped('native library not found');
        return;
      }
      final lines = <String>[];
      final signer = await createSshSigner(libraryPath: libraryPath, log: lines.add);
      expect(signer, isA<NativeSshSigner>());
      expect(lines, isEmpty);
      signer.releaseAll();
    });
  });
}

/// Flips one byte of every signature, to check that the self-test notices a wrong result.
final class _CorruptingSigner implements SshSigner {
  _CorruptingSigner(this._inner);

  final SshSigner _inner;

  @override
  Future<SshKeyHandle> load(SshPrivateKey key) => _inner.load(key);

  @override
  Future<Uint8List> sign(SshKeyHandle handle, Uint8List data, {int flags = 0}) async {
    final bytes = Uint8List.fromList(await _inner.sign(handle, data, flags: flags));
    bytes[bytes.length - 1] ^= 1;
    return bytes;
  }

  @override
  void release(SshKeyHandle handle) => _inner.release(handle);

  @override
  void releaseAll() => _inner.releaseAll();
}
