import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/keys/bcrypt_pbkdf.dart';
import 'package:keevault/ssh_agent/keys/kdf_limits.dart';
import 'package:keevault/ssh_agent/keys/key_file.dart';
import 'package:keevault/ssh_agent/keys/openssh_key.dart';
import 'package:keevault/ssh_agent/keys/private_key.dart';
import 'package:keevault/ssh_agent/keys/public_key.dart';
import 'package:keevault/ssh_agent/protocol/ssh_wire.dart';

// Structure, AEAD and check-int tests for openssh-key-v1 files. The files are built byte by byte here, so each rule
// (one key only, exact length, padding, rounds limit, tag before data) is exercised on its own.

const _passphrase = 'correct horse';

Uint8List _vector(String file) => File('test/ssh_agent/vectors/$file').readAsBytesSync();

Uint8List _rawFromPem(Uint8List pem) {
  final text = latin1.decode(pem);
  final body = text.split('\n').where((line) => line.isNotEmpty && !line.startsWith('-----')).join();
  return base64.decode(body);
}

Uint8List _pem(Uint8List raw) {
  final encoded = base64.encode(raw);
  final lines = <String>[];
  for (var i = 0; i < encoded.length; i += 70) {
    lines.add(encoded.substring(i, i + 70 > encoded.length ? encoded.length : i + 70));
  }
  return Uint8List.fromList(
    ascii.encode(
      '-----BEGIN OPENSSH PRIVATE KEY-----\n${lines.join('\n')}\n'
      '-----END OPENSSH PRIVATE KEY-----\n',
    ),
  );
}

/// Builds a raw openssh-key-v1 blob from its parts.
Uint8List _raw({
  String cipher = 'none',
  String kdf = 'none',
  Uint8List? kdfOptions,
  int keyCount = 1,
  required List<Uint8List> publicBlobs,
  required Uint8List encrypted,
  Uint8List? tag,
  List<int> trailing = const [],
}) {
  final writer = SshWriter()
    ..writeRaw(Uint8List.fromList([...utf8.encode('openssh-key-v1'), 0]))
    ..writeStringUtf8(cipher)
    ..writeStringUtf8(kdf)
    ..writeString(kdfOptions ?? Uint8List(0))
    ..writeUint32(keyCount);
  for (final blob in publicBlobs) {
    writer.writeString(blob);
  }
  writer.writeString(encrypted);
  if (tag != null) writer.writeRaw(tag);
  writer.writeRaw(trailing);
  return writer.toBytes();
}

Uint8List _bcryptOptions(Uint8List salt, int rounds) =>
    (SshWriter()
          ..writeString(salt)
          ..writeUint32(rounds))
        .toBytes();

/// The private section of an unencrypted ed25519 key, with [padding] appended.
Uint8List _ed25519Section(SshEd25519PrivateKey key, {String comment = 'c', List<int>? padding}) {
  final pk = key.publicKey.ed25519Key!;
  final sk = Uint8List(64)
    ..setRange(0, 32, key.seed)
    ..setRange(32, 64, pk);
  final writer = SshWriter()
    ..writeUint32(0x01020304)
    ..writeUint32(0x01020304)
    ..writeStringUtf8('ssh-ed25519')
    ..writeString(pk)
    ..writeString(sk)
    ..writeStringUtf8(comment);
  final bytes = writer.toBytes();
  return Uint8List.fromList([
    ...bytes,
    ...(padding ?? [1, 2, 3, 4]),
  ]);
}

SshEd25519PrivateKey _ed25519Fixture() {
  final result = parseSshKeyFile(_vector('openssh/ed25519-256_plain'));
  return (result as SshKeyParsed).key as SshEd25519PrivateKey;
}

void main() {
  group('reading', () {
    test('an unencrypted file parses with its comment and public key', () {
      final file = parseOpenSshPrivateKey(_vector('openssh/ed25519-256_plain'));
      expect(file.encrypted, isFalse);
      expect(file.key, isA<SshEd25519PrivateKey>());
      expect(file.key.comment, isNotNull);
    });

    test('a file holding two keys is invalid', () {
      final key = _ed25519Fixture();
      final section = _ed25519Section(key);
      final pub = key.publicKey.blob;
      final raw = _raw(keyCount: 2, publicBlobs: [pub, pub], encrypted: section);
      final result = parseSshKeyFile(_pem(raw));
      expect(result, isA<SshKeyInvalid>());
    });

    test('the exact key count of one is needed: zero keys is invalid', () {
      final key = _ed25519Fixture();
      final raw = _raw(keyCount: 0, publicBlobs: const [], encrypted: _ed25519Section(key));
      expect(parseSshKeyFile(_pem(raw)), isA<SshKeyInvalid>());
    });

    test('trailing bytes after the private section are invalid', () {
      final key = _ed25519Fixture();
      final raw = _raw(publicBlobs: [key.publicKey.blob], encrypted: _ed25519Section(key), trailing: [0, 0]);
      expect(parseSshKeyFile(_pem(raw)), isA<SshKeyInvalid>());
    });

    test('bad padding (a byte out of sequence) is invalid, and so is a wrong check int pair', () {
      final key = _ed25519Fixture();
      final badPadding = _raw(
        publicBlobs: [key.publicKey.blob],
        encrypted: _ed25519Section(key, padding: [1, 2, 9]),
      );
      expect(parseSshKeyFile(_pem(badPadding)), isA<SshKeyInvalid>());

      final section = _ed25519Section(key);
      section[3] ^= 1; // the second check int now differs from the first
      final badCheck = _raw(publicBlobs: [key.publicKey.blob], encrypted: section);
      expect(parseSshKeyFile(_pem(badCheck)), isA<SshKeyInvalid>());
    });

    test('a private key that does not match the public key in the header is invalid', () {
      final key = _ed25519Fixture();
      final other = _ed25519Fixture();
      final otherPublic = Uint8List.fromList(other.publicKey.blob);
      otherPublic[otherPublic.length - 1] ^= 1; // a different public key in the header
      final raw = _raw(publicBlobs: [otherPublic], encrypted: _ed25519Section(key));
      expect(parseSshKeyFile(_pem(raw)), isA<SshKeyInvalid>());
    });

    test('a public key header of an unsupported type is reported as unsupported, before any passphrase', () {
      final dsaBlob = _vector('unsupported/dsa-1024_plain');
      final result = parseSshKeyFile(dsaBlob, passphrase: _passphrase);
      expect(result, isA<SshKeyUnsupportedType>());
    });

    test('an unknown cipher, or a cipher without a KDF, is invalid', () {
      final key = _ed25519Fixture();
      final unknownCipher = _raw(
        cipher: 'aes128-ctr',
        publicBlobs: [key.publicKey.blob],
        encrypted: _ed25519Section(key),
      );
      expect(parseSshKeyFile(_pem(unknownCipher)), isA<SshKeyInvalid>());

      final cipherWithoutKdf = _raw(
        cipher: 'aes256-ctr',
        publicBlobs: [key.publicKey.blob],
        encrypted: _ed25519Section(key),
      );
      expect(parseSshKeyFile(_pem(cipherWithoutKdf)), isA<SshKeyInvalid>());
    });

    test('an encrypted block that is not a multiple of the block size is invalid', () {
      final key = _ed25519Fixture();
      final section = _ed25519Section(key, padding: [1, 2, 3]);
      final raw = _raw(
        cipher: 'aes256-ctr',
        kdf: 'bcrypt',
        kdfOptions: _bcryptOptions(Uint8List(16)..fillRange(0, 16, 7), 1),
        publicBlobs: [key.publicKey.blob],
        encrypted: section.sublist(0, section.length - 1),
      );
      expect(parseSshKeyFile(_pem(raw), passphrase: _passphrase), isA<SshKeyInvalid>());
    });

    test('an encrypted length longer than the file is invalid', () {
      final key = _ed25519Fixture();
      final raw = _raw(publicBlobs: [key.publicKey.blob], encrypted: _ed25519Section(key));
      // Overwrite the encrypted length (the uint32 right before the encrypted bytes) with a larger value.
      final reader = SshReader(raw);
      reader.readBytes(15);
      reader.readString();
      reader.readString();
      reader.readString();
      reader.readUint32();
      reader.readString();
      final lengthOffset = reader.position;
      raw.buffer.asByteData().setUint32(lengthOffset, 0x7fffffff);
      expect(parseSshKeyFile(_pem(raw)), isA<SshKeyInvalid>());
    });

    test('the file must be PEM armoured with the right begin and end lines', () {
      final key = _ed25519Fixture();
      final raw = _raw(publicBlobs: [key.publicKey.blob], encrypted: _ed25519Section(key));
      final pem = latin1.decode(_pem(raw));
      expect(
        parseSshKeyFile(Uint8List.fromList(latin1.encode(pem.replaceFirst('-----END', '-----FIN')))),
        isA<SshKeyInvalid>(),
      );
      expect(parseSshKeyFile(Uint8List.fromList(latin1.encode(pem.replaceAll('\n', '\r\n')))), isA<SshKeyParsed>());
    });
  });

  group('KDF limits', () {
    test('rounds above the limit are refused before bcrypt runs', () {
      final key = _ed25519Fixture();
      final raw = _raw(
        cipher: 'aes256-ctr',
        kdf: 'bcrypt',
        kdfOptions: _bcryptOptions(Uint8List.fromList(List.filled(16, 1)), sshBcryptMaxRounds + 1),
        publicBlobs: [key.publicKey.blob],
        encrypted: Uint8List(_ed25519Section(key).length + 16),
      );
      final stopwatch = Stopwatch()..start();
      final result = parseSshKeyFile(_pem(raw), passphrase: _passphrase);
      stopwatch.stop();
      expect(result, isA<SshKeyInvalid>());
      expect(stopwatch.elapsedMilliseconds, lessThan(1000));
    });

    test('a huge rounds value (2^32 - 1) is refused without running', () {
      final key = _ed25519Fixture();
      final raw = _raw(
        cipher: 'aes256-ctr',
        kdf: 'bcrypt',
        kdfOptions: _bcryptOptions(Uint8List.fromList(List.filled(16, 1)), 0xFFFFFFFF),
        publicBlobs: [key.publicKey.blob],
        encrypted: Uint8List(48),
      );
      final stopwatch = Stopwatch()..start();
      expect(parseSshKeyFile(_pem(raw), passphrase: _passphrase), isA<SshKeyInvalid>());
      stopwatch.stop();
      expect(stopwatch.elapsedMilliseconds, lessThan(1000));
    });

    test('zero rounds and an empty salt are invalid', () {
      final key = _ed25519Fixture();
      final zeroRounds = _raw(
        cipher: 'aes256-ctr',
        kdf: 'bcrypt',
        kdfOptions: _bcryptOptions(Uint8List.fromList(List.filled(16, 1)), 0),
        publicBlobs: [key.publicKey.blob],
        encrypted: Uint8List(48),
      );
      expect(parseSshKeyFile(_pem(zeroRounds), passphrase: _passphrase), isA<SshKeyInvalid>());
      final emptySalt = _raw(
        cipher: 'aes256-ctr',
        kdf: 'bcrypt',
        kdfOptions: _bcryptOptions(Uint8List(0), 1),
        publicBlobs: [key.publicKey.blob],
        encrypted: Uint8List(48),
      );
      expect(parseSshKeyFile(_pem(emptySalt), passphrase: _passphrase), isA<SshKeyInvalid>());
    });
  });

  group('AEAD ciphers', () {
    // The tag sits after the length-prefixed encrypted block (sshkey.c private2_decrypt). Offsets come from the
    // structure of the fixture, read here with SshReader.
    ({int start, int length}) encryptedBlock(Uint8List raw) {
      final reader = SshReader(raw);
      reader.readBytes(15);
      reader.readString();
      reader.readString();
      reader.readString();
      reader.readUint32();
      reader.readString();
      final length = reader.readUint32();
      return (start: reader.position, length: length);
    }

    for (final file in [
      'openssh/ed25519-256_aes256-gcm',
      'openssh/ed25519-256_chacha20-poly1305',
      'openssh/rsa-2048_aes256-gcm',
      'openssh/rsa-2048_chacha20-poly1305',
    ]) {
      test('$file: the file opens with the passphrase', () {
        expect(parseSshKeyFile(_vector(file), passphrase: _passphrase), isA<SshKeyParsed>());
      });

      test('$file: a flipped tag byte is a wrong passphrase, not an invalid file', () {
        final raw = _rawFromPem(_vector(file));
        final block = encryptedBlock(raw);
        raw[block.start + block.length + 5] ^= 0x40;
        expect(parseSshKeyFile(_pem(raw), passphrase: _passphrase), isA<SshKeyWrongPassphrase>());
      });

      test('$file: a flipped ciphertext byte fails the tag and is a wrong passphrase', () {
        final raw = _rawFromPem(_vector(file));
        final block = encryptedBlock(raw);
        raw[block.start + 1] ^= 0x01;
        expect(parseSshKeyFile(_pem(raw), passphrase: _passphrase), isA<SshKeyWrongPassphrase>());
      });

      test('$file: a truncated tag is invalid', () {
        final raw = _rawFromPem(_vector(file));
        final block = encryptedBlock(raw);
        final cut = raw.sublist(0, block.start + block.length + 8);
        expect(parseSshKeyFile(_pem(cut), passphrase: _passphrase), isA<SshKeyInvalid>());
      });
    }

    test('a wrong passphrase is reported as wrongPassphrase for CTR (check ints) as well', () {
      expect(
        parseSshKeyFile(_vector('openssh/ed25519-256_aes256-ctr'), passphrase: 'nope'),
        isA<SshKeyWrongPassphrase>(),
      );
    });
  });

  group('the sshkey.c private section layouts', () {
    test('ecdsa keys: curve, point and mpint d are read, and the point must match d (validate)', () {
      final result = parseSshKeyFile(_vector('openssh/ecdsa-384_plain'));
      expect(result, isA<SshKeyParsed>());
      final key = (result as SshKeyParsed).key as SshEcdsaPrivateKey;
      expect(key.curve, SshEcdsaCurve.nistp384);
      key.validate();
    });

    test('rsa keys: n, e, d, iqmp, p, q are read and validated', () {
      final result = parseSshKeyFile(_vector('openssh/rsa-3072_plain'));
      expect(result, isA<SshKeyParsed>());
      final key = (result as SshKeyParsed).key as SshRsaPrivateKey;
      expect(key.publicKey.rsaModulusBits, 3072);
      key.validate();
    });
  });

  test('wiped keys refuse their secrets', () {
    final key = _ed25519Fixture();
    key.wipe();
    expect(key.isWiped, isTrue);
    expect(() => key.seed, throwsStateError);
  });

  test('the rounds limit and the default round count match the OpenSSH constants', () {
    expect(sshBcryptMaxRounds, 1 << 20);
    expect(isAcceptableBcryptRounds(sshBcryptMaxRounds), isTrue);
    expect(isAcceptableBcryptRounds(sshBcryptMaxRounds + 1), isFalse);
    expect(isAcceptableBcryptRounds(0), isFalse);
    expect(sshBcryptDefaultRounds, 16);
  });

  test('bcryptPbkdf refuses parameters OpenSSH refuses', () {
    expect(() => bcryptPbkdf(Uint8List(0), Uint8List(16), 32, 1), throwsArgumentError);
    expect(() => bcryptPbkdf(Uint8List(1), Uint8List(0), 32, 1), throwsArgumentError);
    expect(() => bcryptPbkdf(Uint8List(1), Uint8List(16), 0, 1), throwsArgumentError);
    expect(() => bcryptPbkdf(Uint8List(1), Uint8List(16), 32, 0), throwsArgumentError);
  });

  test('a file written with a passphrase reads back with the same key', () {
    final key = _ed25519Fixture();
    final written = writeOpenSshPrivateKey(key, passphrase: _passphrase, rounds: 2, random: Random(7));
    final parsed = parseSshKeyFile(written, passphrase: _passphrase);
    expect(parsed, isA<SshKeyParsed>());
    expect((parsed as SshKeyParsed).key.publicKey.fingerprintSha256(), key.publicKey.fingerprintSha256());
  });
}
