// QuickUnlockBackend for web and Windows. The credentials blob is encrypted to a long-lived X25519 public key
// (stored in plain text in the record). The private key is stored only wrapped under a key-encryption key derived from
// the KeyReleaser's secret, so:
// - writing never needs the releaser (no prompt): a fresh ephemeral key pair encrypts each blob to the public key;
// - reading needs one releaser ceremony per session, then the private key stays in memory until lock().
//
// The record itself is not trusted: another program could replace it, or plant one for a user who never enrolled. So
// write() only encrypts to a public key that this session enrolled or released, or that carries a valid tag made with
// the open vault's key derivation result (quick_unlock_record_auth.dart). Otherwise nothing is written.
//
// Version 2 added the tags. Version 1 records (never released) are treated as not enrolled and removed when found. The
// info/aad strings that say v1 were kept because what they protect did not change.
//
// The record format and every info/aad string are a stored format: change them only with a new version.
// Never log contents, secrets, keys, salts, params or user ids. Log reason codes and kinds only.

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:keevault/logging/logger.dart';

import 'key_releaser.dart';
import 'quick_unlock_backend.dart';
import 'quick_unlock_record_auth.dart';
import 'record_store.dart';

final Random _random = Random.secure();

Uint8List _randomBytes(int length) => Uint8List.fromList(List<int>.generate(length, (_) => _random.nextInt(256)));

String _b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

List<int> _unb64(String text) {
  final padding = (4 - text.length % 4) % 4;
  return base64Url.decode(text + '=' * padding);
}

class _Slot {
  const _Slot({required this.id, required this.kind, required this.params, required this.iv, required this.wrapped});

  factory _Slot.fromJson(Map<String, Object?> json) => _Slot(
    id: json['id'] as String,
    kind: json['kind'] as String,
    params: Map<String, Object?>.from(json['params'] as Map),
    iv: _unb64(json['iv'] as String),
    wrapped: _unb64(json['wrapped'] as String),
  );

  final String id;
  final String kind;
  final Map<String, Object?> params;
  final List<int> iv;
  final List<int> wrapped;

  Map<String, Object?> toJson() => {'id': id, 'kind': kind, 'params': params, 'iv': _b64(iv), 'wrapped': _b64(wrapped)};
}

class _Blob {
  const _Blob({required this.epkText, required this.iv, required this.ct});

  factory _Blob.fromJson(Map<String, Object?> json) =>
      _Blob(epkText: json['epk'] as String, iv: _unb64(json['iv'] as String), ct: _unb64(json['ct'] as String));

  /// Kept as stored: it is the associated data of the blob.
  final String epkText;
  final List<int> iv;
  final List<int> ct;

  Map<String, Object?> toJson() => {'epk': epkText, 'iv': _b64(iv), 'ct': _b64(ct)};
}

const _recordVersion = 2;

class _Record {
  const _Record({
    required this.v,
    required this.stage,
    required this.publicKeyText,
    required this.publicKey,
    required this.slots,
    required this.blob,
    required this.users,
    required this.auth,
  });

  /// Throws [FormatException] or a cast error when the text is not a record.
  factory _Record.parse(String raw) {
    final json = jsonDecode(raw) as Map<String, Object?>;
    final blobJson = json['blob'];
    return _Record(
      v: json['v'] as int,
      stage: json['stage'] as String,
      publicKeyText: json['publicKey'] as String,
      publicKey: _unb64(json['publicKey'] as String),
      slots: [for (final s in json['slots'] as List) _Slot.fromJson(Map<String, Object?>.from(s as Map))],
      blob: blobJson == null ? null : _Blob.fromJson(Map<String, Object?>.from(blobJson as Map)),
      users: {for (final e in (json['users'] as Map).entries) e.key as String: e.value as int},
      auth: {
        for (final e in (json['auth'] as Map? ?? const {}).entries)
          e.key as String: QuickUnlockRecordTag.fromJson(Map<String, Object?>.from(e.value as Map)),
      },
    );
  }

  final int v;
  final String stage;
  final String publicKeyText;
  final List<int> publicKey;
  final List<_Slot> slots;
  final _Blob? blob;
  final Map<String, int> users;

  /// By hashed user id (see [WrappedBlobBackend._userKey]).
  final Map<String, QuickUnlockRecordTag> auth;

  /// What a tag covers. The blob is not part of it: it is replaced on every write.
  Uint8List get sealed => canonicalRecordFields(
    version: v,
    stage: stage,
    publicKey: publicKeyText,
    slots: [for (final s in slots) s.toJson()],
  );

  String encode() => jsonEncode({
    'v': v,
    'stage': stage,
    'publicKey': publicKeyText,
    'slots': [for (final s in slots) s.toJson()],
    'blob': blob?.toJson(),
    'users': users,
    'auth': {for (final e in auth.entries) e.key: e.value.toJson()},
  });
}

/// The part of a record this process knows to be genuine. Holds nothing secret, so it outlives [WrappedBlobBackend.lock].
class _TrustedRecord {
  _TrustedRecord(_Record record)
    : publicKeyText = record.publicKeyText,
      publicKey = record.publicKey,
      slots = record.slots,
      sealed = record.sealed;

  final String publicKeyText;
  final List<int> publicKey;
  final List<_Slot> slots;
  final Uint8List sealed;
}

class WrappedBlobBackend implements QuickUnlockBackend {
  WrappedBlobBackend({required KeyReleaser releaser, required QuickUnlockRecordStore store, required String stage})
    // The named parameters cannot be initializing formals for private fields.
    // ignore: prefer_initializing_formals
    : _releaser = releaser,
      // ignore: prefer_initializing_formals
      _store = store,
      // ignore: prefer_initializing_formals
      _stage = stage;

  final KeyReleaser _releaser;
  final QuickUnlockRecordStore _store;
  final String _stage;

  static final X25519 _x25519 = X25519();
  static final AesGcm _aes = AesGcm.with256bits();

  /// The private key, once released in this session. Dropped by [lock].
  SimpleKeyPair? _keyPair;

  /// What this process enrolled, released or verified. [write] never encrypts to anything else.
  _TrustedRecord? _trusted;

  /// Bumped by [lock], so a read that was releasing its key while the app locked does not keep it.
  int _lockGeneration = 0;
  String? _lastReadFailure;
  String? _lastWriteFailure;
  Future<void> _tail = Future<void>.value();

  @override
  String get kind => _releaser.kind;

  @override
  bool get needsEnrolment => true;

  @override
  bool get readNeedsUserAction => true;

  @override
  String? get lastReadFailure => _lastReadFailure;

  @override
  String? get lastWriteFailure => _lastWriteFailure;

  @override
  Future<QuickUnlockProbe> probe() => _releaser.probe();

  @override
  Future<bool> isEnrolled() async {
    try {
      final record = await _loadRecord();
      return record != null && _usable(record);
    } catch (e) {
      l.d('Quick unlock record not readable (${e.runtimeType})');
      return false;
    }
  }

  @override
  Future<void> enrol() => _serial(() async {
    final released = await _releaser.enrol();
    if (released.secret.length != 32) {
      throw const QuickUnlockException(QuickUnlockReason.prfFailed);
    }

    var oldSlots = <_Slot>[];
    try {
      oldSlots = (await _loadAnyVersion())?.slots ?? [];
    } catch (e) {
      l.d('Quick unlock record not readable before enrolment (${e.runtimeType})');
    }

    final keyPair = await _x25519.newKeyPair();
    final seed = await keyPair.extractPrivateKeyBytes();
    final publicKey = (await keyPair.extractPublicKey()).bytes;
    final slotId = _b64(_randomBytes(16));
    final iv = _randomBytes(12);
    final kek = await _kek(released.secret, slotId, _releaser.kind);
    final wrapped = await _seal(seed, iv, kek, utf8.encode('kvqu1|slot|$_stage|$slotId|${_b64(publicKey)}'));
    final slot = _Slot(id: slotId, kind: _releaser.kind, params: released.slotParams, iv: iv, wrapped: wrapped);
    final record = _Record(
      v: _recordVersion,
      stage: _stage,
      publicKeyText: _b64(publicKey),
      publicKey: publicKey,
      slots: [slot],
      blob: null,
      users: const {},
      // Tagged by the first write, which has the vault's key derivation result.
      auth: const {},
    );
    await _store.save(record.encode());
    _keyPair = keyPair;
    _trusted = _TrustedRecord(record);
    _lastWriteFailure = null;
    l.i('Quick unlock enrolled (${_releaser.kind})');

    for (final old in oldSlots) {
      if (jsonEncode(old.params) == jsonEncode(released.slotParams)) continue;
      try {
        await _releaser.forget(old.params);
      } catch (e) {
        l.w('Quick unlock could not forget an old slot (${e.runtimeType})');
      }
    }
  });

  @override
  Future<String?> read() => _serial(() async {
    _lastReadFailure = null;
    _Record? record;
    try {
      record = await _loadRecord();
    } catch (e) {
      l.e('Quick unlock record not readable (${e.runtimeType})');
      return _fail(QuickUnlockReason.corrupt);
    }
    final blob = record?.blob;
    if (record == null || blob == null) return null;
    if (!_usable(record)) return _fail(QuickUnlockReason.notEnrolled);

    // The key in memory belongs to the record this process trusts. Another record (enrolled in another browser tab, or
    // put there by another program) has to be released on its own.
    var keyPair = _trusted?.publicKeyText == record.publicKeyText ? _keyPair : null;
    if (keyPair == null) {
      final generation = _lockGeneration;
      final Uint8List secret;
      try {
        secret = await _releaser.release(record.slots.first.params);
      } on QuickUnlockException catch (e) {
        l.i('Quick unlock read failed: ${e.reason}');
        _lastReadFailure = e.reason;
        return null;
      } catch (e) {
        l.e('Quick unlock read failed (${e.runtimeType})');
        return _fail(QuickUnlockReason.error);
      }
      keyPair = await _unwrapKeyPair(record, record.slots.first, secret);
      if (keyPair == null) return _fail(QuickUnlockReason.corrupt);
      // Only the enrolment that made the record could have wrapped its private key under the released secret.
      _trusted = _TrustedRecord(record);
      if (generation == _lockGeneration) _keyPair = keyPair;
    }

    try {
      return await _openBlob(record, blob, keyPair);
    } catch (e) {
      l.e('Quick unlock blob could not be decrypted (${e.runtimeType})');
      return _fail(QuickUnlockReason.corrupt);
    }
  });

  @override
  Future<bool> write(String contents, QuickUnlockUserExpiries userExpiries, {QuickUnlockRecordAuth? auth}) =>
      _serial(() async {
        _lastWriteFailure = null;
        try {
          final record = await _loadRecord();
          if (record == null || !_usable(record)) {
            l.d('Quick unlock write skipped: not enrolled');
            return _failWrite(QuickUnlockReason.notEnrolled);
          }
          final trusted = await _trustedFor(record, auth);
          if (trusted == null) {
            l.w('Quick unlock write refused: the stored record could not be authenticated');
            return _failWrite(QuickUnlockReason.recordUntrusted);
          }
          final ephemeral = await _x25519.newKeyPair();
          final epk = (await ephemeral.extractPublicKey()).bytes;
          final epkText = _b64(epk);
          final shared = await _x25519.sharedSecretKey(
            keyPair: ephemeral,
            remotePublicKey: SimplePublicKey(trusted.publicKey, type: KeyPairType.x25519),
          );
          final cek = await _blobKey(shared, epk, trusted.publicKey);
          final iv = _randomBytes(12);
          final ct = await _seal(utf8.encode(contents), iv, cek, utf8.encode('kvqu1|blob|$_stage|$epkText'));
          final users = <String, int>{};
          for (final entry in userExpiries.entries) {
            users[await _userKey(entry.key)] = entry.value;
          }
          final updated = _Record(
            v: _recordVersion,
            stage: _stage,
            publicKeyText: trusted.publicKeyText,
            publicKey: trusted.publicKey,
            slots: trusted.slots,
            blob: _Blob(epkText: epkText, iv: iv, ct: ct),
            users: users,
            auth: {
              // Other users' tags are kept as they are: each is checked when that user next writes.
              ...record.auth,
              if (auth != null) await _userKey(auth.userId): await _tag(trusted, auth),
            },
          );
          await _store.save(updated.encode());
          return true;
        } catch (e) {
          l.e('Quick unlock write failed (${e.runtimeType})');
          return _failWrite(QuickUnlockReason.error);
        }
      });

  @override
  Future<int?> storedExpiryFor(String userId) async {
    try {
      final record = await _loadRecord();
      if (record == null || !_usable(record)) return null;
      return record.users[await _userKey(userId)];
    } catch (e) {
      l.d('Quick unlock record not readable (${e.runtimeType})');
      return null;
    }
  }

  @override
  Future<bool> delete() => _serial(() async {
    try {
      List<_Slot> slots = [];
      try {
        slots = (await _loadAnyVersion())?.slots ?? [];
      } catch (e) {
        l.d('Quick unlock record not readable before delete (${e.runtimeType})');
      }
      for (final slot in slots) {
        try {
          await _releaser.forget(slot.params);
        } catch (e) {
          l.w('Quick unlock could not forget a slot (${e.runtimeType})');
        }
      }
      try {
        await _store.delete();
      } catch (e) {
        l.e('Quick unlock record could not be deleted (${e.runtimeType})');
        return false;
      }
      _trusted = null;
      _lastWriteFailure = null;
      return true;
    } finally {
      lock();
    }
  });

  @override
  void lock() {
    _lockGeneration++;
    _keyPair = null;
  }

  /// Runs [action] after every earlier operation on this instance has finished, even if one of them threw.
  Future<T> _serial<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  Future<_Record?> _loadAnyVersion() async {
    final raw = await _store.load();
    return raw == null ? null : _Record.parse(raw);
  }

  /// The record, or null when there is none. A version 1 record counts as none, and is removed in its turn.
  Future<_Record?> _loadRecord() async {
    final record = await _loadAnyVersion();
    if (record?.v != 1) return record;
    unawaited(_serial(_removeVersion1));
    return null;
  }

  Future<void> _removeVersion1() async {
    try {
      // Looked at again, because an enrolment may have replaced it meanwhile.
      final record = await _loadAnyVersion();
      if (record == null || record.v != 1) return;
      for (final slot in record.slots) {
        await _releaser.forget(slot.params);
      }
      await _store.delete();
      l.i('Removed an old quick unlock record');
    } catch (e) {
      l.w('An old quick unlock record could not be removed (${e.runtimeType})');
    }
  }

  bool _usable(_Record record) =>
      record.v == _recordVersion &&
      record.stage == _stage &&
      record.slots.isNotEmpty &&
      record.slots.first.kind == _releaser.kind &&
      record.publicKey.length == 32;

  /// What [write] may encrypt to, or null when nothing vouches for [record].
  Future<_TrustedRecord?> _trustedFor(_Record record, QuickUnlockRecordAuth? auth) async {
    final known = _trusted;
    if (known != null && constantTimeBytesEqual(known.sealed, record.sealed)) return known;
    if (auth != null && await _verify(record, auth)) {
      _keyPair = null;
      return _trusted = _TrustedRecord(record);
    }
    // The stored record is not the one this process knows and nothing vouches for it, so the known one is put back.
    return known;
  }

  Future<bool> _verify(_Record record, QuickUnlockRecordAuth auth) async {
    final userKey = await _userKey(auth.userId);
    final tag = record.auth[userKey];
    if (tag == null) return false;
    final List<int> kdfResult;
    if (tag.kdf == auth.kdf) {
      kdfResult = auth.kdfResult;
    } else {
      // The vault's key derivation settings changed since the tag was made (perhaps on another device).
      if (!tag.kdf.isAcceptableFor(auth.kdf)) return false;
      kdfResult = await auth.deriveWith(tag.kdf);
    }
    return tag.verify(stage: _stage, userKey: userKey, sealed: record.sealed, kdfResult: kdfResult);
  }

  /// Always made with the open vault's own parameters, never with ones from the record.
  Future<QuickUnlockRecordTag> _tag(_TrustedRecord trusted, QuickUnlockRecordAuth auth) async =>
      QuickUnlockRecordTag.create(
        stage: _stage,
        userKey: await _userKey(auth.userId),
        sealed: trusted.sealed,
        kdf: auth.kdf,
        kdfResult: auth.kdfResult,
        salt: _randomBytes(32),
      );

  bool _failWrite(String reason) {
    _lastWriteFailure = reason;
    return false;
  }

  String? _fail(String reason) {
    _lastReadFailure = reason;
    return null;
  }

  Future<List<int>> _kek(List<int> secret, String slotId, String kind) async {
    final key = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: SecretKey(secret),
      nonce: const <int>[],
      info: utf8.encode('keevault quick unlock v1|$_stage|$slotId|$kind'),
    );
    return key.extractBytes();
  }

  Future<List<int>> _blobKey(SecretKey shared, List<int> epk, List<int> publicKey) async {
    final key = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
      secretKey: shared,
      nonce: [...epk, ...publicKey],
      info: utf8.encode('keevault quick unlock v1 blob|$_stage'),
    );
    return key.extractBytes();
  }

  /// AES-256-GCM output: ciphertext followed by the 16-byte tag.
  Future<List<int>> _seal(List<int> plain, List<int> iv, List<int> key, List<int> aad) async {
    final box = await _aes.encrypt(plain, secretKey: SecretKey(key), nonce: iv, aad: aad);
    return [...box.cipherText, ...box.mac.bytes];
  }

  /// Throws when the tag does not verify.
  Future<List<int>> _open(List<int> sealed, List<int> iv, List<int> key, List<int> aad) {
    final tagStart = sealed.length - 16;
    return _aes.decrypt(
      SecretBox(sealed.sublist(0, tagStart), nonce: iv, mac: Mac(sealed.sublist(tagStart))),
      secretKey: SecretKey(key),
      aad: aad,
    );
  }

  /// The private key for [slot], or null when the secret does not open it or does not match the record's public key.
  Future<SimpleKeyPair?> _unwrapKeyPair(_Record record, _Slot slot, List<int> secret) async {
    try {
      final kek = await _kek(secret, slot.id, slot.kind);
      final seed = await _open(
        slot.wrapped,
        slot.iv,
        kek,
        utf8.encode('kvqu1|slot|$_stage|${slot.id}|${record.publicKeyText}'),
      );
      final keyPair = await _x25519.newKeyPairFromSeed(seed);
      final publicKey = (await keyPair.extractPublicKey()).bytes;
      return constantTimeBytesEqual(publicKey, record.publicKey) ? keyPair : null;
    } catch (_) {
      return null;
    }
  }

  Future<String> _openBlob(_Record record, _Blob blob, SimpleKeyPair keyPair) async {
    final epk = _unb64(blob.epkText);
    final shared = await _x25519.sharedSecretKey(
      keyPair: keyPair,
      remotePublicKey: SimplePublicKey(epk, type: KeyPairType.x25519),
    );
    final cek = await _blobKey(shared, epk, record.publicKey);
    final plain = await _open(blob.ct, blob.iv, cek, utf8.encode('kvqu1|blob|$_stage|${blob.epkText}'));
    return utf8.decode(plain);
  }

  Future<String> _userKey(String userId) async {
    final digest = await Sha256().hash(utf8.encode('kvqu1|$_stage|$userId'));
    return _b64(digest.bytes);
  }
}
