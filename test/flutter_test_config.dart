import 'dart:async';

import 'package:keevault/vault_work/vault_work.dart';

/// Run by `flutter test` around every test file in this directory.
///
/// Vault operations work in one piece in tests: in the fake time of widget tests the pauses between slices of work
/// (and the wait for a frame before saving) would only end when a test pumps, and most tests await operations directly.
/// test/vault_work_test.dart checks the slicing itself.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  VaultWork.slicing = false;
  VaultWork.showBusyState = () async {};
  await testMain();
}
