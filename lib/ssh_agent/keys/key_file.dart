import 'dart:convert';
import 'dart:typed_data';

import 'package:keevault/ssh_agent/keys/der.dart';
import 'package:keevault/ssh_agent/keys/key_type.dart';
import 'package:keevault/ssh_agent/keys/key_file_step.dart';
import 'package:keevault/ssh_agent/keys/openssh_key.dart';
import 'package:keevault/ssh_agent/keys/pem_key.dart';
import 'package:keevault/ssh_agent/keys/pkcs8_key.dart';
import 'package:keevault/ssh_agent/keys/ppk_key.dart';
import 'package:keevault/ssh_agent/keys/private_key.dart';
import 'package:keevault/ssh_agent/protocol/ssh_wire.dart';

/// The private key file formats Kee Vault recognises (plan decision D4).
enum SshKeyFileFormat { openssh, pemPkcs1Rsa, pemSec1Ec, pkcs8, pkcs8Encrypted, ppk, publicKey, unknown }

/// The result of reading a key file. Every parse ends in exactly one of these; nothing else is thrown for bad input.
sealed class SshKeyParseResult {
  const SshKeyParseResult();
}

/// The key was read. The caller owns [key] and should [SshPrivateKey.wipe] it when done.
final class SshKeyParsed extends SshKeyParseResult {
  const SshKeyParsed({required this.key, required this.format, required this.encrypted});

  final SshPrivateKey key;
  final SshKeyFileFormat format;

  /// Whether the file was encrypted (and a passphrase opened it).
  final bool encrypted;
}

/// The file is encrypted and no passphrase was given.
final class SshKeyNeedsPassphrase extends SshKeyParseResult {
  const SshKeyNeedsPassphrase();
}

/// The file is encrypted and the passphrase does not open it.
final class SshKeyWrongPassphrase extends SshKeyParseResult {
  const SshKeyWrongPassphrase();
}

/// The file holds a key of a type the agent does not support (DSA, FIDO `sk-*`, ML-DSA). [wireName] is the public
/// algorithm name.
final class SshKeyUnsupportedType extends SshKeyParseResult {
  const SshKeyUnsupportedType(this.wireName);

  final String wireName;
}

/// The file is not a usable key. [reason] describes the problem and never contains key material.
final class SshKeyInvalid extends SshKeyParseResult {
  const SshKeyInvalid(this.reason);

  final String reason;
}

/// The file is in a format this code does not read (recognised by its header, but not a supported container).
final class SshKeyUnsupportedFormat extends SshKeyParseResult {
  const SshKeyUnsupportedFormat(this.format);

  final SshKeyFileFormat format;
}

/// The file is valid, but reading it needs asynchronous work (Argon2 for an encrypted PPK v3 file, or the Ed25519
/// public key derivation for a PKCS#8 or PPK Ed25519 key). Call [parseSshKeyFileAsync] to get the key.
final class SshKeyNeedsAsync extends SshKeyParseResult {
  const SshKeyNeedsAsync(this.format);

  final SshKeyFileFormat format;
}

/// Works out the format of a key file from its first bytes. Leading whitespace and a UTF-8 byte-order mark are
/// skipped. Does not parse the file.
SshKeyFileFormat detectSshKeyFormat(Uint8List bytes) {
  var start = 0;
  if (bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) start = 3;
  while (start < bytes.length && _isSpace(bytes[start])) {
    start++;
  }
  final headEnd = start + 128 < bytes.length ? start + 128 : bytes.length;
  final head = latin1.decode(bytes.sublist(start, headEnd));

  if (head.startsWith('-----BEGIN OPENSSH PRIVATE KEY-----')) return SshKeyFileFormat.openssh;
  if (head.startsWith('-----BEGIN RSA PRIVATE KEY-----')) return SshKeyFileFormat.pemPkcs1Rsa;
  if (head.startsWith('-----BEGIN EC PRIVATE KEY-----')) return SshKeyFileFormat.pemSec1Ec;
  if (head.startsWith('-----BEGIN ENCRYPTED PRIVATE KEY-----')) return SshKeyFileFormat.pkcs8Encrypted;
  if (head.startsWith('-----BEGIN PRIVATE KEY-----')) return SshKeyFileFormat.pkcs8;
  if (head.startsWith('PuTTY-User-Key-File-')) return SshKeyFileFormat.ppk;

  final firstToken = head.split(RegExp(r'\s')).first;
  if (SshKeyType.fromWireName(firstToken) != null && head.length > firstToken.length) {
    return SshKeyFileFormat.publicKey;
  }
  return SshKeyFileFormat.unknown;
}

/// Reads a private key file. [passphrase] is used only for encrypted files; null or empty means none.
///
/// Never throws for bad input: every failure is one of the [SshKeyParseResult] subclasses. Files whose reading needs
/// async work (an encrypted PPK v3, and Ed25519 keys in PKCS#8 and PPK files) return [SshKeyNeedsAsync] here; use
/// [parseSshKeyFileAsync] for those. A public-key file is reported as invalid, since it holds no private key.
SshKeyParseResult parseSshKeyFile(Uint8List bytes, {String? passphrase}) {
  final attempt = _attempt(bytes, passphrase);
  final result = attempt.result;
  if (result != null) return result;
  final step = attempt.step!;
  return switch (step) {
    KeyFileReady(:final key, :final encrypted) => SshKeyParsed(key: key, format: attempt.format, encrypted: encrypted),
    KeyFileDeferred() => SshKeyNeedsAsync(attempt.format),
  };
}

/// Reads a private key file in full, including the formats that need async work (see [parseSshKeyFile]). Same results
/// and same guarantees: never throws for bad input.
Future<SshKeyParseResult> parseSshKeyFileAsync(Uint8List bytes, {String? passphrase}) async {
  final attempt = _attempt(bytes, passphrase);
  final result = attempt.result;
  if (result != null) return result;
  final step = attempt.step!;
  switch (step) {
    case KeyFileReady(:final key, :final encrypted):
      return SshKeyParsed(key: key, format: attempt.format, encrypted: encrypted);
    case KeyFileDeferred(:final encrypted, :final run):
      try {
        final key = await run();
        return SshKeyParsed(key: key, format: attempt.format, encrypted: encrypted);
      } on Object catch (error) {
        return _mapError(error);
      }
  }
}

/// The outcome of the synchronous part of a parse: a final [result], or a [step] that may be deferred.
final class _Attempt {
  const _Attempt.result(this.format, SshKeyParseResult this.result) : step = null;
  const _Attempt.step(this.format, KeyFileStep this.step) : result = null;

  final SshKeyFileFormat format;
  final SshKeyParseResult? result;
  final KeyFileStep? step;
}

_Attempt _attempt(Uint8List bytes, String? passphrase) {
  final format = detectSshKeyFormat(bytes);
  try {
    switch (format) {
      case SshKeyFileFormat.openssh:
        return _Attempt.result(format, _parseOpenSsh(bytes, passphrase));
      case SshKeyFileFormat.publicKey:
        return _Attempt.result(format, const SshKeyInvalid('the file holds only a public key'));
      case SshKeyFileFormat.unknown:
        return _Attempt.result(format, const SshKeyInvalid('not a recognised private key file'));
      case SshKeyFileFormat.pemPkcs1Rsa:
      case SshKeyFileFormat.pemSec1Ec:
        return _Attempt.step(format, parseLegacyPemPrivateKey(bytes, passphrase: passphrase));
      case SshKeyFileFormat.pkcs8:
        return _Attempt.step(format, parsePkcs8PrivateKey(bytes));
      case SshKeyFileFormat.pkcs8Encrypted:
        return _Attempt.step(format, parseEncryptedPkcs8PrivateKey(bytes, passphrase: passphrase));
      case SshKeyFileFormat.ppk:
        return _Attempt.step(format, parsePpkPrivateKey(bytes, passphrase: passphrase));
    }
  } on Object catch (error) {
    return _Attempt.result(format, _mapError(error));
  }
}

/// Turns a typed exception from a parser into its result. Any other error is a bug and is rethrown.
SshKeyParseResult _mapError(Object error) {
  if (error is KeyFileException) {
    return switch (error.failure) {
      KeyFileFailure.invalid => SshKeyInvalid(error.message),
      KeyFileFailure.needsPassphrase => const SshKeyNeedsPassphrase(),
      KeyFileFailure.wrongPassphrase => const SshKeyWrongPassphrase(),
    };
  }
  if (error is OpenSshKeyException) {
    return switch (error.failure) {
      OpenSshFailure.invalid => SshKeyInvalid(error.message),
      OpenSshFailure.needsPassphrase => const SshKeyNeedsPassphrase(),
      OpenSshFailure.wrongPassphrase => const SshKeyWrongPassphrase(),
    };
  }
  if (error is SshUnsupportedKeyTypeException) return SshKeyUnsupportedType(error.wireName);
  if (error is DerException) return SshKeyInvalid(error.message);
  if (error is SshWireException) return SshKeyInvalid(error.message);
  if (error is SshKeyException) return SshKeyInvalid(error.message);
  throw error;
}

SshKeyParseResult _parseOpenSsh(Uint8List bytes, String? passphrase) {
  try {
    final file = parseOpenSshPrivateKey(bytes, passphrase: passphrase);
    return SshKeyParsed(key: file.key, format: SshKeyFileFormat.openssh, encrypted: file.encrypted);
  } on OpenSshKeyException catch (error) {
    return switch (error.failure) {
      OpenSshFailure.invalid => SshKeyInvalid(error.message),
      OpenSshFailure.needsPassphrase => const SshKeyNeedsPassphrase(),
      OpenSshFailure.wrongPassphrase => const SshKeyWrongPassphrase(),
    };
  } on SshUnsupportedKeyTypeException catch (error) {
    return SshKeyUnsupportedType(error.wireName);
  } on SshWireException catch (error) {
    return SshKeyInvalid(error.message);
  } on SshKeyException catch (error) {
    return SshKeyInvalid(error.message);
  }
}

bool _isSpace(int byte) => byte == 0x20 || byte == 0x09 || byte == 0x0a || byte == 0x0d;
