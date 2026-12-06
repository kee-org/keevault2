@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/keys/key_file.dart';
import 'package:keevault/ssh_agent/keys/key_generator.dart';
import 'package:keevault/ssh_agent/keys/key_generator_background.dart';
import 'package:keevault/ssh_agent/keys/key_type.dart';
import 'package:keevault/ssh_agent/keys/openssh_key.dart';
import 'package:keevault/ssh_agent/keys/private_key.dart';

// Interoperability for generated keys: OpenSSH's ssh-keygen must read the files that Kee Vault writes for them and print
// the same public key. Also covers the background (isolate) generator, which is VM-only. Skipped when ssh-keygen is absent.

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

void main() {
  final haveSshKeygen = _haveSshKeygen();
  late Directory dir;

  setUpAll(() {
    dir = Directory.systemTemp.createTempSync('kv-keygen-gen-');
  });

  tearDownAll(() {
    dir.deleteSync(recursive: true);
  });

  Future<String> writeKey(SshPrivateKey key, String name, {String? passphrase}) async {
    final path = '${dir.path}/$name';
    File(path).writeAsBytesSync(writeOpenSshPrivateKey(key, passphrase: passphrase, rounds: 16));
    // ssh-keygen refuses private keys that other users can read.
    Process.runSync('chmod', ['600', path]);
    return path;
  }

  for (final type in [SshKeyGenerationType.ed25519, SshKeyGenerationType.rsa3072]) {
    group('${type.name} key written by Kee Vault', () {
      test('ssh-keygen -y prints the same public key, unencrypted', () async {
        final key = await generateSshKey(type, comment: 'generated');
        final path = await writeKey(key, 'plain_${type.name}');
        final result = Process.runSync('ssh-keygen', ['-y', '-f', path]);
        expect(result.exitCode, 0, reason: 'ssh-keygen stderr: ${result.stderr}');
        final printed = (result.stdout as String).trim();
        expect(_typeAndBlob(printed), _typeAndBlob(key.publicKey.authorizedKeysLine()));
      }, skip: haveSshKeygen ? false : 'ssh-keygen is not installed');

      test('ssh-keygen -y -P prints the same public key, encrypted with bcrypt and aes256-ctr', () async {
        final key = await generateSshKey(type, comment: 'generated');
        final path = await writeKey(key, 'enc_${type.name}', passphrase: _passphrase);
        final result = Process.runSync('ssh-keygen', ['-y', '-P', _passphrase, '-f', path]);
        expect(result.exitCode, 0, reason: 'ssh-keygen stderr: ${result.stderr}');
        final printed = (result.stdout as String).trim();
        expect(_typeAndBlob(printed), _typeAndBlob(key.publicKey.authorizedKeysLine()));
      }, skip: haveSshKeygen ? false : 'ssh-keygen is not installed');

      test('the written file reads back to the same fingerprint with and without passphrase', () async {
        final key = await generateSshKey(type);
        final fingerprint = key.publicKey.fingerprintSha256();
        final plain = await parseSshKeyFileAsync(Uint8List.fromList(writeOpenSshPrivateKey(key)));
        expect((plain as SshKeyParsed).key.publicKey.fingerprintSha256(), fingerprint);
        final encrypted = writeOpenSshPrivateKey(key, passphrase: _passphrase, rounds: 16);
        expect(await parseSshKeyFileAsync(encrypted), isA<SshKeyNeedsPassphrase>());
        final opened = await parseSshKeyFileAsync(encrypted, passphrase: _passphrase);
        expect((opened as SshKeyParsed).encrypted, isTrue);
        expect(opened.key.publicKey.fingerprintSha256(), fingerprint);
      });
    });
  }

  group('generateSshKeyInBackground', () {
    test('an ed25519 key from the isolate is valid and has the same shape', () async {
      final key = await generateSshKeyInBackground(SshKeyGenerationType.ed25519, comment: 'isolate');
      expect(key.type, SshKeyType.ed25519);
      expect(key.comment, 'isolate');
      expect(key.publicKey.ed25519Key!.length, 32);
      final file = writeOpenSshPrivateKey(key);
      expect((await parseSshKeyFileAsync(file) as SshKeyParsed).key.publicKey.blob, key.publicKey.blob);
    });
  });
}
