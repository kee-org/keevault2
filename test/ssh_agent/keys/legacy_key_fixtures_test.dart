import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:argon2_ffi_base/argon2_ffi_base.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kdf/argon2_factory.dart';
import 'package:keevault/ssh_agent/keys/key_file.dart';

// Every PEM, PKCS#8 and PPK entry of the generated vector manifest (tool/ssh_agent_vectors/run.sh) must parse with the
// manifest's passphrase, fingerprint, public key line and key type. Ed25519 entries (PKCS#8 and PPK) need the async
// parser; the synchronous parser must report SshKeyNeedsAsync for them.

final List<Map<String, dynamic>> _entries =
    (jsonDecode(File('test/ssh_agent/vectors/manifest.json').readAsStringSync())['files'] as List)
        .cast<Map<String, dynamic>>();

Uint8List _fixture(String file) => File('test/ssh_agent/vectors/$file').readAsBytesSync();

// Encrypted PPK v3 files need Argon2. The native library is found the way test/argon2_ffi_test.dart finds it
// (ARGON2_FFI_LIB, or a `flutter build linux` bundle). Without it the v3 entries are skipped.
String? _findLibrary() {
  final fromEnv = Platform.environment['ARGON2_FFI_LIB'];
  if (fromEnv != null && File(fromEnv).existsSync()) return fromEnv;
  for (final mode in ['release', 'debug', 'profile']) {
    final f = File('build/linux/x64/$mode/bundle/lib/libargon2_ffi_plugin.so');
    if (f.existsSync()) return f.absolute.path;
  }
  return null;
}

void main() {
  final argonLibrary = _findLibrary();
  if (argonLibrary != null) {
    setUpAll(() => argon2ForTesting = Argon2FfiFlutter(resolveLibrary: (_) => argonLibrary));
    tearDownAll(() => argon2ForTesting = null);
  }

  final entries = _entries
      .where((e) => (e['format'] == 'pem' || e['format'] == 'pkcs8' || e['format'] == 'ppk') && e['expect'] == 'parse')
      .toList();

  test('the manifest has PEM, PKCS#8 and PPK entries to check', () {
    expect(entries.length, greaterThanOrEqualTo(28));
  });

  for (final entry in entries) {
    final file = entry['file'] as String;
    final passphrase = entry['passphrase'] as String?;
    final encrypted = entry['cipher'] != 'none';

    final needsArgon2 = entry['format'] == 'ppk' && entry['ppk_version'] == '3' && encrypted;
    test(file, () async {
      final bytes = _fixture(file);
      final result = await parseSshKeyFileAsync(bytes, passphrase: passphrase);
      expect(result, isA<SshKeyParsed>(), reason: '$file did not parse: $result');
      final parsed = result as SshKeyParsed;
      expect(parsed.encrypted, encrypted);
      expect(parsed.key.publicKey.fingerprintSha256(), entry['fingerprint']);
      expect(parsed.key.publicKey.authorizedKeysLine(), entry['public_key']);
      expect(parsed.key.type.wireName, entry['key_type']);
      parsed.key.wipe();

      if (encrypted) {
        expect(parseSshKeyFile(bytes), isA<SshKeyNeedsPassphrase>());
        expect(
          parseSshKeyFile(bytes, passphrase: 'wrong horse'),
          anyOf(isA<SshKeyWrongPassphrase>(), isA<SshKeyNeedsAsync>()),
        );
        final wrong = await parseSshKeyFileAsync(bytes, passphrase: 'wrong horse');
        expect(wrong, isA<SshKeyWrongPassphrase>());
      }
    }, skip: needsArgon2 && argonLibrary == null ? 'native argon2 library not found (set ARGON2_FFI_LIB)' : false);
  }

  test('the PKCS#8 plain RSA fixture parses synchronously with the manifest fingerprint', () {
    final entry = _entries.firstWhere((e) => e['file'] == 'pkcs8/rsa-2048_plain.pem');
    final result = parseSshKeyFile(_fixture('pkcs8/rsa-2048_plain.pem'));
    expect(result, isA<SshKeyParsed>());
    expect((result as SshKeyParsed).key.publicKey.fingerprintSha256(), entry['fingerprint']);
  });

  test('Ed25519 PKCS#8 and PPK fixtures report SshKeyNeedsAsync from the synchronous parser', () {
    final ed = _entries.where(
      (e) =>
          e['key_type'] == 'ssh-ed25519' && (e['format'] == 'pkcs8' || e['format'] == 'ppk') && e['expect'] == 'parse',
    );
    for (final entry in ed) {
      final file = entry['file'] as String;
      if (entry['cipher'] != 'none') continue;
      final result = parseSshKeyFile(_fixture(file));
      expect(result, isA<SshKeyNeedsAsync>(), reason: file);
    }
  });
}
