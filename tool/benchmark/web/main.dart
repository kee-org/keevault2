// Vault performance benchmark in the browser, as plain Dart (no Flutter) so that it can be compiled exactly as the web
// app's release build is: run.sh compiles it with dart2js and dart2wasm and run_web.js drives it in headless Chromium.
// Arguments come from the page's query string (shapes, iterations, warmup, scenarios, changes, label). Each result is
// logged as a `BENCH {json}` line, then `BENCH_DONE` (or `BENCH_FAILED ...`). See ../README.md.
// ignore_for_file: avoid_print

import 'dart:convert';

import 'package:web/web.dart' as web;

import '../../../test/benchmark/src/indexeddb_store.dart';
import '../../../test/benchmark/src/report.dart';
import '../../../test/benchmark/src/vault_benchmark.dart';

Future<void> main() async {
  final status = web.document.getElementById('status');
  void show(String text) => status?.textContent = text;
  try {
    final query = Uri.parse(web.window.location.href).queryParameters;
    final results = await VaultBenchmark(
      config: BenchConfig.fromMap(query),
      platform: const bool.fromEnvironment('dart.tool.dart2wasm') ? 'wasm' : 'js',
      mode: 'release',
      store: IndexedDbBenchStore(),
      onResult: (r) => print(r.toLine()),
      log: (m) {
        print('# $m');
        show(m);
      },
    ).run();
    final table = formatTable([for (final r in results) jsonDecode(jsonEncode(r.toJson())) as Map<String, Object?>]);
    print(table);
    show(table);
    print('BENCH_DONE');
  } catch (e, st) {
    print('BENCH_FAILED $e\n$st');
    show('Failed: $e');
  }
}
