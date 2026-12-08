import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/vault_repair/vault_repairs.dart';
import 'package:keevault/vault_work/vault_work.dart';

import 'repair_fixtures.dart';

/// The repairs run in slices like the other vault work (test/flutter_test_config.dart turns slicing off for the rest).
void main() {
  late Duration originalSlice;
  setUp(() {
    originalSlice = VaultWork.slice;
    VaultWork.slicing = true;
  });
  tearDown(() {
    VaultWork.slice = originalSlice;
    VaultWork.slicing = false;
  });

  test('a large vault with a tiny slice still gets every repair, and yields to the event loop', () async {
    VaultWork.slice = const Duration(microseconds: 1);
    final file = newVault();
    const total = 2000;
    for (var i = 0; i < total; i++) {
      addEntry(file, json: i % 10 == 0 ? brokenJson : healthyJson, userName: 'user$i', password: 'pass$i');
    }

    var yielded = false;
    Timer.run(() => yielded = true);
    final report = await VaultRepairs.run(file);

    expect(report.repaired['kprpc-empty-fields'], total ~/ 10);
    expect(report.failed, isEmpty);
    expect(yielded, isTrue, reason: 'the run lets the event loop run between slices');
    // The repairs are all there: a second run finds nothing to do.
    expect((await VaultRepairs.run(file)).isEmpty, isTrue);
  });

  test('with slicing off the run does not yield', () async {
    VaultWork.slicing = false;
    VaultWork.slice = const Duration(microseconds: 1);
    final file = newVault();
    for (var i = 0; i < 500; i++) {
      addEntry(file, json: brokenJson, userName: 'user$i', password: 'pass$i');
    }
    var yielded = false;
    Timer.run(() => yielded = true);
    final report = await VaultRepairs.run(file);
    expect(report.repaired['kprpc-empty-fields'], 500);
    expect(yielded, isFalse);
  });
}
