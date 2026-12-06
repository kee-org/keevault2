import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/keys/bcrypt_pbkdf.dart';
import 'package:keevault/ssh_agent/keys/key_file.dart';

// Format detection and the result type of parseSshKeyFile for truncated legacy headers, and the bcrypt_pbkdf entry
// checks. The full legacy formats are in legacy_key_fixtures_test.dart and legacy_key_file_test.dart.

Uint8List _bytes(String text) => Uint8List.fromList(utf8.encode(text));

void main() {
  group('detectSshKeyFormat', () {
    test('recognises each header', () {
      expect(detectSshKeyFormat(_bytes('-----BEGIN OPENSSH PRIVATE KEY-----\nAAAA')), SshKeyFileFormat.openssh);
      expect(detectSshKeyFormat(_bytes('-----BEGIN RSA PRIVATE KEY-----\n')), SshKeyFileFormat.pemPkcs1Rsa);
      expect(detectSshKeyFormat(_bytes('-----BEGIN EC PRIVATE KEY-----\n')), SshKeyFileFormat.pemSec1Ec);
      expect(detectSshKeyFormat(_bytes('-----BEGIN PRIVATE KEY-----\n')), SshKeyFileFormat.pkcs8);
      expect(detectSshKeyFormat(_bytes('-----BEGIN ENCRYPTED PRIVATE KEY-----\n')), SshKeyFileFormat.pkcs8Encrypted);
      expect(detectSshKeyFormat(_bytes('PuTTY-User-Key-File-3: ssh-ed25519\n')), SshKeyFileFormat.ppk);
    });

    test('skips a byte-order mark and leading whitespace', () {
      final withBom = Uint8List.fromList([0xEF, 0xBB, 0xBF, ..._bytes('\n  -----BEGIN OPENSSH PRIVATE KEY-----')]);
      expect(detectSshKeyFormat(withBom), SshKeyFileFormat.openssh);
    });

    test('a public key line is a public key, a certificate line too', () {
      expect(
        detectSshKeyFormat(_bytes('ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPnRYo6qkDkX8IeUCypUeipG/bxlwBxQf85MBXYLdP44')),
        SshKeyFileFormat.publicKey,
      );
      expect(detectSshKeyFormat(_bytes('ssh-ed25519-cert-v01@openssh.com AAAA user@host')), SshKeyFileFormat.publicKey);
    });

    test('anything else is unknown, including empty input', () {
      expect(detectSshKeyFormat(Uint8List(0)), SshKeyFileFormat.unknown);
      expect(detectSshKeyFormat(_bytes('hello world')), SshKeyFileFormat.unknown);
      expect(detectSshKeyFormat(_bytes('ssh-ed25519')), SshKeyFileFormat.unknown);
    });
  });

  group('parseSshKeyFile for truncated legacy formats (stage 1E parses them; a stub body is invalid)', () {
    for (final header in [
      '-----BEGIN RSA PRIVATE KEY-----\nMIIB\n-----END RSA PRIVATE KEY-----\n',
      '-----BEGIN EC PRIVATE KEY-----\nMHcC\n-----END EC PRIVATE KEY-----\n',
      '-----BEGIN PRIVATE KEY-----\nMIIB\n-----END PRIVATE KEY-----\n',
      '-----BEGIN ENCRYPTED PRIVATE KEY-----\nMIIB\n-----END ENCRYPTED PRIVATE KEY-----\n',
      'PuTTY-User-Key-File-3: ssh-ed25519\n',
    ]) {
      test('"${header.split('\n').first}" with no real body is invalid, not unsupported', () {
        expect(parseSshKeyFile(_bytes(header)), isA<SshKeyInvalid>());
      });
    }

    test('a public key file gives invalid (it holds no private key)', () {
      final result = parseSshKeyFile(File('test/ssh_agent/vectors/openssh/ed25519-256_plain.pub').readAsBytesSync());
      expect(result, isA<SshKeyInvalid>());
    });

    test('unknown content gives invalid', () {
      expect(parseSshKeyFile(_bytes('not a key')), isA<SshKeyInvalid>());
    });
  });

  group('bcryptPbkdf', () {
    test('returns the requested length, deterministically', () {
      final password = _bytes('pw');
      final salt = Uint8List.fromList(List.generate(16, (i) => i));
      for (final length in [1, 32, 33, 48, 64, 100]) {
        final first = bcryptPbkdf(password, salt, length, 2);
        expect(first.length, length);
        expect(bcryptPbkdf(password, salt, length, 2), first);
      }
    });

    test('depends on the password, the salt and the rounds', () {
      final salt = Uint8List.fromList(List.generate(16, (i) => i));
      final base = bcryptPbkdf(_bytes('pw'), salt, 48, 2);
      expect(bcryptPbkdf(_bytes('pX'), salt, 48, 2), isNot(equals(base)));
      expect(
        bcryptPbkdf(_bytes('pw'), Uint8List.fromList(List.generate(16, (i) => i + 1)), 48, 2),
        isNot(equals(base)),
      );
      expect(bcryptPbkdf(_bytes('pw'), salt, 48, 3), isNot(equals(base)));
    });
  });
}
