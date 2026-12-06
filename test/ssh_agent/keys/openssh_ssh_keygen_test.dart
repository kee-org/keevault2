@TestOn('vm')
library;

import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/keys/key_file.dart';
import 'package:keevault/ssh_agent/keys/openssh_key.dart';
import 'package:keevault/ssh_agent/keys/private_key.dart';

// Interoperability: files written by writeOpenSshPrivateKey must be read by OpenSSH's own ssh-keygen, which prints the
// same public key and fingerprint. Skipped when ssh-keygen is not installed.

const _passphrase = 'correct horse';

bool _haveSshKeygen() {
  try {
    Process.runSync('ssh-keygen', ['-V']);
    return true;
  } on ProcessException {
    return false;
  }
}

/// The first two fields of an authorized_keys line (type and base64), ignoring any comment.
String _typeAndBlob(String line) => line.trim().split(RegExp(r'\s+')).take(2).join(' ');

SshPrivateKey _keyFrom(String file) {
  final result = parseSshKeyFile(File('test/ssh_agent/vectors/$file').readAsBytesSync());
  return (result as SshKeyParsed).key;
}

void main() {
  final haveSshKeygen = _haveSshKeygen();
  late Directory dir;

  setUpAll(() {
    dir = Directory.systemTemp.createTempSync('kv-ssh-keygen-');
  });

  tearDownAll(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  // ssh-keygen refuses private key files that others can read, so the test files are made 0600 (chmod is the one POSIX
  // tool needed here; the test is skipped where ssh-keygen is missing).
  File writeFile(String name, List<int> bytes) {
    final file = File('${dir.path}/$name')..writeAsBytesSync(bytes);
    Process.runSync('chmod', ['600', file.path]);
    return file;
  }

  for (final file in ['openssh/ed25519-256_plain', 'openssh/ecdsa-256_plain', 'openssh/rsa-2048_plain']) {
    test('$file: ssh-keygen -y prints the same public key for an unencrypted write', () {
      final key = _keyFrom(file);
      final path = writeFile('plain-${key.type.wireName}', writeOpenSshPrivateKey(key, random: Random(11))).path;
      final result = Process.runSync('ssh-keygen', ['-y', '-f', path]);
      expect(result.exitCode, 0, reason: result.stderr.toString());
      expect(_typeAndBlob(result.stdout as String), _typeAndBlob(key.publicKey.authorizedKeysLine()));
    }, skip: haveSshKeygen ? false : 'ssh-keygen is not installed');

    test('$file: ssh-keygen -y -P reads a bcrypt + aes256-ctr write', () {
      final key = _keyFrom(file);
      final bytes = writeOpenSshPrivateKey(key, passphrase: _passphrase, rounds: 16, random: Random(12));
      final path = writeFile('enc-${key.type.wireName}', bytes).path;
      final result = Process.runSync('ssh-keygen', ['-y', '-P', _passphrase, '-f', path]);
      expect(result.exitCode, 0, reason: result.stderr.toString());
      expect(_typeAndBlob(result.stdout as String), _typeAndBlob(key.publicKey.authorizedKeysLine()));
    }, skip: haveSshKeygen ? false : 'ssh-keygen is not installed');
  }

  test('ssh-keygen -l reports the same fingerprint for an encrypted write', () {
    final key = _keyFrom('openssh/ed25519-256_plain');
    final bytes = writeOpenSshPrivateKey(key, passphrase: _passphrase, rounds: 16, random: Random(13));
    final path = writeFile('fingerprint', bytes).path;
    final result = Process.runSync('ssh-keygen', ['-l', '-P', _passphrase, '-f', path]);
    expect(result.exitCode, 0, reason: result.stderr.toString());
    expect(result.stdout as String, contains(key.publicKey.fingerprintSha256()));
  }, skip: haveSshKeygen ? false : 'ssh-keygen is not installed');
}
