import 'dart:isolate';
import 'dart:typed_data';

import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_format.dart';
import 'package:keevault/import/input/import_input.dart';

/// The result of a parse inside the isolate. Exceptions are returned as values rather than thrown across the
/// isolate boundary, because Isolate.run would otherwise wrap them in a RemoteError.
class _ParseOutcome {
  final ImportBatch? batch;
  final Exception? error;

  const _ParseOutcome.ok(ImportBatch this.batch) : error = null;
  const _ParseOutcome.failed(Exception this.error) : batch = null;
}

Future<ImportBatch> runParseImpl(ImportFormat format, ImportInput input, {String? password}) async {
  // Some formats call code that must stay on the main isolate (Argon2 manages its own isolate or worker).
  if (!format.useIsolate(input)) return format.parse(input, password: password);
  // Only the name and bytes are sent: the input's decoded text and zip cache are rebuilt in the isolate.
  final name = input.name;
  final bytes = input.bytes;
  final outcome = await Isolate.run(() => _parseOrCapture(format, name, bytes, password));
  final error = outcome.error;
  if (error != null) throw error;
  return outcome.batch!;
}

Future<_ParseOutcome> _parseOrCapture(ImportFormat format, String name, Uint8List bytes, String? password) async {
  try {
    final batch = await format.parse(ImportInput(name, bytes), password: password);
    return _ParseOutcome.ok(batch);
  } on Exception catch (e) {
    return _ParseOutcome.failed(e);
  } catch (_) {
    // An Error (a bug) inside the isolate. Report it as a plain exception so the caller treats it as generic.
    return _ParseOutcome.failed(Exception('import parser failed'));
  }
}
