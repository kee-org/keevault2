// Vault performance benchmark under `flutter test`, on the VM or in Chrome (JS or Wasm). See tool/benchmark/README.md:
// tool/benchmark/run.sh is the usual way in, and its release builds give the numbers that matter, because
// `flutter test` compiles for testing rather than for speed. Not named _test.dart, so plain `flutter test` skips it.
//
//   flutter test test/benchmark/vault_benchmark.dart [--platform chrome [--wasm]] \
//     --dart-define=BENCH_SHAPES=typical,large --dart-define=BENCH_ITERATIONS=5
//
// Defines: BENCH_SHAPES, BENCH_ITERATIONS, BENCH_WARMUP, BENCH_SCENARIOS, BENCH_CHANGES, BENCH_LABEL.
// Results are printed: the runner collects them from the output.
// ignore_for_file: avoid_print
@Timeout(Duration(hours: 3))
library;

import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_test/flutter_test.dart';

import 'src/app_store.dart';
import 'src/report.dart';
import 'src/vault_benchmark.dart';

const _defines = <String, String>{
  'shapes': String.fromEnvironment('BENCH_SHAPES'),
  'iterations': String.fromEnvironment('BENCH_ITERATIONS'),
  'warmup': String.fromEnvironment('BENCH_WARMUP'),
  'scenarios': String.fromEnvironment('BENCH_SCENARIOS'),
  'changes': String.fromEnvironment('BENCH_CHANGES'),
  'label': String.fromEnvironment('BENCH_LABEL'),
};

void main() {
  test('vault benchmark', () async {
    final platform = kIsWeb ? (const bool.fromEnvironment('dart.tool.dart2wasm') ? 'wasm' : 'js') : 'vm';
    final results = await VaultBenchmark(
      config: BenchConfig.fromMap(_defines),
      platform: platform,
      mode: 'test',
      store: await createAppStore(),
      onResult: (r) => print(r.toLine()),
      log: (m) => print('# $m'),
    ).run();
    print(formatTable([for (final r in results) jsonDecode(jsonEncode(r.toJson())) as Map<String, Object?>]));
  });
}
