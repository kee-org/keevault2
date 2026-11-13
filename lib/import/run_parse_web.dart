import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_format.dart';
import 'package:keevault/import/input/import_input.dart';

/// The web has no isolates for this, so parsing runs on the main thread.
Future<ImportBatch> runParseImpl(ImportFormat format, ImportInput input, {String? password}) =>
    format.parse(input, password: password);
