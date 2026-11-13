// Named constructor parameters cannot initialise private fields, so the prefer_initializing_formals hints would
// only suggest private named parameters, which callers cannot pass. The initialiser list is the intended form.
// ignore_for_file: prefer_initializing_formals

/// A [PairedKeyStore] kept in the operating system's secret store (Windows Credential Manager, the macOS Keychain, or
/// libsecret on Linux), with a memory-only fallback when that store is not available (plan K4.4).
///
/// All paired keys are one JSON document in one secret store entry, written after every change. This file is safe to
/// import on the web: the platform part is chosen by a conditional import, and on the web it reports no secret store.
library;

import 'dart:async';
import 'dart:convert';

import 'package:keevault/kprpc/session/paired_key_store.dart';
import 'package:keevault/logging/logger.dart';

import 'paired_key_store_secure_stub.dart' if (dart.library.io) 'paired_key_store_secure_io.dart' as platform;

/// The most bytes the stored document may take. Windows Credential Manager limits a generic credential's blob to 2560
/// bytes, so the limit is the same everywhere. When the document would be larger, the keys closest to expiry are
/// dropped (their clients pair again) and a warning is logged.
const int kprpcSecureStoreMaxBytes = 2048;

/// How long one read or write of the secret store may take before the store gives up on it.
const Duration kprpcSecureStoreTimeout = Duration(seconds: 5);

/// The byte-level access the store needs. The platform implementation wraps biometric_storage; tests use a fake.
/// [read] returns null when nothing has been stored yet. A failure throws.
abstract interface class KprpcSecretFile {
  Future<String?> read();
  Future<void> write(String content);
  Future<void> delete();
}

/// The platform's secret store entry for paired keys, or null when the platform has none (the web, or a desktop without
/// a secret service). A null result is not an error: the store then keeps keys in memory. Desktop only: the platform
/// implementation does not check the capability, so callers must not use it on mobile.
Future<KprpcSecretFile?> openPlatformKprpcSecretFile() => platform.openPlatformKprpcSecretFile();

/// Paired keys in the secret store.
///
/// [isPersistent] is false when the keys are only in memory: the store is unavailable, or a write failed during this
/// run. The settings screen shows the "re-pair every launch" notice when it is false (plan K4.4).
final class SecurePairedKeyStore implements PairedKeyStore {
  SecurePairedKeyStore._({
    required KprpcSecretFile? file,
    required DateTime Function() now,
    required Map<String, PairedKey> keys,
    required bool persistent,
    required Duration timeout,
  }) : _file = file,
       _now = now,
       _keys = keys,
       _persistent = persistent,
       _timeout = timeout;

  /// Opens the store on [file]. A null [file] gives a memory-only store. If reading [file] fails, the store is memory
  /// only as well. Corrupt content is treated as empty, and the warning names no content.
  static Future<SecurePairedKeyStore> open({
    KprpcSecretFile? file,
    DateTime Function()? now,
    Duration timeout = kprpcSecureStoreTimeout,
  }) async {
    final clock = now ?? _utcNow;
    if (file == null) {
      return SecurePairedKeyStore._(file: null, now: clock, keys: {}, persistent: false, timeout: timeout);
    }
    final String? text;
    try {
      text = await file.read().timeout(timeout);
    } on Object catch (e) {
      l.w('kprpc: OS secret store unavailable (${e.runtimeType}); paired keys are kept in memory for this run');
      return SecurePairedKeyStore._(file: null, now: clock, keys: {}, persistent: false, timeout: timeout);
    }
    final keys = <String, PairedKey>{};
    if (text != null) {
      try {
        final decoded = decodePairedKeys(text);
        for (final key in decoded.keys) {
          keys[key.username] = key;
        }
        if (decoded.skipped > 0) {
          l.w('kprpc: ${decoded.skipped} stored paired key(s) were invalid and have been dropped');
        }
      } on FormatException {
        l.w('kprpc: stored paired keys are corrupt; starting with none');
      }
    }
    final store = SecurePairedKeyStore._(file: file, now: clock, keys: keys, persistent: true, timeout: timeout);
    if (store._pruneExpired()) await store._persist();
    return store;
  }

  final KprpcSecretFile? _file;
  final DateTime Function() _now;
  final Map<String, PairedKey> _keys;
  final Duration _timeout;
  bool _persistent;
  Future<void> _writeChain = Future<void>.value();

  /// Whether keys survive a restart. False when the store is unavailable or a write failed.
  bool get isPersistent => _persistent;

  static DateTime _utcNow() => DateTime.now().toUtc();

  @override
  Future<PairedKey?> read(String username) async {
    if (_pruneExpired()) await _persist();
    return _keys[username];
  }

  @override
  Future<void> write(PairedKey key) async {
    _keys[key.username] = key;
    _pruneExpired();
    await _persist();
  }

  @override
  Future<void> delete(String username) async {
    if (_keys.remove(username) == null) return;
    await _persist();
  }

  @override
  Future<List<PairedKey>> list() async {
    if (_pruneExpired()) await _persist();
    return List.unmodifiable(_keys.values);
  }

  /// Removes expired keys. Returns whether any were removed.
  bool _pruneExpired() {
    final now = _now();
    final expired = _keys.values.where((k) => k.isExpiredAt(now)).map((k) => k.username).toList();
    for (final username in expired) {
      _keys.remove(username);
    }
    return expired.isNotEmpty;
  }

  /// Writes the current keys. Writes run one at a time, and each one encodes the keys as they are when it runs, so
  /// the last write always holds the latest state.
  Future<void> _persist() {
    if (_file == null || !_persistent) return Future<void>.value();
    _writeChain = _writeChain.then((_) => _writeNow());
    return _writeChain;
  }

  Future<void> _writeNow() async {
    final file = _file;
    if (file == null || !_persistent) return;
    final text = _encodeWithinLimit();
    try {
      await file.write(text).timeout(_timeout);
    } on Object catch (e) {
      _persistent = false;
      l.w('kprpc: could not save paired keys to the OS secret store (${e.runtimeType}); they are kept in memory only');
    }
  }

  /// The document for the current keys. Keys nearest to expiry are removed from memory as well as from the document
  /// until it fits [kprpcSecureStoreMaxBytes].
  String _encodeWithinLimit() {
    var text = encodePairedKeys(_keys.values);
    if (utf8.encode(text).length <= kprpcSecureStoreMaxBytes) return text;
    final byExpiry = _keys.values.toList()..sort((a, b) => a.expiry.compareTo(b.expiry));
    var dropped = 0;
    for (final key in byExpiry) {
      _keys.remove(key.username);
      dropped++;
      text = encodePairedKeys(_keys.values);
      if (utf8.encode(text).length <= kprpcSecureStoreMaxBytes) break;
    }
    l.w('kprpc: $dropped paired client(s) dropped to fit the OS secret store size limit');
    return text;
  }
}

const int _formatVersion = 1;

/// Longest display string kept per key. The names come from the client, so they are bounded.
const int _maxDisplayLength = 200;

final RegExp _keyHexPattern = RegExp(r'^[0-9a-f]{64}$');

/// The stored document for [keys]: `{"version":1,"keys":[...]}`. It holds the session keys, so it is only ever written to
/// the secret store.
String encodePairedKeys(Iterable<PairedKey> keys) => jsonEncode({
  'version': _formatVersion,
  'keys': [
    for (final key in keys)
      {
        'username': key.username,
        'key': key.keyHex,
        'expiry': key.expiry.toIso8601String(),
        'clientName': _clip(key.clientName),
        'clientDescription': _clip(key.clientDescription),
        'securityLevel': key.securityLevel,
      },
  ],
});

String _clip(String value) => value.length <= _maxDisplayLength ? value : value.substring(0, _maxDisplayLength);

/// The keys in [text], and how many entries were skipped because they did not validate. Throws [FormatException] when
/// the document itself is not a version 1 document.
({List<PairedKey> keys, int skipped}) decodePairedKeys(String text) {
  final Object? root;
  try {
    root = jsonDecode(text);
  } on FormatException {
    throw const FormatException('not JSON');
  }
  if (root is! Map<String, dynamic> || root['version'] != _formatVersion || root['keys'] is! List) {
    throw const FormatException('unknown paired key document');
  }
  final keys = <PairedKey>[];
  var skipped = 0;
  for (final entry in root['keys'] as List<dynamic>) {
    try {
      keys.add(_keyFromJson(entry));
    } on FormatException {
      skipped++;
    }
  }
  return (keys: keys, skipped: skipped);
}

PairedKey _keyFromJson(Object? raw) {
  if (raw is! Map<String, dynamic>) throw const FormatException('entry is not an object');
  final username = raw['username'];
  final keyHex = raw['key'];
  final expiryText = raw['expiry'];
  final securityLevel = raw['securityLevel'];
  if (username is! String || username.isEmpty || username.length > 128) {
    throw const FormatException('bad username');
  }
  if (keyHex is! String || !_keyHexPattern.hasMatch(keyHex)) throw const FormatException('bad key');
  if (expiryText is! String) throw const FormatException('bad expiry');
  final expiry = DateTime.tryParse(expiryText);
  if (expiry == null || !expiry.isUtc) throw const FormatException('bad expiry');
  if (securityLevel != 2 && securityLevel != 3) throw const FormatException('bad security level');
  final clientName = raw['clientName'];
  final clientDescription = raw['clientDescription'];
  return PairedKey(
    username: username,
    keyHex: keyHex,
    expiry: expiry,
    clientName: clientName is String ? clientName : '',
    clientDescription: clientDescription is String ? clientDescription : '',
    securityLevel: securityLevel as int,
  );
}
