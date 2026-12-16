import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:bloc/bloc.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/files/file_exporter.dart';
import 'package:keevault/logging/logger.dart';
import 'package:keevault/vault_backend/user.dart';
import 'package:keevault/web/kv1_cleanup.dart';
import 'package:keevault/web/kv1_data.dart';
import 'package:keevault/web/kv1_recovery.dart';
import 'package:meta/meta.dart';

part 'kv1_recovery_state.dart';

/// Recovers changes that Kee Vault 1 never uploaded (web only, after the cut-over to Kee Vault 2 on the same origin).
///
/// KV1 kept an encrypted copy of the vault in the browser and marked it `modified` until its changes had been synced,
/// opening the copy at the next start to sync them. KV2 never reads that copy, so once the account vault is open
/// [check] looks for one for this user, opens it with the vault's own credentials (asking for the old password when
/// they no longer fit), merges it into the open vault, saves and uploads. The last resort is downloading the raw file.
/// Each file is dealt with once ([Kv1RecoveryRecords]). KV1's own data is never changed.
class Kv1RecoveryCubit extends Cubit<Kv1RecoveryState> {
  Kv1RecoveryCubit({
    required this._vault,
    required this._data,
    required this._records,
    required this._cleanup,
    bool? enabled,
    this._exporter,
    this._clock = DateTime.now,
    Stream<void>? resetSignals,
  }) : _enabled = enabled ?? PlatformCapabilities.current.supportsKv1DataRecovery,
       super(const Kv1RecoveryIdle()) {
    _resetSubscription = resetSignals?.listen((_) => reset());
  }

  StreamSubscription<void>? _resetSubscription;

  @override
  Future<void> close() async {
    await _resetSubscription?.cancel();
    return super.close();
  }

  final Kv1RecoveryVault _vault;
  final Kv1Data _data;
  final Kv1RecoveryRecords _records;
  final Kv1LegacyCleanup _cleanup;
  final bool _enabled;
  final FileExporter? _exporter;
  final DateTime Function() _clock;

  bool _running = false;
  String? _finishedForUser;
  User? _user;
  final Queue<Kv1FileInfo> _queue = Queue();
  Uint8List? _currentBytes;
  int _recovered = 0;

  /// The old password that was just tried and did not open the file, so that it can be offered again for a correction.
  /// Kept in memory only, until it is no longer needed.
  String? get failedPassword => _failedPassword;
  String? _failedPassword;

  /// The user cancelled instead of correcting the password.
  void forgetFailedPassword() => _failedPassword = null;

  /// The vault has been locked or the user has signed out: start again at the next unlock.
  void reset() {
    _finishedForUser = null;
    _user = null;
    _queue.clear();
    _currentBytes = null;
    _failedPassword = null;
    _recovered = 0;
    if (state is! Kv1RecoveryIdle) emit(const Kv1RecoveryIdle());
  }

  /// The completion message has been shown.
  void acknowledge() {
    if (state is Kv1RecoveryCompleted) emit(const Kv1RecoveryIdle());
  }

  /// Looks for unrecovered changes for [user] and recovers them, when the vault is ready for that. Safe to call as often
  /// as convenient: it does nothing while it is waiting for the user, working, or finished for this user.
  Future<void> check(User user) async {
    if (!_enabled || _running) return;
    final userKey = user.id ?? user.emailHashed ?? '';
    if (_finishedForUser == userKey) return;
    if (_user != null && _queue.isNotEmpty) return; // waiting for the user to choose
    if (!_vault.canAcceptRecoveredFile) return;
    _running = true;
    try {
      _user = user;
      final candidates = _data.userIdCandidates(userId: user.id, emailHashed: user.emailHashed);
      final pending = kv1FilesNeedingRecovery(_data.fileInfosForUser(candidates), _records.load());
      if (pending.isEmpty) {
        l.i('No unsynced Kee Vault 1 changes to recover');
        await _finish(userKey);
        return;
      }
      l.i('Found ${pending.length} Kee Vault 1 file(s) with unsynced changes');
      _queue
        ..clear()
        ..addAll(pending);
      _recovered = 0;
      await _processQueue(userKey);
    } catch (e, st) {
      l.e('Checking for unsynced Kee Vault 1 changes failed', error: e, stackTrace: st);
      _queue.clear();
      _currentBytes = null;
      // Not finished: it will be tried again next time the vault is idle. Nothing has been changed.
      if (state is! Kv1RecoveryIdle) emit(const Kv1RecoveryIdle());
    } finally {
      _running = false;
    }
  }

  Future<void> _processQueue(String userKey) async {
    while (_queue.isNotEmpty) {
      final file = _queue.first;
      _currentBytes ??= await _data.readFileBytes(file.id);
      final bytes = _currentBytes;
      if (bytes == null || bytes.isEmpty) {
        l.w('The Kee Vault 1 cache has no copy of a file with unsynced changes');
        _records.record(file, Kv1RecoveryOutcome.missing, now: _clock());
        _next();
        continue;
      }
      final creds = _vault.currentCredentials;
      if (creds == null) {
        _queue.clear();
        _currentBytes = null;
        return;
      }
      emit(const Kv1RecoveryInProgress());
      final result = await _vault.mergeRecoveredFile(_user!, bytes, creds, credentialsDiffer: false);
      if (!await _handle(file, result, passwordWasSupplied: false)) return;
    }
    await _finish(userKey);
  }

  /// Acts on a merge result. Returns true when it is time to continue with the next file.
  Future<bool> _handle(Kv1FileInfo file, Kv1MergeResult result, {required bool passwordWasSupplied}) async {
    switch (result) {
      case Kv1MergeResult.merged:
        l.i('Recovered unsynced changes from a Kee Vault 1 file');
        _records.record(file, Kv1RecoveryOutcome.merged, now: _clock());
        _recovered++;
        _next();
        return true;
      case Kv1MergeResult.wrongPassword:
        emit(Kv1RecoveryPasswordRequired(lastAttemptFailed: passwordWasSupplied));
        return false;
      case Kv1MergeResult.incompatible:
      case Kv1MergeResult.failed:
        l.w('A Kee Vault 1 file with unsynced changes could not be merged (${result.name})');
        emit(const Kv1RecoveryUnmergeable());
        return false;
      case Kv1MergeResult.busy:
        // Not the user's problem: try again when the vault is next idle
        _queue.clear();
        _currentBytes = null;
        if (state is! Kv1RecoveryIdle) emit(const Kv1RecoveryIdle());
        return false;
    }
  }

  void _next() {
    if (_queue.isNotEmpty) _queue.removeFirst();
    _currentBytes = null;
    _failedPassword = null;
  }

  Future<void> _finish(String userKey) async {
    _finishedForUser = userKey;
    if (_recovered > 0) {
      emit(Kv1RecoveryCompleted(_recovered));
    } else if (state is! Kv1RecoveryIdle) {
      emit(const Kv1RecoveryIdle());
    }
    _recovered = 0;
    // Does nothing unless the build has switched cleanup on, and then only when no file still needs recovery
    final cleaned = await _cleanup.run();
    if (cleaned != Kv1CleanupResult.disabled) l.i('Kee Vault 1 data cleanup: ${cleaned.name}');
  }

  /// The user has entered the password the vault had when the changes were made.
  Future<void> submitOldPassword(String password) async {
    if (_running || state is! Kv1RecoveryPasswordRequired || _queue.isEmpty || _currentBytes == null) return;
    _running = true;
    _failedPassword = null;
    try {
      final file = _queue.first;
      final userKey = _user?.id ?? _user?.emailHashed ?? '';
      final creds = Credentials(ProtectedValue.fromString(password));
      emit(const Kv1RecoveryInProgress());
      final result = await _vault.mergeRecoveredFile(_user!, _currentBytes!, creds, credentialsDiffer: true);
      // Set before the state that offers it is emitted, and not if the vault was locked during the attempt
      if (result == Kv1MergeResult.wrongPassword && _queue.isNotEmpty) _failedPassword = password;
      if (await _handle(file, result, passwordWasSupplied: true)) await _processQueue(userKey);
    } catch (e, st) {
      l.e('Recovering Kee Vault 1 changes with the old password failed', error: e, stackTrace: st);
      emit(const Kv1RecoveryUnmergeable());
    } finally {
      _running = false;
    }
  }

  /// The last resort: hands the raw (still encrypted) Kee Vault 1 file to the user, who can open it with the password it
  /// had then in any KeePass compatible app. Returns false if the download failed or was cancelled.
  Future<bool> downloadFile() async {
    if (_running || _queue.isEmpty || _currentBytes == null) return false;
    final file = _queue.first;
    final userKey = _user?.id ?? _user?.emailHashed ?? '';
    try {
      final saved = await (_exporter ?? FileExporter.instance).saveFile(
        fileName: 'kee-vault-1-unsynced-changes-${_clock().millisecondsSinceEpoch}.kdbx',
        data: _currentBytes!,
      );
      if (saved == null) return false;
    } catch (e, st) {
      l.e('Downloading the Kee Vault 1 file failed', error: e, stackTrace: st);
      return false;
    }
    l.i('The user downloaded a Kee Vault 1 file with unsynced changes');
    _records.record(file, Kv1RecoveryOutcome.downloaded, now: _clock());
    _next();
    _running = true;
    try {
      await _processQueue(userKey);
    } finally {
      _running = false;
    }
    return true;
  }

  /// The user chose not to recover the file.
  Future<void> skip() async {
    if (_running || _queue.isEmpty) return;
    final file = _queue.first;
    final userKey = _user?.id ?? _user?.emailHashed ?? '';
    l.i('The user skipped recovering a Kee Vault 1 file');
    _records.record(file, Kv1RecoveryOutcome.skipped, now: _clock());
    _next();
    _running = true;
    try {
      await _processQueue(userKey);
    } finally {
      _running = false;
    }
  }
}
