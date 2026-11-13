import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// The import parsers run on the web, so nothing under lib/import may import dart:io or
// dart:isolate, except the native implementation files (*_io.dart) that the conditional imports in run_parse.dart select.
// Parsers also stay UI-free: no Flutter or Material imports. This is a text check, like test/ci_pubspec_check_test.dart.

final _forbiddenImport = RegExp(r'''^\s*(import|export)\s+['"]dart:(io|isolate)['"]''', multiLine: true);
final _forbiddenUiImport = RegExp(r'''^\s*(import|export)\s+['"]package:(flutter/|material_ui)''', multiLine: true);

List<File> _dartFilesUnder(String dir) {
  final root = Directory(dir);
  expect(root.existsSync(), isTrue, reason: '$dir must exist (run the tests from the package root)');
  return root
      .listSync(recursive: true, followLinks: false)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
}

void main() {
  late List<File> files;

  setUpAll(() {
    files = _dartFilesUnder('lib/import');
  });

  test('lib/import has Dart files to check', () {
    expect(files, isNotEmpty);
  });

  test('no file under lib/import imports dart:io or dart:isolate, except *_io.dart', () {
    final offenders = <String>[];
    for (final file in files) {
      final name = file.path.split(Platform.pathSeparator).last;
      if (name.endsWith('_io.dart')) continue;
      if (_forbiddenImport.hasMatch(file.readAsStringSync())) offenders.add(file.path);
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'These files import dart:io or dart:isolate but are not *_io.dart, so they would break the web build '
          'and the browser tests. Move the native code into a *_io.dart file behind a conditional import:\n'
          '${offenders.join('\n')}',
    );
  });

  test('no file under lib/import imports package:flutter/ or package:material_ui', () {
    final offenders = <String>[];
    for (final file in files) {
      if (_forbiddenUiImport.hasMatch(file.readAsStringSync())) offenders.add(file.path);
    }
    expect(
      offenders,
      isEmpty,
      reason: 'Parsers must stay UI-free. These files import Flutter or material_ui:\n${offenders.join('\n')}',
    );
  });
}
