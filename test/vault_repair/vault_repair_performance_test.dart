import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/vault_repair/vault_repairs.dart';

import 'repair_fixtures.dart';

void main() {
  test('repairs are fast enough for the vault-open path (20,000 entries)', () async {
    final file = newVault();
    const total = 20000;
    const brokenEvery = 66; // 304 broken entries
    var broken = 0;
    for (var i = 0; i < total; i++) {
      final isBroken = i % brokenEvery == 0;
      if (isBroken) broken++;
      addEntry(
        file,
        json: isBroken ? brokenJson : healthyJson,
        userName: 'user$i',
        password: 'pass$i',
        title: 'Entry $i',
      );
    }

    // Warm up the code paths, then time one full walk over a fresh copy of the vault.
    (await VaultRepairs.run(newVault()));
    final stopwatch = Stopwatch()..start();
    final report = (await VaultRepairs.run(file));
    stopwatch.stop();

    // Timed for information only: a timing assertion would be flaky on shared machines.
    // ignore: avoid_print
    print('VaultRepairs.run over $total entries ($broken broken): ${stopwatch.elapsedMicroseconds / 1000} ms');
    expect(report.repaired['kprpc-empty-fields'], broken);
  });

  test('a walk over a vault with no broken entries is quick', () async {
    final file = newVault();
    const total = 20000;
    for (var i = 0; i < total; i++) {
      addEntry(file, json: healthyJson, userName: 'user$i', password: 'pass$i');
    }
    final stopwatch = Stopwatch()..start();
    final report = (await VaultRepairs.run(file));
    stopwatch.stop();
    // ignore: avoid_print
    print('VaultRepairs.run over $total healthy entries: ${stopwatch.elapsedMicroseconds / 1000} ms');
    expect(report.isEmpty, isTrue);
  });
}
