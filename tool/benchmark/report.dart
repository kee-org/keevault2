// Prints benchmark results as a Markdown table, optionally compared with a baseline run. See README.md.
//   dart run tool/benchmark/report.dart <results dir or .jsonl files...> [--baseline <dir or .jsonl files>]
import 'dart:convert';
import 'dart:io';

import '../../test/benchmark/src/report.dart';

void main(List<String> args) {
  final current = <String>[];
  final baseline = <String>[];
  var target = current;
  for (final arg in args) {
    if (arg == '--baseline' || arg == '-b') {
      target = baseline;
    } else {
      target.add(arg);
    }
  }
  if (current.isEmpty) {
    stderr.writeln('Usage: dart run tool/benchmark/report.dart <results...> [--baseline <results...>]');
    exitCode = 2;
    return;
  }
  stdout.writeln(formatTable(_load(current), baseline: baseline.isEmpty ? null : _load(baseline)));
}

List<Map<String, Object?>> _load(List<String> paths) {
  final files = <File>[
    for (final p in paths)
      if (FileSystemEntity.isDirectorySync(p))
        ...(Directory(p).listSync().whereType<File>().where((f) => f.path.endsWith('.jsonl')).toList()
          ..sort((a, b) => a.path.compareTo(b.path)))
      else
        File(p),
  ];
  return [
    for (final file in files)
      for (final line in file.readAsLinesSync())
        if (line.trim().isNotEmpty) jsonDecode(line.trim().replaceFirst(RegExp(r'^BENCH '), '')) as Map<String, Object?>,
  ];
}
