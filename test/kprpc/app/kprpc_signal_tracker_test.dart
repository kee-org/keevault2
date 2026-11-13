import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/kprpc/app/kprpc_signal_tracker.dart';
import 'package:keevault/kprpc/kprpc_features.dart';

import 'kprpc_app_test_support.dart';

// The transitions of the vault state that send KeePassRPC signals (plan section 7.3).

void main() {
  late AppTestHarness harness;
  late VaultLoaded loaded;

  setUpAll(() async {
    harness = await AppTestHarness.create();
    loaded = VaultLoaded(harness.vaultFor(harness.newFile()));
  });

  tearDownAll(() => harness.dispose());

  final locked = VaultLocalFileCredentialsRequired('locked', false);

  /// The signals for a sequence of states, after the tracker has seen [from].
  List<int?> signalsFor(VaultState from, List<VaultState> states) {
    final tracker = KprpcSignalTracker(from);
    return [for (final s in states) tracker.onState(s)];
  }

  test('unlock sends DATABASE_OPEN, lock sends DATABASE_CLOSED', () {
    expect(signalsFor(locked, [loaded]), [kprpcSignalDatabaseOpen]);
    expect(signalsFor(loaded, [locked]), [kprpcSignalDatabaseClosed]);
  });

  test('signing out (the vault goes to its initial state) sends DATABASE_CLOSED', () {
    expect(signalsFor(loaded, [VaultInitial()]), [kprpcSignalDatabaseClosed]);
  });

  test('open, lock and open again send 4, 6, 4', () {
    expect(signalsFor(VaultInitial(), [loaded, locked, loaded]), [
      kprpcSignalDatabaseOpen,
      kprpcSignalDatabaseClosed,
      kprpcSignalDatabaseOpen,
    ]);
  });

  test('a local save sends one DATABASE_SAVED when it finishes', () {
    expect(signalsFor(loaded, [VaultSaving(loaded.vault, true, false), loaded]), [null, kprpcSignalDatabaseSaved]);
  });

  test('a save that uploads and reconciles sends one DATABASE_SAVED, however many states it passes through', () {
    final states = [
      VaultSaving(loaded.vault, true, false),
      VaultSaving(loaded.vault, true, true),
      VaultReconcilingUpload(loaded.vault, true, true),
      VaultLoaded(loaded.vault),
    ];
    expect(signalsFor(loaded, states), [null, null, null, kprpcSignalDatabaseSaved]);
  });

  test('a save that ends in a merge from remote sends one DATABASE_SAVED, not two', () {
    final states = [
      VaultSaving(loaded.vault, true, true),
      VaultReconcilingUpload(loaded.vault, true, true),
      VaultUpdatingLocalFromRemote(loaded.vault),
      VaultLoaded(loaded.vault),
      // A later plain loaded state (for example after a backend status update) is not another save.
      VaultLoaded(loaded.vault),
    ];
    expect(signalsFor(loaded, states), [null, null, null, kprpcSignalDatabaseSaved, null]);
  });

  test('a save that stopped with a background error sends DATABASE_SAVED when the vault is loaded again', () {
    final states = [
      VaultSaving(loaded.vault, true, false),
      VaultBackgroundError(loaded.vault, 'message', false),
      VaultLoaded(loaded.vault),
    ];
    expect(signalsFor(loaded, states), [null, null, kprpcSignalDatabaseSaved]);
  });

  test('a refresh that finds nothing new sends nothing', () {
    expect(signalsFor(loaded, [VaultRefreshing(loaded.vault), loaded]), [null, null]);
  });

  test('a refresh that merges a remote change sends DATABASE_SAVED', () {
    final states = [VaultRefreshing(loaded.vault), VaultUpdatingLocalFromRemote(loaded.vault), loaded];
    expect(signalsFor(loaded, states), [null, null, kprpcSignalDatabaseSaved]);
  });

  test('a merge from autofill sends DATABASE_SAVED', () {
    final states = [VaultUpdatingLocalFromAutofill(loaded.vault), loaded];
    expect(signalsFor(loaded, states), [null, kprpcSignalDatabaseSaved]);
  });

  test('a repeated loaded state sends nothing', () {
    expect(signalsFor(loaded, [loaded, loaded]), [null, null]);
  });

  test('locking while a save is under way sends DATABASE_CLOSED and no DATABASE_SAVED later', () {
    final tracker = KprpcSignalTracker(loaded);
    expect(tracker.onState(VaultSaving(loaded.vault, true, false)), isNull);
    expect(tracker.onState(locked), kprpcSignalDatabaseClosed);
    expect(tracker.onState(loaded), kprpcSignalDatabaseOpen);
    expect(tracker.onState(loaded), isNull);
  });
}
