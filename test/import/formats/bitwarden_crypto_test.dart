import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:argon2_ffi_base/argon2_ffi_base.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/import/formats/bitwarden.dart';
import 'package:keevault/import/formats/bitwarden_crypto.dart';
import 'package:keevault/import/import_exceptions.dart';
import 'package:keevault/import/input/import_input.dart';
import 'package:keevault/kdf/argon2_factory.dart';
import 'package:pointycastle/export.dart';

const _fixturePassword = 'fixture-password';

final _format = BitwardenFormat();

Map<String, dynamic> _fixtureJson(String name) =>
    jsonDecode(File('test/fixtures/import/bitwarden/$name').readAsStringSync()) as Map<String, dynamic>;

ImportInput _input(Map<String, dynamic> json) =>
    ImportInput('export.json', Uint8List.fromList(utf8.encode(jsonEncode(json))));

/// What the fake Argon2 returns: a SHA-256 over the arguments it was given. The tests compute the same value from the
/// parameters they expect, so a wrong argument changes the key and the decryption fails.
Uint8List _fakeArgon2Output(Argon2Arguments args) => Uint8List.fromList(
  crypto.sha256.convert([
    ...args.key,
    ...args.salt,
    ...utf8.encode(
      '|${args.memory}|${args.iterations}|${args.length}|${args.parallelism}|${args.type}|${args.version}',
    ),
  ]).bytes,
);

class _FakeArgon2 extends Argon2 {
  _FakeArgon2();

  Argon2Arguments? last;

  @override
  bool get isFfi => false;

  @override
  bool get isImplemented => true;

  @override
  Uint8List argon2(Argon2Arguments args) => throw UnsupportedError('use argon2Async');

  @override
  Future<Uint8List> argon2Async(Argon2Arguments args) async {
    last = args;
    return _fakeArgon2Output(args);
  }
}

/// AES-256-CBC (PKCS7) then HMAC-SHA256 over iv || ciphertext, as an EncString `2.iv|ct|mac`.
String _encString(String plain, Uint8List encKey, Uint8List macKey, Uint8List iv) {
  final cipher = PaddedBlockCipherImpl(PKCS7Padding(), CBCBlockCipher(AESEngine()));
  cipher.init(
    true,
    PaddedBlockCipherParameters<ParametersWithIV<KeyParameter>, Null>(ParametersWithIV(KeyParameter(encKey), iv), null),
  );
  final ciphertext = cipher.process(Uint8List.fromList(utf8.encode(plain)));
  final mac = crypto.Hmac(crypto.sha256, macKey).convert([...iv, ...ciphertext]).bytes;
  return '2.${base64.encode(iv)}|${base64.encode(ciphertext)}|${base64.encode(mac)}';
}

/// Builds a password-protected container around [inner] for a known [masterKey], with the given KDF fields.
Map<String, dynamic> _container({
  required Uint8List masterKey,
  required String salt,
  required String inner,
  required Map<String, dynamic> kdf,
}) {
  final encKey = hkdfExpandSha256(masterKey, utf8.encode('enc'));
  final macKey = hkdfExpandSha256(masterKey, utf8.encode('mac'));
  return {
    'encrypted': true,
    'passwordProtected': true,
    'salt': salt,
    ...kdf,
    'encKeyValidation_DO_NOT_EDIT': _encString(
      '5c1b8f2e-7d3a-4e6b-9f0c-1a2b3c4d5e6f',
      encKey,
      macKey,
      Uint8List.fromList(List.generate(16, (i) => i)),
    ),
    'data': _encString(inner, encKey, macKey, Uint8List.fromList(List.generate(16, (i) => 15 - i))),
  };
}

/// Replaces the parts of an EncString, e.g. to change its type or flip a bit in the ciphertext.
String _rewrite(String encString, {String? type, void Function(Uint8List ciphertext)? tamper}) {
  final dot = encString.indexOf('.');
  final parts = encString.substring(dot + 1).split('|');
  if (tamper != null) {
    final ciphertext = base64.decode(parts[1]);
    tamper(ciphertext);
    parts[1] = base64.encode(ciphertext);
  }
  return '${type ?? encString.substring(0, dot)}.${parts.join('|')}';
}

/// Flips the lowest bit of the first ciphertext byte.
void _flipFirstByte(Uint8List bytes) => bytes[0] ^= 1;

Map<String, dynamic> _withData(Map<String, dynamic> json, String data) => {...json, 'data': data};

/// The native Argon2 library, found as test/argon2_ffi_test.dart finds it (ARGON2_FFI_LIB, or the Linux bundle)
String? _findArgon2Library() {
  final fromEnv = Platform.environment['ARGON2_FFI_LIB'];
  if (fromEnv != null && File(fromEnv).existsSync()) return fromEnv;
  for (final mode in ['release', 'debug', 'profile']) {
    final f = File('build/linux/x64/$mode/bundle/lib/libargon2_ffi_plugin.so');
    if (f.existsSync()) return f.absolute.path;
  }
  return null;
}

String _hexOf(List<int> bytes) => bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  group('HKDF-Expand (no extract step)', () {
    final prk = Uint8List.fromList(List.generate(32, (i) => i * 7 + 1));

    test('T(1) equals HMAC(prk, info || 0x01) computed independently', () {
      final expected = crypto.Hmac(crypto.sha256, prk).convert([...utf8.encode('enc'), 1]).bytes;
      expect(hkdfExpandSha256(prk, utf8.encode('enc')), expected);
      final expectedMac = crypto.Hmac(crypto.sha256, prk).convert([...utf8.encode('mac'), 1]).bytes;
      expect(hkdfExpandSha256(prk, utf8.encode('mac')), expectedMac);
    });

    test('a longer output is T(1) followed by T(2), where T(2) chains from T(1)', () {
      final t1 = crypto.Hmac(crypto.sha256, prk).convert([...utf8.encode('enc'), 1]).bytes;
      final t2 = crypto.Hmac(crypto.sha256, prk).convert([...t1, ...utf8.encode('enc'), 2]).bytes;
      expect(hkdfExpandSha256(prk, utf8.encode('enc'), length: 64), [...t1, ...t2]);
    });
  });

  group('constantTimeEquals', () {
    test('true for equal lists, including empty ones', () {
      expect(constantTimeEquals([1, 2, 3], [1, 2, 3]), isTrue);
      expect(constantTimeEquals(<int>[], <int>[]), isTrue);
    });

    test('false for a different value in any position', () {
      expect(constantTimeEquals([1, 2, 3], [0, 2, 3]), isFalse);
      expect(constantTimeEquals([1, 2, 3], [1, 2, 0]), isFalse);
      expect(constantTimeEquals([1, 2, 3], [1, 2, 2]), isFalse);
    });

    test('false for different lengths, even when one is a prefix of the other', () {
      expect(constantTimeEquals([1, 2, 3], [1, 2]), isFalse);
      expect(constantTimeEquals([1, 2], [1, 2, 3]), isFalse);
      expect(constantTimeEquals(<int>[], [0]), isFalse);
    });
  });

  group('password-protected export with PBKDF2 (fixture)', () {
    late Map<String, dynamic> container;

    setUpAll(() {
      container = _fixtureJson('bitwarden_encrypted_pbkdf2.json');
    });

    test('decrypts with the password to the unencrypted export JSON', () async {
      final text = await decryptBitwardenExport(container, _fixturePassword);
      final inner = jsonDecode(text) as Map<String, dynamic>;
      final original = _fixtureJson('bitwarden_export.json')..remove('encrypted');
      expect(inner, original);
    });

    test('parse with the password gives the same batch as the unencrypted export', () async {
      final encrypted = await _format.parse(_input(container), password: _fixturePassword);
      final plain = await _format.parse(
        ImportInput(
          'bitwarden_export.json',
          File('test/fixtures/import/bitwarden/bitwarden_export.json').readAsBytesSync(),
        ),
      );

      expect(encrypted.items.map((i) => i.title).toList(), plain.items.map((i) => i.title).toList());
      expect(encrypted.skippedCount, plain.skippedCount);
      expect(encrypted.skippedReasons, plain.skippedReasons);
      expect(encrypted.issues.length, plain.issues.length);
      for (var i = 0; i < plain.items.length; i++) {
        final a = encrypted.items[i];
        final b = plain.items[i];
        expect(a.sourceId, b.sourceId);
        expect(a.groupPath, b.groupPath);
        expect(a.username, b.username);
        expect(a.password, b.password);
        expect(a.urls, b.urls);
        expect(a.otp, b.otp);
        expect(
          a.fields.map((f) => (f.name, f.value, f.protected)).toList(),
          b.fields.map((f) => (f.name, f.value, f.protected)).toList(),
        );
      }
    });

    test('the PBKDF2 derivation does not need the Argon2 hook', () {
      expect(_format.useIsolate(_input(container)), isTrue);
    });

    test('a wrong password throws ImportWrongPassword from decryptBitwardenExport and from parse', () async {
      await expectLater(decryptBitwardenExport(container, 'not-the-password'), throwsA(isA<ImportWrongPassword>()));
      await expectLater(
        _format.parse(_input(container), password: 'not-the-password'),
        throwsA(isA<ImportWrongPassword>()),
      );
    });

    test('a byte flipped in the data ciphertext is a corrupt file, not a wrong password', () async {
      final tampered = _withData(container, _rewrite(container['data'] as String, tamper: _flipFirstByte));
      await expectLater(
        decryptBitwardenExport(tampered, _fixturePassword),
        throwsA(
          isA<ImportFormatException>()
              .having((e) => e.code, 'code', ImportErrorCodes.unrecognised)
              .having((e) => e.detail, 'detail', 'corrupt'),
        ),
      );
      await expectLater(
        _format.parse(_input(tampered), password: _fixturePassword),
        throwsA(isA<ImportFormatException>()),
      );
    });

    test('a byte flipped in the validation string is reported as a wrong password', () async {
      final tampered = {
        ...container,
        'encKeyValidation_DO_NOT_EDIT': _rewrite(
          container['encKeyValidation_DO_NOT_EDIT'] as String,
          tamper: _flipFirstByte,
        ),
      };
      await expectLater(decryptBitwardenExport(tampered, _fixturePassword), throwsA(isA<ImportWrongPassword>()));
    });

    test('an EncString of the wrong type is rejected as a format problem', () async {
      final badData = _withData(container, _rewrite(container['data'] as String, type: '0'));
      await expectLater(
        decryptBitwardenExport(badData, _fixturePassword),
        throwsA(isA<ImportFormatException>().having((e) => e.code, 'code', ImportErrorCodes.unrecognised)),
      );
      final badValidation = {
        ...container,
        'encKeyValidation_DO_NOT_EDIT': _rewrite(container['encKeyValidation_DO_NOT_EDIT'] as String, type: '0'),
      };
      await expectLater(decryptBitwardenExport(badValidation, _fixturePassword), throwsA(isA<ImportFormatException>()));
    });

    test('malformed base64 and the wrong number of parts are rejected as format problems', () async {
      final data = container['data'] as String;
      final parts = data.split('|');
      final malformed = [
        _withData(container, '${parts[0]}|!!!not-base64!!!|${parts[2]}'),
        _withData(container, '${parts[0]}|${parts[1]}'),
        _withData(container, '${parts[0]}|${parts[1]}|${parts[2]}|extra'),
        _withData(container, parts[1]),
        {...container, 'data': 2},
      ];
      for (final json in malformed) {
        await expectLater(decryptBitwardenExport(json, _fixturePassword), throwsA(isA<ImportFormatException>()));
      }
    });

    test('an unsupported kdfType is rejected', () async {
      await expectLater(
        decryptBitwardenExport({...container, 'kdfType': 2}, _fixturePassword),
        throwsA(
          isA<ImportFormatException>()
              .having((e) => e.code, 'code', ImportErrorCodes.unrecognised)
              .having((e) => e.detail, 'detail', 'unsupported kdf'),
        ),
      );
    });

    test('absurd PBKDF2 iterations are rejected before any work is done', () async {
      await expectLater(
        decryptBitwardenExport({...container, 'kdfIterations': 10000001}, _fixturePassword),
        throwsA(isA<ImportFormatException>().having((e) => e.detail, 'detail', 'unsupported kdf')),
      );
    });
  });

  group('Argon2id plumbing (fake Argon2)', () {
    const salt = 'c29tZS1leHBvcnQtc2FsdA==';
    const password = 'argon-password';
    final inner = jsonEncode({
      'folders': <Object>[],
      'items': <Object>[
        {
          'type': 2,
          'name': 'Note from Argon2',
          'deletedDate': null,
          'secureNote': {'type': 0},
        },
      ],
    });

    /// The key the decryptor must derive for kdfMemory 8 (MiB), kdfIterations 3 and kdfParallelism 2.
    Uint8List expectedMasterKey() => _fakeArgon2Output(
      Argon2Arguments(
        Uint8List.fromList(utf8.encode(password)),
        Uint8List.fromList(crypto.sha256.convert(utf8.encode(salt)).bytes),
        8 * 1024,
        3,
        32,
        2,
        2,
        0x13,
      ),
    );

    Map<String, dynamic> argon2Container({int memory = 8, int iterations = 3, int parallelism = 2}) => _container(
      masterKey: expectedMasterKey(),
      salt: salt,
      inner: inner,
      kdf: {'kdfType': 1, 'kdfIterations': iterations, 'kdfMemory': memory, 'kdfParallelism': parallelism},
    );

    test(
      'the salt is SHA-256 of the UTF-8 salt, memory is in KiB and the Argon2id type and version are passed',
      () async {
        final fake = _FakeArgon2();
        final text = await decryptBitwardenExport(argon2Container(), password, argon2: fake);
        expect(jsonDecode(text), jsonDecode(inner));

        final args = fake.last!;
        expect(args.salt, crypto.sha256.convert(utf8.encode(salt)).bytes);
        expect(args.key, utf8.encode(password));
        expect(args.memory, 8 * 1024);
        expect(args.iterations, 3);
        expect(args.parallelism, 2);
        expect(args.length, 32);
        expect(args.type, 2, reason: 'Argon2id');
        expect(args.version, 0x13);
      },
    );

    test('a wrong password is ImportWrongPassword with the fake as well', () async {
      await expectLater(
        decryptBitwardenExport(argon2Container(), 'wrong', argon2: _FakeArgon2()),
        throwsA(isA<ImportWrongPassword>()),
      );
    });

    test('the Argon2 hook makes parse() ask for the main isolate', () {
      final input = _input(argon2Container());
      expect(_format.useIsolate(input), isFalse);
      expect(_format.needsPassword(input), isTrue);
    });

    test('absurd Argon2 parameters are rejected', () async {
      for (final json in [
        argon2Container(memory: 2049),
        argon2Container(parallelism: 17),
        argon2Container(memory: 0),
        argon2Container(iterations: 0),
      ]) {
        await expectLater(
          decryptBitwardenExport(json, password, argon2: _FakeArgon2()),
          throwsA(isA<ImportFormatException>().having((e) => e.detail, 'detail', 'unsupported kdf')),
        );
      }
    });

    test('the largest accepted memory and parallelism are allowed', () async {
      // The derived key differs for these parameters, so only the argument checks are exercised: the wrong key then
      // fails as a wrong password, which is what the fake is for.
      await expectLater(
        decryptBitwardenExport(argon2Container(memory: 2048, parallelism: 16), password, argon2: _FakeArgon2()),
        throwsA(isA<ImportWrongPassword>()),
      );
    });
  });

  group('Argon2id with the real library', () {
    test('a container made with the native Argon2 decrypts with the default Argon2', () async {
      const salt = 'cmVhbC1hcmdvbi1zYWx0';
      const password = 'real-argon-password';
      const inner = '{"folders":[],"items":[{"type":2,"name":"Real Argon2 note","deletedDate":null}]}';
      final argon2 = createArgon2();
      final Uint8List key;
      try {
        key = await argon2.argon2Async(
          Argon2Arguments(
            Uint8List.fromList(utf8.encode(password)),
            Uint8List.fromList(crypto.sha256.convert(utf8.encode(salt)).bytes),
            8 * 1024,
            2,
            32,
            1,
            2,
            0x13,
          ),
        );
      } on Object catch (e) {
        markTestSkipped('native Argon2 is not available in this test run: ${e.runtimeType}');
        return;
      }

      final container = _container(
        masterKey: key,
        salt: salt,
        inner: inner,
        kdf: {'kdfType': 1, 'kdfIterations': 2, 'kdfMemory': 8, 'kdfParallelism': 1},
      );
      final batch = await _format.parse(_input(container), password: password);
      expect(batch.items.single.title, 'Real Argon2 note');
      await expectLater(decryptBitwardenExport(container, 'wrong-password'), throwsA(isA<ImportWrongPassword>()));
    }, timeout: const Timeout(Duration(minutes: 2)));
  });

  group('Argon2id master key against an independent implementation', () {
    // The expected values were computed outside Dart, not with createArgon2():
    //
    //   import hashlib, hmac
    //   from argon2.low_level import hash_secret_raw, Type      # argon2-cffi 25.1.0
    //   salt = hashlib.sha256(b'somesaltsomesalt').digest()     # Bitwarden's Argon2 salt: SHA-256 of the salt string
    //   master = hash_secret_raw(b'password', salt, time_cost=2, memory_cost=1024, parallelism=1,
    //                            hash_len=32, type=Type.ID, version=19)
    //   enc = hmac.new(master, b'enc\x01', hashlib.sha256).digest()   # HKDF-Expand-SHA256, one block, no extract
    //   mac = hmac.new(master, b'mac\x01', hashlib.sha256).digest()
    //
    // (run with PYTHONPATH pointing at a directory holding argon2-cffi).
    final lib = _findArgon2Library();

    test(
      'the master key, and the enc and mac keys derived from it, match the Python values',
      () async {
        final argon2 = Argon2FfiFlutter(resolveLibrary: (_) => lib!);
        final container = <String, dynamic>{
          'salt': 'somesaltsomesalt',
          'kdfType': 1,
          'kdfIterations': 2,
          'kdfMemory': 1,
          'kdfParallelism': 1,
        };
        final master = await bitwardenMasterKey(container, 'password', 'somesaltsomesalt', argon2);
        expect(_hexOf(master), '984c46f8d4f5612f9bbfb64a3f52cd360ab8a640bea2924c8feb43b748441899');
        expect(
          _hexOf(hkdfExpandSha256(master, utf8.encode('enc'))),
          '318b11f248bdbde56b7942448aaf8bd0d2bcf10c6a7465f065396538718f6dc8',
        );
        expect(
          _hexOf(hkdfExpandSha256(master, utf8.encode('mac'))),
          '149e894d4ca21362fc3adb1e554f28c91661e617a2698beb73e648b12324e9af',
        );
      },
      skip: lib == null ? 'native argon2 library not found (set ARGON2_FFI_LIB)' : false,
      timeout: const Timeout(Duration(minutes: 1)),
    );
  });
}
