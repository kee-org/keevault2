import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_format.dart';
import 'package:keevault/import/input/import_input.dart';

import 'run_parse_stub.dart'
    if (dart.library.io) 'run_parse_io.dart'
    if (dart.library.js_interop) 'run_parse_web.dart'
    as impl;

/// Parses [input] with [format], off the UI thread where the platform allows it.
///
/// Throws the same exceptions [ImportFormat.parse] would: [ImportFormatException], [ImportPasswordRequired] and
/// [ImportWrongPassword] reach the caller with their code intact.
Future<ImportBatch> runParse(ImportFormat format, ImportInput input, {String? password}) =>
    impl.runParseImpl(format, input, password: password);
