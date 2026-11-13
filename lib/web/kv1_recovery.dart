import 'dart:convert';
import 'dart:typed_data';

import 'package:kdbx/kdbx.dart';

import '../vault_backend/user.dart';

import 'kv1_data.dart';

// Recovery of changes that Kee Vault 1 never uploaded (fileInfo `modified: true`): the decisions and records that do not
// need a browser, so that they can be unit tested. The browser access is in kv1_data.dart, the steps in
// lib/cubit/kv1_recovery_cubit.dart and the merge in VaultCubit.mergeRecoveredFile.

/// What happened to a KV1 file that had changes that were not uploaded.
enum Kv1RecoveryOutcome {
  /// Its changes were merged into the account vault (and saved and uploaded or queued for upload).
  merged,

  /// The user downloaded the raw file instead, because it could not be merged.
  downloaded,

  /// The user chose not to recover it.
  skipped,

  /// KV1 had no cached copy of it, so there was nothing to recover.
  missing,
}

/// A record that a KV1 file has been dealt with, valid for as long as [fingerprint] still matches the file's info.
class Kv1RecoveryRecord {
  const Kv1RecoveryRecord({required this.fingerprint, required this.outcome, required this.at});

  final String fingerprint;
  final Kv1RecoveryOutcome outcome;
  final DateTime at;

  Map<String, Object?> toJson() => {'fp': fingerprint, 'outcome': outcome.name, 'at': at.toUtc().toIso8601String()};

  static Kv1RecoveryRecord? fromJson(Object? json) {
    if (json is! Map) return null;
    final fingerprint = json['fp'];
    final outcome = Kv1RecoveryOutcome.values.where((o) => o.name == json['outcome']).firstOrNull;
    final at = DateTime.tryParse('${json['at']}');
    if (fingerprint is! String || outcome == null || at == null) return null;
    return Kv1RecoveryRecord(fingerprint: fingerprint, outcome: outcome, at: at);
  }
}

/// Kee Vault 2's own record, in its own storage, of what it has done about each KV1 file (keyed by the file's ID, which
/// is a random UUID so says nothing about the user).
class Kv1RecoveryRecords {
  Kv1RecoveryRecords(this._store);

  final Kv1RecoveryRecordStore _store;

  Map<String, Kv1RecoveryRecord> load() {
    final raw = _store.read();
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final result = <String, Kv1RecoveryRecord>{};
      for (final entry in decoded.entries) {
        final record = Kv1RecoveryRecord.fromJson(entry.value);
        if (entry.key is String && record != null) result[entry.key as String] = record;
      }
      return result;
    } catch (_) {
      return {};
    }
  }

  void record(Kv1FileInfo file, Kv1RecoveryOutcome outcome, {DateTime? now}) {
    final records = load();
    records[file.id] = Kv1RecoveryRecord(fingerprint: file.fingerprint, outcome: outcome, at: now ?? DateTime.now());
    _store.write(jsonEncode(records.map((key, value) => MapEntry(key, value.toJson()))));
  }

  bool isHandled(Kv1FileInfo file) => load()[file.id]?.fingerprint == file.fingerprint;
}

/// The files of the account vault that have changes KV1 never uploaded and that nothing has been done about yet.
List<Kv1FileInfo> kv1FilesNeedingRecovery(Iterable<Kv1FileInfo> files, Map<String, Kv1RecoveryRecord> records) {
  return files
      .where((file) => file.modified && file.isAccountVault && records[file.id]?.fingerprint != file.fingerprint)
      .toList();
}

/// The result of trying to merge a recovered KV1 file into the open vault.
enum Kv1MergeResult {
  /// Merged, and saved locally. Upload follows (or is queued if offline).
  merged,

  /// The credentials did not open the file.
  wrongPassword,

  /// The file is not a copy of the open vault, or is damaged or too new to merge. Nothing was changed.
  incompatible,

  /// The vault is not in a state that can take the merge right now (busy, locked or being edited). Try again later.
  busy,

  /// Something unexpected went wrong. Nothing was lost but the merge did not complete.
  failed,
}

/// What Kv1RecoveryCubit (lib/cubit/kv1_recovery_cubit.dart) needs from the vault, implemented by VaultCubit.
abstract interface class Kv1RecoveryVault {
  /// The credentials of the open vault, or null when no vault is open.
  Credentials? get currentCredentials;

  /// The vault is open, idle and has no unsaved changes, so a merge can start.
  bool get canAcceptRecoveredFile;

  /// Merges [bytes] (an encrypted KDBX file) into the open vault using the same merge as a refresh from the server,
  /// saves it and starts the upload. [credentialsDiffer] says [credentials] are not the open vault's own.
  Future<Kv1MergeResult> mergeRecoveredFile(
    User user,
    Uint8List bytes,
    Credentials credentials, {
    required bool credentialsDiffer,
  });
}
