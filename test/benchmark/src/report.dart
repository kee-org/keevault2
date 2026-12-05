import 'dart:math';

/// Formats results (as decoded from `BENCH` lines) as a Markdown table. With [baseline], adds the change from the
/// matching result there (same scenario, shape and platform), which is how an experiment is judged.
String formatTable(List<Map<String, Object?>> results, {List<Map<String, Object?>>? baseline}) {
  String keyOf(Map<String, Object?> r) => '${r['platform']}/${r['mode']}|${r['shape']}|${r['scenario']}';
  final before = {for (final r in baseline ?? const <Map<String, Object?>>[]) keyOf(r): r};
  final header = [
    'platform',
    'shape',
    'scenario',
    'median ms',
    'min ms',
    'max ms',
    'longest stall ms',
    'KB',
    if (baseline != null) 'vs baseline',
  ];
  final rows = <List<String>>[];
  for (final r in results) {
    final old = before[keyOf(r)];
    String change() {
      if (old == null) return 'n/a';
      final was = (old['medianMs'] as num).toDouble();
      final now = (r['medianMs'] as num).toDouble();
      if (was == 0) return 'n/a';
      final percent = (now - was) / was * 100;
      return '${percent >= 0 ? '+' : ''}${percent.toStringAsFixed(0)}% (was ${was.toStringAsFixed(1)})';
    }

    rows.add([
      '${r['platform']} ${r['mode']}',
      '${r['shape']}',
      '${r['scenario']}',
      (r['medianMs'] as num).toStringAsFixed(1),
      (r['minMs'] as num).toStringAsFixed(1),
      (r['maxMs'] as num).toStringAsFixed(1),
      '${r['maxStallMs']}',
      ((r['bytes'] as num) / 1024).toStringAsFixed(0),
      if (baseline != null) change(),
    ]);
  }
  final widths = [for (var c = 0; c < header.length; c++) rows.fold(header[c].length, (w, row) => max(w, row[c].length))];
  String line(List<String> cells) => '| ${[for (var c = 0; c < cells.length; c++) cells[c].padRight(widths[c])].join(' | ')} |';
  return [line(header), '|${[for (final w in widths) '-' * (w + 2)].join('|')}|', ...rows.map(line)].join('\n');
}
