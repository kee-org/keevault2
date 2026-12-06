import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// The SSH agent core must stay web-safe (rule 4 of reports/ssh_agent_stages.md): nothing under lib/ssh_agent may import
// dart:io, dart:isolate or dart:ffi, except the native implementation files (*_io.dart, *_ffi.dart) that conditional
// imports select. The pure layers (protocol, keys, keeagent, crypto, policy, agent) also stay UI-free. This is a text
// check, like test/import/web_safety_test.dart.
//
// Folders that a later stage has not created yet are skipped, so this test passes with only the protocol files.

final _forbiddenNativeImport = RegExp(r'''^\s*(import|export)\s+['"]dart:(io|isolate|ffi)['"]''', multiLine: true);
final _forbiddenUiImport = RegExp(
  r'''^\s*(import|export)\s+['"]package:(flutter/|material_ui|cupertino_ui)''',
  multiLine: true,
);

const _pureLayers = ['protocol', 'keys', 'keeagent', 'crypto', 'policy', 'agent'];

List<File> _dartFilesUnder(String dir) {
  final root = Directory(dir);
  if (!root.existsSync()) return const [];
  return root
      .listSync(recursive: true, followLinks: false)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
}

bool _isNativeFile(File file) {
  final name = file.uri.pathSegments.last;
  return name.endsWith('_io.dart') || name.endsWith('_ffi.dart');
}

void main() {
  late List<File> allFiles;

  setUpAll(() {
    expect(
      Directory('lib/ssh_agent').existsSync(),
      isTrue,
      reason: 'lib/ssh_agent must exist (run the tests from the package root)',
    );
    allFiles = _dartFilesUnder('lib/ssh_agent');
  });

  test('lib/ssh_agent has the protocol Dart files to check', () {
    expect(allFiles.where((f) => f.path.contains('protocol')), isNotEmpty);
  });

  test('no file under lib/ssh_agent imports dart:io, dart:isolate or dart:ffi, except *_io.dart and *_ffi.dart', () {
    final offenders = <String>[];
    for (final file in allFiles) {
      if (_isNativeFile(file)) continue;
      if (_forbiddenNativeImport.hasMatch(file.readAsStringSync())) offenders.add(file.path);
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'These files import dart:io, dart:isolate or dart:ffi but are not *_io.dart or *_ffi.dart, so they would '
          'break the web build. Move the native code into a *_io.dart file behind a conditional import:\n'
          '${offenders.join('\n')}',
    );
  });

  test('pure layers under lib/ssh_agent import no Flutter or material_ui', () {
    final offenders = <String>[];
    for (final layer in _pureLayers) {
      for (final file in _dartFilesUnder('lib/ssh_agent/$layer')) {
        if (_forbiddenUiImport.hasMatch(file.readAsStringSync())) offenders.add(file.path);
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'The protocol, keys, keeagent, crypto, policy and agent layers must stay UI-free. These files import '
          'Flutter or material_ui:\n${offenders.join('\n')}',
    );
  });

  test('the check finds a forbidden import when there is one', () {
    expect(_forbiddenNativeImport.hasMatch("import 'dart:io';\n"), isTrue);
    expect(_forbiddenNativeImport.hasMatch("export 'dart:ffi';\n"), isTrue);
    expect(_forbiddenNativeImport.hasMatch("import 'dart:typed_data';\n"), isFalse);
    expect(_forbiddenUiImport.hasMatch("import 'package:flutter/material.dart';\n"), isTrue);
  });
}
