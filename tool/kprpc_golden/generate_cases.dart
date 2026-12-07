// Generates the Dart test data from the KeePassRPC golden harness output (tool/kprpc_golden/run.sh).
//
// Run by tool/kprpc_golden/run.sh after it has copied the harness output into the repository, or by hand, from
// anywhere: `dart tool/kprpc_golden/generate_cases.dart`. It writes, in the keevault2 repository:
//   test/kprpc/golden/index.json                   with --passkeys-index <file>: the passkey cases of that index are
//                                                  merged into the base index first (their golden files must already
//                                                  be in test/kprpc/golden, which run.sh copies)
//   test/kprpc/kprpc_fixtures.g.dart               the fixture vaults (base64 of the .kdbx files in test/kprpc/fixtures),
//                                                  the master password and every golden response and state
//   test/kprpc/service/golden_cases.g.dart         every case: file, method, params, features, vaults, the summaries of
//                                                  results that are not recorded (GeneratePasswordFromProfile), and the
//                                                  prior request of a passkey replay case
//   test/kprpc/dto/golden_write_params.dart        the `params` text of every AddEntry and UpdateEntry case
//   test/kprpc/matching/find_entries_cases.g.dart  every FindEntries case that runs against one vault
// Browser tests cannot read files, so the data is compiled in. Only dart:io, dart:convert and dart:typed_data are used,
// so the plain Dart SDK runs it. The Dart files are formatted with `dart format --line-length 120`.

import 'dart:convert';
import 'dart:io';

void main(List<String> args) async {
  final repo = _repositoryRoot();
  final golden = Directory('${repo.path}/test/kprpc/golden');
  final indexFile = File('${golden.path}/index.json');
  var index = jsonDecode(indexFile.readAsStringSync()) as Map<String, dynamic>;

  final passkeysFlag = args.indexOf('--passkeys-index');
  if (passkeysFlag >= 0) {
    if (passkeysFlag + 1 >= args.length) {
      stderr.writeln('usage: generate_cases.dart [--passkeys-index <index.json of the passkey run>]');
      exit(2);
    }
    final passkeys = jsonDecode(File(args[passkeysFlag + 1]).readAsStringSync()) as Map<String, dynamic>;
    index = _mergePasskeys(index, passkeys);
    indexFile.writeAsStringSync(_indexText(index));
  }

  final cases = [for (final c in index['cases'] as List<dynamic>) c as Map<String, dynamic>];
  final written = <String>[
    _write(repo, 'test/kprpc/kprpc_fixtures.g.dart', _fixtures(repo, index)),
    _write(repo, 'test/kprpc/service/golden_cases.g.dart', _goldenCases(cases)),
    _write(repo, 'test/kprpc/dto/golden_write_params.dart', _writeParams(cases)),
    _write(repo, 'test/kprpc/matching/find_entries_cases.g.dart', _findEntriesCases(cases)),
  ];

  final result = await Process.run(Platform.resolvedExecutable, [
    'format',
    '--line-length',
    '120',
    ...written.where((p) => p.endsWith('.dart') && !p.endsWith('kprpc_fixtures.g.dart')).map((p) => '${repo.path}/$p'),
  ]);
  if (result.exitCode != 0) {
    stderr.writeln(result.stdout);
    stderr.writeln(result.stderr);
    exit(1);
  }
  stdout.writeln('generated: ${written.join(', ')}');
}

Directory _repositoryRoot() {
  var dir = File(Platform.script.toFilePath()).parent;
  while (!File('${dir.path}/pubspec.yaml').existsSync()) {
    final parent = dir.parent;
    if (parent.path == dir.path) throw StateError('pubspec.yaml not found above ${Platform.script}');
    dir = parent;
  }
  return dir;
}

String _write(Directory repo, String path, String text) {
  File('${repo.path}/$path').writeAsStringSync(text);
  return path;
}

/// index.json in the layout the harness writes: one top-level member per line, and one case per line in `cases`.
String _indexText(Map<String, dynamic> index) {
  final out = StringBuffer('{\n');
  final keys = index.keys.where((k) => k != 'cases').toList();
  for (final key in keys) {
    out.writeln('  ${jsonEncode(key)}: ${jsonEncode(index[key])},');
  }
  out.writeln('  "cases": [');
  final cases = index['cases'] as List<dynamic>;
  for (var i = 0; i < cases.length; i++) {
    out.write('    ${jsonEncode(cases[i])}');
    out.writeln(i < cases.length - 1 ? ',' : '');
  }
  out.writeln('  ]');
  out.writeln('}');
  return out.toString();
}

/// Adds the passkey run's cases, and its record and notes, to the base index. The base index is the one run.sh copied
/// from the base run, so it has no passkey cases; a second merge would be refused.
Map<String, dynamic> _mergePasskeys(Map<String, dynamic> base, Map<String, dynamic> passkeys) {
  if (passkeys['set'] != 'passkeys') throw StateError('the passkeys index has set ${passkeys['set']}');
  if (base.containsKey('keepassrpcPasskeys')) throw StateError('the base index already holds passkey cases');
  final baseCases = [for (final c in base['cases'] as List<dynamic>) c as Map<String, dynamic>];
  final passkeyCases = [for (final c in passkeys['cases'] as List<dynamic>) c as Map<String, dynamic>];
  final files = {for (final c in baseCases) c['file']};
  for (final c in passkeyCases) {
    if (files.contains(c['file'])) throw StateError('${c['file']} is in both sets');
  }
  return {
    ...base,
    'set': 'base',
    'sets': ['base', 'passkeys'],
    'keepassrpcPasskeys': passkeys['keepassrpc'],
    'passkeyNormalisation': passkeys['passkeyNormalisation'],
    'cases': [
      ...baseCases,
      for (final c in passkeyCases) {...c, 'set': 'passkeys'},
    ],
  };
}

/// A single-quoted Dart string literal.
String _q(String value) {
  final out = StringBuffer("'");
  for (final unit in value.runes) {
    final c = String.fromCharCode(unit);
    switch (c) {
      case r'\':
        out.write(r'\\');
      case "'":
        out.write(r"\'");
      case r'$':
        out.write(r'\$');
      case '\n':
        out.write(r'\n');
      case '\r':
        out.write(r'\r');
      default:
        if (unit < 0x20) {
          out.write('\\u${unit.toRadixString(16).padLeft(4, '0')}');
        } else {
          out.write(c);
        }
    }
  }
  out.write("'");
  return out.toString();
}

String _list(Object? items) => '[${[for (final i in items as List<dynamic>) _q(i as String)].join(', ')}]';

/// The golden file name's directory-less part, `golden/x.json` -> `x.json`.
String _fileOf(Map<String, dynamic> c) => (c['file'] as String).substring('golden/'.length);

/// The kprpc_fixtures.g.dart file: the same content and layout the harness wrote before this script took it over.
String _fixtures(Directory repo, Map<String, dynamic> index) {
  final fixtures = [for (final f in index['fixtures'] as List<dynamic>) f as Map<String, dynamic>];
  final cases = [for (final c in index['cases'] as List<dynamic>) c as Map<String, dynamic>];
  final out = StringBuffer()
    ..writeln('// GENERATED by tool/kprpc_golden/run.sh - do not edit')
    ..writeln('//')
    ..writeln(
      '// Fixture vaults (base64 of the .kdbx bytes, the same files as test/kprpc/fixtures/), the master password and',
    )
    ..writeln(
      '// the golden KeePassRPC JSON responses (exact compact Jayrock output, see test/kprpc/golden/index.json).',
    )
    ..writeln('// Browser tests cannot read files, so the data is compiled in.')
    ..writeln()
    ..writeln('const String kprpcFixturePassword = ${_q(index['password'] as String)};')
    ..writeln()
    ..writeln('/// File name -> base64 of the .kdbx bytes.')
    ..writeln('const Map<String, String> kprpcFixtureVaultsBase64 = {');
  for (final f in fixtures) {
    final name = (f['file'] as String).substring('fixtures/'.length);
    final bytes = File('${repo.path}/test/kprpc/fixtures/$name').readAsBytesSync();
    out
      ..writeln('  ${_q(name)}:')
      ..writeln('      ${_q(base64.encode(bytes))},');
  }
  out
    ..writeln('};')
    ..writeln()
    ..writeln('/// Golden file name (without directory) -> exact KeePassRPC JSON response.')
    ..writeln('const Map<String, String> kprpcGolden = {');
  for (final c in cases) {
    out
      ..writeln('  ${_q(_fileOf(c))}:')
      ..writeln('      ${_q(File('${repo.path}/test/kprpc/${c['file']}').readAsStringSync())},');
    if (c['stateFile'] != null) {
      final stateFile = (c['stateFile'] as String).substring('golden/'.length);
      out
        ..writeln('  ${_q(stateFile)}:')
        ..writeln('      ${_q(File('${repo.path}/test/kprpc/${c['stateFile']}').readAsStringSync())},');
    }
  }
  out.writeln('};');
  return out.toString();
}

String _goldenCases(List<Map<String, dynamic>> cases) {
  final out = StringBuffer()
    ..writeln(
      '// GENERATED from test/kprpc/golden/index.json: one record per golden case, in index order. Do not edit by',
    )
    ..writeln(
      '// hand. tool/kprpc_golden/run.sh produces it (tool/kprpc_golden/generate_cases.dart). Each case\'s response is',
    )
    ..writeln('// the golden file of the same name in kprpcGolden.')
    ..writeln()
    ..writeln('typedef KprpcServiceGoldenCase = ({')
    ..writeln('  String file,')
    ..writeln('  String method,')
    ..writeln('  String params,')
    ..writeln('  List<String> features,')
    ..writeln('  List<String> vaults,')
    ..writeln('});')
    ..writeln()
    ..writeln('const List<KprpcServiceGoldenCase> kprpcServiceGoldenCases = [');
  for (final c in cases) {
    out
      ..writeln('  (')
      ..writeln('    file: ${_q(_fileOf(c))},')
      ..writeln('    method: ${_q(c['method'] as String)},')
      ..writeln('    params: ${_q(c['params'] as String)},')
      ..writeln('    features: ${_list(c['features'])},')
      ..writeln('    vaults: ${_list(c['vaults'])},')
      ..writeln('  ),');
  }
  out
    ..writeln('];')
    ..writeln()
    ..writeln(
      '/// What the harness checked about a result that is random and so not recorded (GeneratePasswordFromProfile).',
    )
    ..writeln('/// `satisfies` names the rules of the request profile the result was checked against: `allowedChars`,')
    ..writeln('/// `requiredCharSets`, `maxConsecutiveRepeats`, `excludeLookAlike`, `noRepeatingCharacters`.')
    ..writeln('typedef KprpcGoldenResultSummary = ({int length, List<String> satisfies});')
    ..writeln()
    ..writeln(
      '/// Golden file name -> summary of its redacted result. The golden file itself holds a fixed placeholder text.',
    )
    ..writeln('const Map<String, KprpcGoldenResultSummary> kprpcGoldenResultSummaries = {');
  for (final c in cases) {
    final summary = c['resultSummary'] as Map<String, dynamic>?;
    if (summary == null) continue;
    out.writeln('  ${_q(_fileOf(c))}: (length: ${summary['length']}, satisfies: ${_list(summary['satisfies'])}),');
  }
  out
    ..writeln('};')
    ..writeln()
    ..writeln(
      '/// Passkey replay cases: golden file name -> the request sent first, on the same service, which must succeed.',
    )
    ..writeln(
      '/// The case itself is then sent with the same requestId and must give the golden error (PASSKEY_REPLAY).',
    )
    ..writeln('const Map<String, ({String method, String params})> kprpcGoldenPriorRequests = {');
  for (final c in cases) {
    final prior = c['prior'] as Map<String, dynamic>?;
    if (prior == null) continue;
    out.writeln(
      '  ${_q(_fileOf(c))}: (method: ${_q(prior['method'] as String)}, params: ${_q(prior['params'] as String)}),',
    );
  }
  out.writeln('};');
  return out.toString();
}

String _writeParams(List<Map<String, dynamic>> cases) {
  final out = StringBuffer()
    ..writeln('// GENERATED from test/kprpc/golden/index.json (the `params` of the AddEntry and UpdateEntry cases) by')
    ..writeln(
      '// tool/kprpc_golden/run.sh (tool/kprpc_golden/generate_cases.dart). Do not edit by hand. The source of truth is',
    )
    ..writeln('// index.json.')
    ..writeln('//')
    ..writeln(
      '// Browser tests cannot read index.json, so the request text is compiled in, as kprpc_fixtures.g.dart does for',
    )
    ..writeln('// the golden responses.')
    ..writeln()
    ..writeln('/// Golden case file name -> the request `params` text (a JSON array) that produced it.')
    ..writeln('const Map<String, String> kprpcGoldenWriteParams = {');
  for (final c in cases) {
    if (c['method'] != 'AddEntry' && c['method'] != 'UpdateEntry') continue;
    final params = c['params'] as String;
    if (params.contains("'''")) throw StateError('params of ${c['file']} contain a triple quote');
    out.writeln("  ${_q(_fileOf(c))}: r'''$params''',");
  }
  out.writeln('};');
  return out.toString();
}

String _findEntriesCases(List<Map<String, dynamic>> cases) {
  final skipped = <String>[];
  final out = StringBuffer()
    ..writeln('// GENERATED from test/kprpc/golden/index.json (every FindEntries case that runs against one vault).')
    ..writeln(
      '// Do not edit by hand. Regenerate it with tool/kprpc_golden/run.sh (tool/kprpc_golden/generate_cases.dart).',
    )
    ..writeln('//')
    ..writeln(
      '// Each case: golden file name (a key of kprpcGolden), the fixture vault name, and the FindEntries params',
    )
    ..writeln(
      '// as the JSON text of the request array: [urls, requireFullUrlMatches, uuid, dbFileName, freeTextSearch, username].',
    )
    ..writeln('// SKIPPED_PLACEHOLDER')
    ..writeln()
    ..writeln('const List<({String file, String vault, String params})> kprpcFindEntriesGoldenCases = [');
  for (final c in cases) {
    if (c['method'] != 'FindEntries') continue;
    final vaults = (c['vaults'] as List<dynamic>).cast<String>();
    if (vaults.length != 1) {
      skipped.add(_fileOf(c));
      continue;
    }
    out
      ..writeln('  (')
      ..writeln('    file: ${_q(_fileOf(c))},')
      ..writeln('    vault: ${_q(vaults.single)},')
      ..writeln('    params: ${_q(c['params'] as String)},')
      ..writeln('  ),');
  }
  out.writeln('];');
  return out.toString().replaceFirst(
    '// SKIPPED_PLACEHOLDER',
    '// Skipped, not in this list: ${skipped.join(', ')} (two databases open in one KeePass).',
  );
}
