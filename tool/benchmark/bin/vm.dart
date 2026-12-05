// Vault performance benchmark on the Dart VM, as plain Dart (no Flutter), so that it can be compiled ahead of time like
// the Android, iOS and desktop apps: run.sh does `dart compile exe`. See ../README.md.
//
//   dart run tool/benchmark/bin/vm.dart [shapes=typical,large] [iterations=5] [warmup=1] [scenarios=save,open]
//     [changes=10] [label=name] [mode=jit]
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../../test/benchmark/src/report.dart';
import '../../../test/benchmark/src/vault_benchmark.dart';

Future<void> main(List<String> args) async {
  if (args.contains('--help') || args.contains('-h')) {
    stdout.writeln('Arguments: key=value (shapes, iterations, warmup, scenarios, changes, label, mode). Scenarios:');
    for (final s in scenarios) {
      stdout.writeln('  ${s.name.padRight(12)} ${s.description}');
    }
    return;
  }
  final values = <String, String>{
    for (final arg in args)
      if (arg.contains('=')) arg.substring(0, arg.indexOf('=')).replaceFirst(RegExp('^-+'), ''): arg.substring(arg.indexOf('=') + 1),
  };
  final directory = await Directory.systemTemp.createTemp('keevault-benchmark-');
  try {
    final results = await VaultBenchmark(
      config: BenchConfig.fromMap(values),
      platform: 'vm',
      // `dart compile exe` builds are ahead of time, like the apps; `dart run` is the JIT
      mode: values['mode'] ?? (Platform.script.path.endsWith('.dart') ? 'jit' : 'release'),
      store: _FileStore(directory),
      onResult: (r) => stdout.writeln(r.toLine()),
      log: (m) => stderr.writeln('# $m'),
    ).run();
    stderr.writeln(formatTable([for (final r in results) jsonDecode(jsonEncode(r.toJson())) as Map<String, Object?>]));
  } finally {
    await directory.delete(recursive: true);
  }
}

/// Writes as lib/storage/vault_storage_io.dart does (a temporary file renamed over the destination), which cannot be
/// imported here because the app's logger pulls in Flutter
class _FileStore implements BenchStore {
  _FileStore(this.directory);
  final Directory directory;

  @override
  String get description => 'files (copy of the app\'s)';

  @override
  Future<void> write(String key, Uint8List bytes) async {
    final file = File('${directory.path}/${key.replaceAll('/', '_')}');
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsBytes(bytes, flush: true);
    await temporary.rename(file.path);
  }
}
