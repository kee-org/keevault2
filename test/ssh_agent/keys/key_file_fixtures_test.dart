import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/keys/key_file.dart';
import 'package:keevault/ssh_agent/keys/key_type.dart';
import 'package:keevault/ssh_agent/keys/public_key.dart';

// Every OpenSSH entry in the generated vector manifest (tool/ssh_agent_vectors/run.sh, produced by ssh-keygen) must
// parse with the manifest's fingerprint, and the DSA entry must give the unsupported result.

const _passphrase = 'correct horse';

final List<Map<String, dynamic>> _entries =
    (jsonDecode(File('test/ssh_agent/vectors/manifest.json').readAsStringSync())['files'] as List)
        .cast<Map<String, dynamic>>();

Uint8List _fixture(String file) => File('test/ssh_agent/vectors/$file').readAsBytesSync();

void main() {
  final openSshKeys = _entries.where((e) => e['format'] == 'openssh' && e['expect'] == 'parse').toList();

  test('the manifest has OpenSSH key entries to check', () {
    expect(openSshKeys.length, greaterThanOrEqualTo(20));
  });

  group('every OpenSSH private key fixture', () {
    for (final entry in openSshKeys) {
      final file = entry['file'] as String;
      final encrypted = entry['cipher'] != 'none';

      test(file, () {
        final bytes = _fixture(file);
        final result = parseSshKeyFile(bytes, passphrase: encrypted ? _passphrase : null);
        expect(result, isA<SshKeyParsed>(), reason: 'file $file did not parse');
        final parsed = result as SshKeyParsed;
        expect(parsed.format, SshKeyFileFormat.openssh);
        expect(parsed.encrypted, encrypted);
        expect(parsed.key.publicKey.fingerprintSha256(), entry['fingerprint']);
        expect(parsed.key.publicKey.authorizedKeysLine(), entry['public_key']);
        expect(parsed.key.type.wireName, entry['key_type']);
        parsed.key.wipe();
      });

      if (encrypted) {
        test('$file needs a passphrase when none is given, and rejects a wrong one', () {
          final bytes = _fixture(file);
          expect(parseSshKeyFile(bytes), isA<SshKeyNeedsPassphrase>());
          expect(parseSshKeyFile(bytes, passphrase: ''), isA<SshKeyNeedsPassphrase>());
          expect(parseSshKeyFile(bytes, passphrase: 'wrong horse'), isA<SshKeyWrongPassphrase>());
        });
      }
    }
  });

  test('the DSA fixture is reported as an unsupported type, not as invalid', () {
    final entry = _entries.firstWhere((e) => e['file'] == 'unsupported/dsa-1024_plain');
    final result = parseSshKeyFile(_fixture(entry['file'] as String));
    expect(result, isA<SshKeyUnsupportedType>());
    expect((result as SshKeyUnsupportedType).wireName, 'ssh-dss');
  });

  test('the FIDO sk-ssh-ed25519 public key is recognised as a public key, not a private key', () {
    final result = parseSshKeyFile(_fixture('unsupported/sk-ssh-ed25519.pub'));
    expect(result, isA<SshKeyInvalid>());
  });

  group('certificates in the manifest (public files, fingerprint of the certified key)', () {
    final certs = _entries.where((e) => e['format'] == 'openssh-cert').toList();
    for (final entry in certs) {
      test(entry['file'] as String, () {
        final line = utf8.decode(_fixture(entry['file'] as String));
        final key = SshPublicKey.parseAuthorizedKeysLine(line);
        expect(key, isA<SshCertificate>());
        expect(key.fingerprintSha256(), entry['fingerprint']);
        expect(key.type.certificate, isTrue);
      });
    }
  });

  test('a plain public key file from the manifest has the same fingerprint as its private key', () {
    final pub = utf8.decode(_fixture('openssh/ed25519-256_plain.pub'));
    final key = SshPublicKey.parseAuthorizedKeysLine(pub);
    final entry = _entries.firstWhere((e) => e['file'] == 'openssh/ed25519-256_plain');
    expect(key.fingerprintSha256(), entry['fingerprint']);
    expect(key.type, SshKeyType.ed25519);
  });
}
