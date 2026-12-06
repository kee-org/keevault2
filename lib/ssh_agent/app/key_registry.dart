// The keys the agent offers, and the decrypted handles it holds for them (plan "The vault's lock state is the agent's
// lock state", D9).
//
// The registry owns the key lifecycle and nothing else. It subscribes to the port's signals itself, so there is one
// place that reacts to lock, unlock and save:
//
// * opened: scan every entry (SshKeyEntryInfo.read), build the list, start the lifetime timers.
// * saved: rescan. A decrypted key is kept only when its entry's key file bytes and resolved passphrase are unchanged
//   (compared with an HMAC, never by storing the passphrase). Other handles are released.
// * closed: release every handle, cancel the timers, clear the approval cache, keep the public-key list in memory
//   (`hasCachedList`), and emit a change. Nothing that needs a private key survives the close.
//
// Public keys come from the `-cert.pub` or `.pub` sibling first, then from the clear header of an OpenSSH file, and
// last from a key file with no passphrase (only when that file is unencrypted). An encrypted key with no public
// key file cannot be listed without its passphrase. Such a key is listed with `SshKeyProblem.publicKeyNeedsDecryption`
// and is not offered until its first decryption (`handleFor`) learns the public key. A key whose parse needs async
// work (Ed25519 in PKCS#8 or PPK) is learned in the background when unencrypted.
//
// Passphrases come from the Password field and go through the placeholder resolver (KeeAgent expands placeholders
// first). The resolved text is held only while a key is decrypted, and is never logged or stored.
//
// Never writes to the vault.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:clock/clock.dart' as clock_pkg;
import 'package:crypto/crypto.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/kprpc/placeholders/placeholder_resolver.dart';
import 'package:keevault/logging/logger.dart';
import 'package:keevault/ssh_agent/app/vault_port_adapter.dart' show sshAgentUuidHex;
import 'package:keevault/ssh_agent/crypto/ssh_signer.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_database_settings.dart';
import 'package:keevault/ssh_agent/keeagent/keeagent_settings.dart';
import 'package:keevault/ssh_agent/keeagent/keevault_ssh_policy.dart';
import 'package:keevault/ssh_agent/keeagent/ssh_key_entry.dart';
import 'package:keevault/ssh_agent/keys/key_file.dart';
import 'package:keevault/ssh_agent/keys/key_type.dart';
import 'package:keevault/ssh_agent/keys/openssh_key.dart';
import 'package:keevault/ssh_agent/keys/private_key.dart';
import 'package:keevault/ssh_agent/keys/public_key.dart';
import 'package:keevault/ssh_agent/policy/approval.dart';
import 'package:keevault/ssh_agent/service/vault_port.dart';

/// Why a key cannot be used now. The message is fixed text and never contains key material.
enum SshKeyRegistryReason { locked, entryGone, withdrawn, needsPassphrase, wrongPassphrase, unsupported, invalid }

/// A key could not be made ready for signing. [message] is fixed text: it never includes the passphrase, the key or the
/// entry's title.
final class SshKeyRegistryException implements Exception {
  const SshKeyRegistryException(this.reason, this.message);

  final SshKeyRegistryReason reason;
  final String message;

  @override
  String toString() => 'SshKeyRegistryException(${reason.name}): $message';
}

/// Why a listed key has no public key yet.
enum SshKeyProblem {
  /// The key is encrypted and has no `.pub` sibling, so its public key is unknown until its first decryption.
  publicKeyNeedsDecryption,

  /// The key type is not supported (DSA, FIDO, ML-DSA).
  unsupported,

  /// The key or its `.pub` sibling cannot be read.
  invalid,
}

/// One key the registry knows, as the agent sees it. Immutable: a change makes a new value.
final class SshRegisteredKey {
  const SshRegisteredKey({
    required this.entryUuid,
    required this.title,
    required this.groupPath,
    required this.publicKey,
    required this.fingerprint,
    required this.comment,
    required this.offered,
    required this.withdrawn,
    required this.problem,
    required this.settings,
    required this.policy,
    required this.keeAgentConfirm,
    required this.destinationConstraints,
  });

  /// The entry's uuid, as 32 upper-case hex characters.
  final String entryUuid;

  /// The entry's title. User data: show it, never log it.
  final String title;

  /// The groups above the entry, root excluded, joined with `/`.
  final String groupPath;

  /// The key as it is served: the certificate for a certificate key (`.plainKey` is the key itself), otherwise the
  /// plain key. Null while [problem] is set.
  final SshPublicKey? publicKey;

  /// `SHA256:...` of the plain key, or null while [publicKey] is null.
  final String? fingerprint;

  /// The comment of the public key file, or empty.
  final String comment;

  /// KeeAgent's `AddAtDatabaseOpen`: the key is offered when the vault opens.
  final bool offered;

  /// The lifetime constraint ended for this key in this session. A withdrawn key is never offered or signed with.
  final bool withdrawn;

  /// Why [publicKey] is unknown, or null when it is known.
  final SshKeyProblem? problem;

  final KeeAgentSettings settings;
  final KeeVaultSshPolicy policy;

  /// KeeAgent's confirm constraint (`UseConfirmConstraintWhenAdding`).
  final bool keeAgentConfirm;

  /// The destination constraints, when `UseDestinationConstraintWhenAdding` is on. Otherwise empty.
  final List<KeeAgentDestinationConstraint> destinationConstraints;

  /// The key is offered now: it was added at open, its public key is known, and its lifetime has not ended.
  bool get isOffered => offered && !withdrawn && publicKey != null;
}

/// The agent's key registry. See the library comment for the lifecycle.
final class SshKeyRegistry {
  /// Starts listening to [port]. When the vault is already open, the keys are scanned at once.
  ///
  /// [signer] loads and signs with the decrypted keys. [clock] gives the time for expiry checks (the package `clock`
  /// default when null, so `withClock` in tests works). [log] receives counts and reasons only; the default writes to
  /// the app log.
  SshKeyRegistry({
    required this.port,
    required this.signer,
    clock_pkg.Clock? clock,
    void Function(String)? log,
    Random? random,
  }) : _clock = clock ?? clock_pkg.clock,
       _log = log ?? _defaultLog {
    // A fresh secret per registry: the digests of key files are keyed, so they cannot be checked against a guess.
    final rng = random ?? Random.secure();
    _digestKey = Uint8List.fromList(List<int>.generate(32, (_) => rng.nextInt(256)));
    _start();
  }

  /// The vault the registry reads and listens to.
  final SshAgentVaultPort port;

  /// Loads and signs with the decrypted keys.
  final SshSigner signer;
  final clock_pkg.Clock _clock;
  final void Function(String) _log;
  late final Uint8List _digestKey;
  late final StreamSubscription<SshAgentVaultSignal> _subscription;

  final StreamController<void> _changes = StreamController<void>.broadcast();
  final ApprovalCache _approvals = ApprovalCache();

  /// The keys by entry uuid. Kept while locked (the cached list) and rebuilt on each scan.
  final Map<String, _Record> _records = {};

  /// The decrypted handles by entry uuid.
  final Map<String, _Loaded> _loaded = {};

  /// Decryptions in progress, so that two requests for one key decrypt it once.
  final Map<String, Future<SshKeyHandle>> _inFlight = {};

  /// Keys whose public key is being learned in the background.
  final Set<String> _learning = {};

  final Map<String, Timer> _lifetimeTimers = {};
  final Set<String> _withdrawn = {};

  bool _unlocked = false;
  bool _scanned = false;
  bool _disposed = false;

  /// Bumped on every close and on dispose. A decryption that started before a bump drops its result.
  int _epoch = 0;

  /// True while the vault is loaded.
  bool get isUnlocked => _unlocked;

  /// True once a scan has happened. Stays true after a lock, so the public keys can still be listed while locked.
  bool get hasCachedList => _scanned;

  /// The approvals remembered until the vault locks. The registry owns the cache and clears it on every closed edge,
  /// so the controller never has to remember to do it.
  ApprovalCache get approvals => _approvals;

  /// Emits after any change to the keys, the handles or the lock state. A broadcast stream.
  Stream<void> get changes => _changes.stream;

  /// Every eligible key, in offer order: the policy's `order`, then the title, then the uuid. Includes keys that are not
  /// offered and keys with a [SshRegisteredKey.problem].
  List<SshRegisteredKey> get allKeys => [for (final record in _sortedRecords()) _keyOf(record)];

  /// The keys the agent offers, in offer order. A key is offered when it has the AddAtDatabaseOpen flag, its public key
  /// is known and its lifetime has not ended.
  List<SshRegisteredKey> get offeredKeys => [
    for (final key in allKeys)
      if (key.isOffered) key,
  ];

  /// The offered key whose served public key blob is [keyBlob], or null. Only offered keys match, so a key that is not
  /// offered cannot be signed with through a request that names it.
  SshRegisteredKey? findByBlob(Uint8List keyBlob) {
    for (final key in offeredKeys) {
      if (_bytesEqual(key.publicKey!.blob, keyBlob)) return key;
    }
    return null;
  }

  /// The decrypted handle for [key], decrypting it first when needed. The handle is kept until the vault locks or the
  /// entry changes.
  ///
  /// Throws [SshKeyRegistryException] with a reason: locked (no vault), entryGone, withdrawn, needsPassphrase,
  /// wrongPassphrase, unsupported or invalid.
  Future<SshKeyHandle> handleFor(SshRegisteredKey key) {
    final uuid = key.entryUuid;
    final loaded = _loaded[uuid];
    if (loaded != null && _unlocked) return Future<SshKeyHandle>.value(loaded.handle);
    final pending = _inFlight[uuid];
    if (pending != null) return pending;
    final future = _load(uuid);
    _inFlight[uuid] = future;
    return future.whenComplete(() => _inFlight.remove(uuid));
  }

  /// Stops listening, releases every handle and closes [changes]. The registry is not used afterwards.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _epoch++;
    unawaited(_subscription.cancel());
    _releaseEverything();
    _approvals.clear();
    _records.clear();
    unawaited(_changes.close());
  }

  // ---- Lifecycle ---------------------------------------------------------------------------------------------------

  void _start() {
    _subscription = port.signals.listen(_onSignal);
    if (port.isOpen) _onOpened();
  }

  void _onSignal(SshAgentVaultSignal signal) {
    if (_disposed) return;
    switch (signal) {
      case SshAgentVaultSignal.opened:
        _onOpened();
      case SshAgentVaultSignal.saved:
        if (_unlocked) _rescan();
      case SshAgentVaultSignal.closed:
        _onClosed();
    }
  }

  void _onOpened() {
    _unlocked = true;
    _withdrawn.clear();
    _rescan();
    _startLifetimeTimers();
    _log('ssh agent: vault opened, ${offeredKeys.length} of ${_records.length} keys offered');
    _emitChange();
  }

  void _onClosed() {
    if (!_unlocked) return;
    _unlocked = false;
    _epoch++;
    _cancelLifetimeTimers();
    _withdrawn.clear();
    _releaseEverything();
    _approvals.clear();
    _log('ssh agent: vault closed, keys released');
    _emitChange();
  }

  /// Scans every entry and rebuilds the list. Keeps the handles whose key file and passphrase are unchanged.
  void _rescan() {
    final file = port.openFile;
    if (file == null) return;
    final recycleBin = file.recycleBin;
    final dbSettings = KeeAgentDatabaseSettings.read(file);
    final now = _clock.now();

    final next = <String, _Record>{};
    for (final entry in file.body.rootGroup.getAllEntries(enterRecycleBin: false).values) {
      final info = SshKeyEntryInfo.read(entry, recycleBin: recycleBin, dbSettings: dbSettings, now: now);
      if (!info.isEligible) continue;
      final keyBytes = info.keyBytes!;
      final uuid = sshAgentUuidHex(entry.uuid);
      final digest = _digestOf(keyBytes, _resolvedPassphrase(file, entry));
      final previous = _records[uuid];
      final carried = previous != null && _bytesEqual(previous.digest, digest) ? previous : null;

      final fromFile = _publicKeyFromFiles(info);
      final learned = carried?.learned;
      final record = _Record(
        entryUuid: uuid,
        title: entry.getString(KdbxKeyCommon.TITLE)?.getText() ?? '',
        groupPath: _groupPathOf(entry, file.body.rootGroup),
        settings: info.settings!,
        policy: info.policy,
        digest: digest,
        filePublicKey: fromFile.key,
        filePublicKeyProblem: fromFile.problem,
        learned: learned,
      );
      next[uuid] = record;
      if (record.publicKey == null && fromFile.needsAsync && !_learning.contains(uuid)) {
        _learnInBackground(uuid, Uint8List.fromList(keyBytes), digest);
      }
    }

    // Handles for entries that are gone or changed are released; the rest stay.
    for (final uuid in _loaded.keys.toList()) {
      final record = next[uuid];
      if (record == null || !_bytesEqual(record.digest, _loaded[uuid]!.digest)) {
        _releaseHandle(uuid);
      }
    }
    _records
      ..clear()
      ..addAll(next);
    _scanned = true;
    _startLifetimeTimers();
    _emitChange();
  }

  // ---- Public keys -------------------------------------------------------------------------------------------------

  /// The public key the files give, in KeeAgent's order. [needsAsync] is set when the key is unencrypted but its public
  /// key can only be derived with async work.
  _FilePublicKey _publicKeyFromFiles(SshKeyEntryInfo info) {
    switch (info.publicKeySource) {
      case SshPublicKeySource.certificateFile:
      case SshPublicKeySource.publicKeyFile:
        try {
          return _FilePublicKey(key: _parsePublicKeyFile(info.publicKeyBytes!));
        } on SshUnsupportedKeyTypeException {
          return const _FilePublicKey(problem: SshKeyProblem.unsupported);
        } on Object {
          return const _FilePublicKey(problem: SshKeyProblem.invalid);
        }
      case SshPublicKeySource.embeddedInPrivateKey:
        return _publicKeyFromPrivateFile(info.keyBytes!);
      case null:
        return const _FilePublicKey(problem: SshKeyProblem.invalid);
    }
  }

  /// The first non-empty line of a `.pub` file, as an authorized_keys line.
  static SshPublicKey _parsePublicKeyFile(Uint8List bytes) {
    final text = utf8.decode(bytes, allowMalformed: true);
    final line = text.split('\n').map((l) => l.trim()).firstWhere((l) => l.isNotEmpty, orElse: () => '');
    if (line.isEmpty) throw const FormatException('empty public key file');
    return SshPublicKey.parseAuthorizedKeysLine(line);
  }

  /// The public key of a private key file that has no `.pub` sibling. Only the clear header of an OpenSSH file or a
  /// file with no passphrase is used; an encrypted file gives [SshKeyProblem.publicKeyNeedsDecryption].
  static _FilePublicKey _publicKeyFromPrivateFile(Uint8List bytes) {
    try {
      if (detectSshKeyFormat(bytes) == SshKeyFileFormat.openssh) {
        return _FilePublicKey(key: readOpenSshPublicKey(bytes));
      }
      final result = parseSshKeyFile(bytes);
      return switch (result) {
        SshKeyParsed(:final key) => _publicFromParsed(key),
        SshKeyNeedsAsync() => const _FilePublicKey(needsAsync: true),
        SshKeyNeedsPassphrase() => const _FilePublicKey(problem: SshKeyProblem.publicKeyNeedsDecryption),
        SshKeyWrongPassphrase() => const _FilePublicKey(problem: SshKeyProblem.invalid),
        SshKeyUnsupportedType() => const _FilePublicKey(problem: SshKeyProblem.unsupported),
        SshKeyInvalid() => const _FilePublicKey(problem: SshKeyProblem.invalid),
        SshKeyUnsupportedFormat() => const _FilePublicKey(problem: SshKeyProblem.invalid),
      };
    } on SshUnsupportedKeyTypeException {
      return const _FilePublicKey(problem: SshKeyProblem.unsupported);
    } on Object {
      return const _FilePublicKey(problem: SshKeyProblem.invalid);
    }
  }

  static _FilePublicKey _publicFromParsed(SshPrivateKey key) {
    final publicKey = _copyPublicKey(key);
    key.wipe();
    return _FilePublicKey(key: publicKey);
  }

  /// Derives the public key of an unencrypted key in the background (async parse). The result is applied only when the
  /// entry is still the same key and the vault has not been locked since.
  void _learnInBackground(String uuid, Uint8List keyBytes, Uint8List digest) {
    _learning.add(uuid);
    final epoch = _epoch;
    unawaited(() async {
      try {
        final result = await parseSshKeyFileAsync(keyBytes);
        if (result is! SshKeyParsed) return;
        final learnedKey = _copyPublicKey(result.key);
        result.key.wipe();
        if (epoch != _epoch || _disposed) return;
        final record = _records[uuid];
        if (record == null || !_bytesEqual(record.digest, digest) || record.publicKey != null) return;
        record.learned = learnedKey;
        _emitChange();
      } on Object {
        // Nothing about the file goes to the log: the key stays listed with its problem.
      } finally {
        _learning.remove(uuid);
      }
    }());
  }

  // ---- Decryption --------------------------------------------------------------------------------------------------

  Future<SshKeyHandle> _load(String uuid) async {
    final file = port.openFile;
    if (!_unlocked || file == null) throw const SshKeyRegistryException(SshKeyRegistryReason.locked, _lockedMessage);
    final record = _records[uuid];
    if (record == null) throw const SshKeyRegistryException(SshKeyRegistryReason.entryGone, _goneMessage);
    if (_withdrawn.contains(uuid)) {
      throw const SshKeyRegistryException(SshKeyRegistryReason.withdrawn, _withdrawnMessage);
    }
    switch (record.problem) {
      case SshKeyProblem.unsupported:
        throw const SshKeyRegistryException(SshKeyRegistryReason.unsupported, _unsupportedMessage);
      case SshKeyProblem.invalid:
        throw const SshKeyRegistryException(SshKeyRegistryReason.invalid, _invalidMessage);
      case SshKeyProblem.publicKeyNeedsDecryption:
      case null:
        break;
    }

    final entry = _findEntry(file, uuid);
    if (entry == null) throw const SshKeyRegistryException(SshKeyRegistryReason.entryGone, _goneMessage);
    final info = SshKeyEntryInfo.read(
      entry,
      recycleBin: file.recycleBin,
      dbSettings: KeeAgentDatabaseSettings.read(file),
      now: _clock.now(),
    );
    if (!info.isEligible || info.keyBytes == null) {
      throw const SshKeyRegistryException(SshKeyRegistryReason.entryGone, _goneMessage);
    }
    final keyBytes = Uint8List.fromList(info.keyBytes!);
    final passphrase = _resolvedPassphrase(file, entry);
    final digest = _digestOf(keyBytes, passphrase);
    if (!_bytesEqual(digest, record.digest)) {
      throw const SshKeyRegistryException(SshKeyRegistryReason.entryGone, _changedMessage);
    }

    final epoch = _epoch;
    final result = await parseSshKeyFileAsync(keyBytes, passphrase: passphrase.isEmpty ? null : passphrase);
    final parsed = switch (result) {
      SshKeyParsed(:final key) => key,
      SshKeyNeedsPassphrase() => throw const SshKeyRegistryException(
        SshKeyRegistryReason.needsPassphrase,
        _needsPassphraseMessage,
      ),
      SshKeyWrongPassphrase() => throw const SshKeyRegistryException(
        SshKeyRegistryReason.wrongPassphrase,
        _wrongPassphraseMessage,
      ),
      SshKeyUnsupportedType() => throw const SshKeyRegistryException(
        SshKeyRegistryReason.unsupported,
        _unsupportedMessage,
      ),
      _ => throw const SshKeyRegistryException(SshKeyRegistryReason.invalid, _invalidMessage),
    };

    final decryptedPublic = _copyPublicKey(parsed);
    final fileKey = record.filePublicKey;
    if (fileKey != null && !_bytesEqual(fileKey.plainKey.blob, decryptedPublic.plainKey.blob)) {
      parsed.wipe();
      throw const SshKeyRegistryException(SshKeyRegistryReason.invalid, _mismatchMessage);
    }

    final SshKeyHandle handle;
    try {
      handle = await signer.load(parsed);
    } on SshSignException {
      throw const SshKeyRegistryException(SshKeyRegistryReason.invalid, _invalidMessage);
    } finally {
      parsed.wipe();
    }

    if (epoch != _epoch || _disposed || _records[uuid] != record || !_unlocked) {
      signer.release(handle);
      throw const SshKeyRegistryException(SshKeyRegistryReason.locked, _lockedMessage);
    }
    _loaded[uuid] = _Loaded(handle, digest);
    if (fileKey == null && record.learned == null) {
      record.learned = decryptedPublic;
      _emitChange();
    } else {
      _emitChange();
    }
    return handle;
  }

  // ---- Lifetime ----------------------------------------------------------------------------------------------------

  /// Starts the withdrawal timer of every key with a lifetime constraint that has none yet this session.
  void _startLifetimeTimers() {
    for (final record in _records.values) {
      if (!record.settings.useLifetimeConstraintWhenAdding) continue;
      if (_withdrawn.contains(record.entryUuid) || _lifetimeTimers.containsKey(record.entryUuid)) continue;
      final seconds = record.settings.lifetimeConstraintDuration < 0 ? 0 : record.settings.lifetimeConstraintDuration;
      final uuid = record.entryUuid;
      _lifetimeTimers[uuid] = Timer(Duration(seconds: seconds), () => _withdraw(uuid));
    }
  }

  void _withdraw(String uuid) {
    _lifetimeTimers.remove(uuid);
    if (_disposed || !_unlocked) return;
    _withdrawn.add(uuid);
    _releaseHandle(uuid);
    _log('ssh agent: a key reached the end of its lifetime and was withdrawn');
    _emitChange();
  }

  void _cancelLifetimeTimers() {
    for (final timer in _lifetimeTimers.values) {
      timer.cancel();
    }
    _lifetimeTimers.clear();
  }

  // ---- Handles -----------------------------------------------------------------------------------------------------

  void _releaseHandle(String uuid) {
    final loaded = _loaded.remove(uuid);
    if (loaded != null) signer.release(loaded.handle);
  }

  void _releaseEverything() {
    for (final uuid in _loaded.keys.toList()) {
      _releaseHandle(uuid);
    }
  }

  // ---- Helpers -----------------------------------------------------------------------------------------------------

  Iterable<_Record> _sortedRecords() {
    final list = _records.values.toList()
      ..sort((a, b) {
        final byOrder = a.policy.order.compareTo(b.policy.order);
        if (byOrder != 0) return byOrder;
        final byTitle = a.title.compareTo(b.title);
        if (byTitle != 0) return byTitle;
        return a.entryUuid.compareTo(b.entryUuid);
      });
    return list;
  }

  SshRegisteredKey _keyOf(_Record record) {
    final key = record.publicKey;
    final constraints = record.settings.useDestinationConstraintWhenAdding
        ? record.settings.destinationConstraints
        : const <KeeAgentDestinationConstraint>[];
    return SshRegisteredKey(
      entryUuid: record.entryUuid,
      title: record.title,
      groupPath: record.groupPath,
      publicKey: key,
      fingerprint: key?.plainKey.fingerprintSha256(),
      comment: key?.comment ?? '',
      offered: record.settings.addAtDatabaseOpen,
      withdrawn: _withdrawn.contains(record.entryUuid),
      problem: record.problem,
      settings: record.settings,
      policy: record.policy,
      keeAgentConfirm: record.settings.useConfirmConstraintWhenAdding,
      destinationConstraints: constraints,
    );
  }

  void _emitChange() {
    if (!_changes.isClosed) _changes.add(null);
  }

  KdbxEntry? _findEntry(KdbxFile file, String uuid) {
    for (final entry in file.body.rootGroup.getAllEntries(enterRecycleBin: false).values) {
      if (sshAgentUuidHex(entry.uuid) == uuid) return entry;
    }
    return null;
  }

  /// The Password field with placeholders expanded, as KeeAgent does before it reads the key. Empty when there is none.
  static String _resolvedPassphrase(KdbxFile file, KdbxEntry entry) {
    final raw = entry.getString(KdbxKeyCommon.PASSWORD)?.getText() ?? '';
    if (raw.isEmpty) return '';
    return PlaceholderResolver(file).resolve(raw, entry);
  }

  /// HMAC-SHA256 of the key file bytes and the passphrase, under a secret of this registry. Never the passphrase itself.
  Uint8List _digestOf(Uint8List keyBytes, String passphrase) {
    final builder = BytesBuilder(copy: false)
      ..add(keyBytes)
      ..addByte(0)
      ..add(utf8.encode(passphrase));
    final digest = Hmac(sha256, _digestKey).convert(builder.takeBytes());
    return Uint8List.fromList(digest.bytes);
  }

  static String _groupPathOf(KdbxEntry entry, KdbxGroup root) {
    final names = <String>[];
    KdbxGroup? group = entry.parent;
    while (group != null && !identical(group, root)) {
      names.insert(0, group.name.get() ?? '');
      group = group.parent;
    }
    return names.join('/');
  }

  static SshPublicKey _copyPublicKey(SshPrivateKey key) =>
      SshPublicKey.parseBlob(Uint8List.fromList(key.publicKey.blob), comment: key.comment);

  static bool _bytesEqual(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  static void _defaultLog(String message) => l.i(message);

  static const _lockedMessage = 'the vault is locked';
  static const _goneMessage = 'the key is no longer in the vault';
  static const _changedMessage = 'the key changed since it was listed';
  static const _withdrawnMessage = 'the key was withdrawn when its lifetime ended';
  static const _needsPassphraseMessage = 'the key is encrypted and has no passphrase';
  static const _wrongPassphraseMessage = 'the passphrase does not open the key';
  static const _unsupportedMessage = 'the key type is not supported';
  static const _invalidMessage = 'the key file is not valid';
  static const _mismatchMessage = 'the key does not match its public key file';
}

/// A key the registry knows. Mutable only where the registry changes it (the learned public key).
final class _Record {
  _Record({
    required this.entryUuid,
    required this.title,
    required this.groupPath,
    required this.settings,
    required this.policy,
    required this.digest,
    required this.filePublicKey,
    required this.filePublicKeyProblem,
    required this.learned,
  });

  final String entryUuid;
  final String title;
  final String groupPath;
  final KeeAgentSettings settings;
  final KeeVaultSshPolicy policy;

  /// HMAC of the key file bytes and the resolved passphrase at scan time.
  final Uint8List digest;

  /// The public key from the `-cert.pub`, `.pub` or header, when there is one.
  final SshPublicKey? filePublicKey;
  final SshKeyProblem? filePublicKeyProblem;

  /// The public key learned by decrypting, or in the background, when no file gives one.
  SshPublicKey? learned;

  SshPublicKey? get publicKey => filePublicKey ?? learned;

  /// Why the public key is unknown, or null when it is known.
  SshKeyProblem? get problem =>
      publicKey != null ? null : (filePublicKeyProblem ?? SshKeyProblem.publicKeyNeedsDecryption);
}

/// A decrypted key the registry holds.
final class _Loaded {
  _Loaded(this.handle, this.digest);

  final SshKeyHandle handle;
  final Uint8List digest;
}

/// The result of reading the public key from the files of an entry.
final class _FilePublicKey {
  const _FilePublicKey({this.key, this.problem, this.needsAsync = false});

  final SshPublicKey? key;
  final SshKeyProblem? problem;
  final bool needsAsync;
}
