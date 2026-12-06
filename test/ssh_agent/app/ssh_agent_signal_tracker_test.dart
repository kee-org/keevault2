import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/ssh_agent/app/ssh_agent_signal_tracker.dart';
import 'package:keevault/ssh_agent/service/vault_port.dart';

import '../../kprpc/app/kprpc_app_test_support.dart';

// The transitions of the vault state that send agent signals: the same edges as the KeePassRPC tracker's tests.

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
  List<SshAgentVaultSignal?> signalsFor(VaultState from, List<VaultState> states) {
    final tracker = SshAgentSignalTracker(from);
    return [for (final s in states) tracker.onState(s)];
  }

  test('unlock sends opened, lock sends closed', () {
    expect(signalsFor(locked, [loaded]), [SshAgentVaultSignal.opened]);
    expect(signalsFor(loaded, [locked]), [SshAgentVaultSignal.closed]);
  });

  test('signing out (the vault goes to its initial state) sends closed', () {
    expect(signalsFor(loaded, [VaultInitial()]), [SshAgentVaultSignal.closed]);
  });

  test('open, lock and open again send opened, closed, opened', () {
    expect(signalsFor(VaultInitial(), [loaded, locked, loaded]), [
      SshAgentVaultSignal.opened,
      SshAgentVaultSignal.closed,
      SshAgentVaultSignal.opened,
    ]);
  });

  test('a local save sends one saved when it finishes', () {
    expect(signalsFor(loaded, [VaultSaving(loaded.vault, true, false), loaded]), [null, SshAgentVaultSignal.saved]);
  });

  test('a save that uploads and reconciles sends one saved, however many states it passes through', () {
    final states = [
      VaultSaving(loaded.vault, true, false),
      VaultSaving(loaded.vault, true, true),
      VaultReconcilingUpload(loaded.vault, true, true),
      VaultLoaded(loaded.vault),
    ];
    expect(signalsFor(loaded, states), [null, null, null, SshAgentVaultSignal.saved]);
  });

  test('a save that ends in a merge from remote sends one saved, not two', () {
    final states = [
      VaultSaving(loaded.vault, true, true),
      VaultReconcilingUpload(loaded.vault, true, true),
      VaultUpdatingLocalFromRemote(loaded.vault),
      VaultLoaded(loaded.vault),
      VaultLoaded(loaded.vault),
    ];
    expect(signalsFor(loaded, states), [null, null, null, SshAgentVaultSignal.saved, null]);
  });

  test('a save that stopped with a background error sends saved when the vault is loaded again', () {
    final states = [
      VaultSaving(loaded.vault, true, false),
      VaultBackgroundError(loaded.vault, 'message', false),
      VaultLoaded(loaded.vault),
    ];
    expect(signalsFor(loaded, states), [null, null, SshAgentVaultSignal.saved]);
  });

  test('a refresh that finds nothing new sends nothing', () {
    expect(signalsFor(loaded, [VaultRefreshing(loaded.vault), loaded]), [null, null]);
  });

  test('a refresh that merges a remote change sends saved', () {
    final states = [VaultRefreshing(loaded.vault), VaultUpdatingLocalFromRemote(loaded.vault), loaded];
    expect(signalsFor(loaded, states), [null, null, SshAgentVaultSignal.saved]);
  });

  test('a merge from autofill sends saved', () {
    expect(signalsFor(loaded, [VaultUpdatingLocalFromAutofill(loaded.vault), loaded]), [
      null,
      SshAgentVaultSignal.saved,
    ]);
  });

  test('a repeated loaded state sends nothing', () {
    expect(signalsFor(loaded, [loaded, loaded]), [null, null]);
  });

  test('locking while a save is under way sends closed and no saved later', () {
    final tracker = SshAgentSignalTracker(loaded);
    expect(tracker.onState(VaultSaving(loaded.vault, true, false)), isNull);
    expect(tracker.onState(locked), SshAgentVaultSignal.closed);
    expect(tracker.onState(loaded), SshAgentVaultSignal.opened);
    expect(tracker.onState(loaded), isNull);
  });
}
