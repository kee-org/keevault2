import 'package:bloc/bloc.dart';
import 'package:flutter/foundation.dart';
import 'package:jiffy/jiffy.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_exceptions.dart';
import 'package:keevault/import/import_format.dart';
import 'package:keevault/import/input/import_input.dart';
import 'package:keevault/import/kdbx_builder.dart';
import 'package:keevault/import/run_parse.dart';
import 'package:keevault/logging/logger.dart';
import 'package:keevault/vault_file.dart';
import 'package:keevault/widgets/import/import_file_source.dart';
import 'package:matomo_tracker/matomo_tracker.dart';

part 'import_state.dart';

/// The flow of one "Import from another app" screen: pick, read, (password), preview, import.
///
/// The plaintext input and batch are kept only while the user is deciding. [confirm] drops them.
class ImportCubit extends Cubit<ImportState> {
  final ImportFileSource _source;
  final List<ImportFormat> _formats;
  ImportFormatId _formatId;
  ImportFormat _chosen;

  ImportInput? _input;
  ImportBatch? _batch;

  /// Changes whenever the file or format changes, so a slow parse cannot overwrite a newer result.
  int _session = 0;

  /// Failures where another format could plausibly read the file. The others (too large, encrypted, a bad quote) are
  /// about the file itself, so no lookalike is offered for them.
  static const _formatErrorCodesWithLookalike = {
    ImportErrorCodes.missingColumns,
    ImportErrorCodes.unrecognised,
    ImportErrorCodes.notZip,
    ImportErrorCodes.noRows,
  };

  ImportCubit(ImportFormatId format, {ImportFileSource? source, List<ImportFormat>? formats})
    : _source = source ?? ImportFileSource.instance,
      _formats = formats ?? ImportFormats.all,
      _formatId = format,
      _chosen = _findFormat(formats ?? ImportFormats.all, format),
      super(ImportIdle());

  /// The format the screen is for, or the one the user switched to.
  ImportFormatId get format => _formatId;

  /// Asks the user for a file. Does nothing when they cancel.
  Future<void> pickFile() async {
    final ImportInput? input;
    try {
      input = await _source.pick(allowedExtensions: _chosen.fileExtensions);
    } on Exception catch (e) {
      l.w('Picking an import file failed: ${e.runtimeType}');
      _emitNow(ImportFailed(code: ImportFailed.genericCode, format: _formatId));
      return;
    }
    if (input == null) return;
    await loadInput(input);
  }

  /// Reads [input] with the current format, or asks for a password if the file is encrypted.
  Future<void> loadInput(ImportInput input) async {
    _session++;
    _input = input;
    _batch = null;
    await _process(input, session: _session);
  }

  /// Retries the retained file with the password the user typed. The password is not kept.
  Future<void> submitPassword(String password) async {
    final input = _input;
    if (input == null) return;
    await _process(input, session: _session, password: password);
  }

  /// Parses the retained file again with another format.
  Future<void> switchFormat(ImportFormatId id) async {
    _chosen = _findFormat(_formats, id);
    _formatId = id;
    _session++;
    _batch = null;
    final input = _input;
    if (input == null) return;
    await _process(input, session: _session);
  }

  /// Drops the file and the batch, and returns to idle.
  void reset() {
    _session++;
    _input = null;
    _batch = null;
    _emitNow(ImportIdle());
  }

  /// Adds the previewed items to [destination] as a new group. On success the cubit's data is dropped and the vault
  /// emits [VaultImported], which the completion screen handles.
  Future<void> confirm({
    required VaultCubit vaultCubit,
    required LocalVaultFile destination,
    required String sourceName,
    DateTime? now,
  }) async {
    final batch = _batch;
    if (batch == null) return;
    final stopwatch = Stopwatch()..start();
    _emitNow(ImportInProgress());
    try {
      final built = ImportBatchToKdbx.build(
        batch,
        destinationMeta: destination.files.current.body.meta,
        sourceName: sourceName,
        sourceTag: sourceName,
      );
      final dateTime = Jiffy.parseFromDateTime(now ?? DateTime.now()).format(pattern: 'd MMM yyyy HH:mm');
      final groupName = CurrentStrings.current.importGroupName(sourceName, dateTime);
      l.i('Importing ${batch.items.length} items from ${_formatId.key} (${built.issues.length} build warnings)');
      await vaultCubit.importExternal(destination, built.file, groupName: groupName);
      _forget();
      _track('Success', stopwatch.elapsedMilliseconds);
    } on Exception catch (e) {
      l.e('Import of ${_formatId.key} into the vault failed: ${e.runtimeType}');
      _forget();
      _track('Error', stopwatch.elapsedMilliseconds);
      _emitNow(ImportFailed(code: ImportFailed.genericCode, format: _formatId));
    }
  }

  Future<void> _process(ImportInput input, {required int session, String? password}) async {
    _emitNow(ImportReading());
    try {
      input.checkLimits();
      if (password == null && _chosen.needsPassword(input)) {
        _emitIfCurrent(session, ImportNeedsPassword());
        return;
      }
      final batch = await runParse(_chosen, input, password: password);
      if (!_isCurrent(session)) return;
      // Every source reports kept passkeys the same way, so the preview can say how many will be stored.
      for (final item in batch.items) {
        for (var i = 0; i < item.passkeys.length; i++) {
          batch.issues.add(ImportIssue(ImportIssueCodes.passkeyKept, detail: item.sourceId));
        }
      }
      _batch = batch;
      final lookalike = _lookalikeFor(input);
      l.i('Read ${_formatId.key} file: ${batch.items.length} items, ${batch.issues.length} warnings');
      _emitIfCurrent(
        session,
        ImportPreviewReady(format: _formatId, fileName: input.name, batch: batch, lookalike: lookalike),
      );
    } on ImportWrongPassword {
      _emitIfCurrent(session, ImportNeedsPassword(wrongPassword: true));
    } on ImportPasswordRequired {
      _emitIfCurrent(session, ImportNeedsPassword());
    } on ImportFormatException catch (e) {
      l.w('Reading ${_formatId.key} file failed: ${e.code}');
      final lookalike = _formatErrorCodesWithLookalike.contains(e.code) ? _lookalikeFor(input) : null;
      _emitIfCurrent(session, ImportFailed(code: e.code, detail: e.detail, format: _formatId, lookalike: lookalike));
    } on Exception catch (e) {
      l.e('Reading ${_formatId.key} file failed: ${e.runtimeType}');
      _emitIfCurrent(session, ImportFailed(code: ImportFailed.genericCode, format: _formatId));
    }
  }

  /// The format the file looks like, when the chosen format does not claim it. Null when detection fails, because
  /// a lookalike is only a hint.
  ImportFormatId? _lookalikeFor(ImportInput input) {
    try {
      if (_chosen.detect(input) == ImportDetection.yes) return null;
      for (final format in _formats) {
        if (format.id == _formatId) continue;
        if (format.detect(input) == ImportDetection.yes) return format.id;
      }
      return null;
    } catch (e) {
      l.w('Looking for a lookalike format failed: ${e.runtimeType}');
      return null;
    }
  }

  void _forget() {
    _input = null;
    _batch = null;
  }

  bool _isCurrent(int session) => !isClosed && session == _session;

  void _emitIfCurrent(int session, ImportState state) {
    if (_isCurrent(session)) emit(state);
  }

  void _emitNow(ImportState state) {
    if (!isClosed) emit(state);
  }

  void _track(String action, int elapsedMs) {
    try {
      MatomoTracker.instance.trackEvent(
        eventInfo: EventInfo(category: 'Import', action: action, name: _formatId.key, value: elapsedMs),
      );
    } catch (e) {
      l.w('Failed to track import event $action: ${e.runtimeType}');
    }
  }
}

ImportFormat _findFormat(List<ImportFormat> formats, ImportFormatId id) {
  for (final format in formats) {
    if (format.id == id) return format;
  }
  throw StateError('Import format ${id.key} is not registered');
}
