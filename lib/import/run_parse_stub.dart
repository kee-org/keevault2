import 'package:keevault/import/import_batch.dart';
import 'package:keevault/import/import_format.dart';
import 'package:keevault/import/input/import_input.dart';

/// Platforms that are neither native nor web: parsing runs directly.
Future<ImportBatch> runParseImpl(ImportFormat format, ImportInput input, {String? password}) =>
    format.parse(input, password: password);
