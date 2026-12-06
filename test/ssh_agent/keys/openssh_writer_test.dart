import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/keys/key_file.dart';
import 'package:keevault/ssh_agent/keys/openssh_key.dart';
import 'package:keevault/ssh_agent/keys/private_key.dart';

// Round trips through writeOpenSshPrivateKey and parseSshKeyFile for every supported key type. The ssh-keygen
// interop check is in openssh_ssh_keygen_test.dart.

const _passphrase = 'correct horse';

SshPrivateKey _keyFrom(String file) {
  final result = parseSshKeyFile(File('test/ssh_agent/vectors/$file').readAsBytesSync());
  return (result as SshKeyParsed).key;
}

void main() {
  final plainFixtures = [
    'openssh/ed25519-256_plain',
    'openssh/ecdsa-256_plain',
    'openssh/ecdsa-384_plain',
    'openssh/ecdsa-521_plain',
    'openssh/rsa-2048_plain',
  ];

  for (final file in plainFixtures) {
    test('$file: unencrypted write reads back with the same key and comment', () {
      final key = _keyFrom(file);
      final written = writeOpenSshPrivateKey(key, random: Random(1));
      final result = parseSshKeyFile(written);
      expect(result, isA<SshKeyParsed>());
      final parsed = result as SshKeyParsed;
      expect(parsed.encrypted, isFalse);
      expect(parsed.key.type, key.type);
      expect(parsed.key.publicKey.blob, key.publicKey.blob);
      expect(parsed.key.comment, key.comment);
    });
  }

  test('the unencrypted file starts with the PEM begin line and ends with the end line', () {
    final written = String.fromCharCodes(writeOpenSshPrivateKey(_keyFrom('openssh/ed25519-256_plain')));
    expect(written, startsWith('-----BEGIN OPENSSH PRIVATE KEY-----\n'));
    expect(written, endsWith('-----END OPENSSH PRIVATE KEY-----\n'));
    for (final line in written.split('\n').where((l) => !l.startsWith('-----') && l.isNotEmpty)) {
      expect(line.length, lessThanOrEqualTo(70));
    }
  });

  for (final file in ['openssh/ed25519-256_plain', 'openssh/ecdsa-256_plain', 'openssh/rsa-2048_plain']) {
    test('$file: bcrypt + aes256-ctr write reads back, and a wrong passphrase is refused', () {
      final key = _keyFrom(file);
      final written = writeOpenSshPrivateKey(key, passphrase: _passphrase, rounds: 4, random: Random(2));
      final text = String.fromCharCodes(written);
      expect(text, contains('-----BEGIN OPENSSH PRIVATE KEY-----'));

      expect(parseSshKeyFile(written), isA<SshKeyNeedsPassphrase>());
      expect(parseSshKeyFile(written, passphrase: 'wrong'), isA<SshKeyWrongPassphrase>());
      final result = parseSshKeyFile(written, passphrase: _passphrase);
      expect(result, isA<SshKeyParsed>());
      final parsed = result as SshKeyParsed;
      expect(parsed.encrypted, isTrue);
      expect(parsed.key.publicKey.blob, key.publicKey.blob);
      expect(parsed.key.comment, key.comment);
    });
  }

  test('the random salt and check ints make two encrypted writes of the same key differ', () {
    final key = _keyFrom('openssh/ed25519-256_plain');
    final a = writeOpenSshPrivateKey(key, passphrase: _passphrase, rounds: 2, random: Random(3));
    final b = writeOpenSshPrivateKey(key, passphrase: _passphrase, rounds: 2, random: Random(4));
    expect(a, isNot(equals(b)));
  });

  test('a rounds count the reader would refuse is refused by the writer too', () {
    final key = _keyFrom('openssh/ed25519-256_plain');
    expect(() => writeOpenSshPrivateKey(key, passphrase: _passphrase, rounds: 0), throwsArgumentError);
    expect(() => writeOpenSshPrivateKey(key, passphrase: _passphrase, rounds: (1 << 20) + 1), throwsArgumentError);
  });

  test('an empty passphrase writes an unencrypted file', () {
    final key = _keyFrom('openssh/ed25519-256_plain');
    final written = writeOpenSshPrivateKey(key, passphrase: '', random: Random(5));
    final result = parseSshKeyFile(written);
    expect(result, isA<SshKeyParsed>());
    expect((result as SshKeyParsed).encrypted, isFalse);
  });

  test('the round trip keeps a non-ASCII comment', () {
    final key = _keyFrom('openssh/ed25519-256_plain') as SshEd25519PrivateKey;
    final commented = SshEd25519PrivateKey(seed: key.seed, publicKey: key.publicKey.ed25519Key!, comment: 'café key');
    final written = writeOpenSshPrivateKey(commented, passphrase: _passphrase, rounds: 2, random: Random(6));
    final result = parseSshKeyFile(written, passphrase: _passphrase) as SshKeyParsed;
    expect(result.key.comment, 'café key');
  });
}
