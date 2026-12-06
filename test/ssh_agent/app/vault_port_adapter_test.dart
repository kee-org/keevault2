import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/cubit/vault_cubit.dart';
import 'package:keevault/ssh_agent/app/ssh_agent_write_queue.dart';
import 'package:keevault/ssh_agent/app/vault_port_adapter.dart';
import 'package:keevault/ssh_agent/service/vault_port.dart';

import '../../kprpc/app/kprpc_app_test_support.dart';

// The agent's vault port over the cubits: the edges it reports, the reads, the UI calls and the writes.

class _RecordingUi implements SshAgentUiActions {
  int unlockRequests = 0;
  int focusRequests = 0;
  final List<String> opened = [];

  @override
  void requestUnlock() => unlockRequests++;

  @override
  void focusApp() => focusRequests++;

  @override
  void openEntry(String uuid) => opened.add(uuid);
}

void main() {
  late AppTestHarness h;
  late _RecordingUi ui;
  VaultCubitSshAgentPort? port;
  final received = <SshAgentVaultSignal>[];
  StreamSubscription<SshAgentVaultSignal>? listening;

  setUp(() async {
    h = await AppTestHarness.create();
    ui = _RecordingUi();
    port = null;
    listening = null;
    received.clear();
  });

  tearDown(() {
    unawaited(listening?.cancel());
    port?.dispose();
    h.dispose();
  });

  VaultCubitSshAgentPort makePort({Duration editTimeout = const Duration(seconds: 60)}) {
    final created = VaultCubitSshAgentPort(vaultCubit: h.vault, entryCubit: h.entry, ui: ui, editTimeout: editTimeout);
    port = created;
    listening = created.signals.listen(received.add);
    return created;
  }

  test('isOpen and openFile follow the vault state', () async {
    final file = h.newFile();
    final p = makePort();
    expect(p.isOpen, isFalse);
    expect(p.openFile, isNull);

    h.load(file);
    await settle();
    expect(p.isOpen, isTrue);
    expect(p.openFile, same(file));

    h.vault.setState(VaultLocalFileCredentialsRequired('locked', false));
    await settle();
    expect(p.isOpen, isFalse);
    expect(p.openFile, isNull);
  });

  test('unlock and lock send opened and closed, and a save sends saved', () async {
    final file = h.newFile();
    makePort();
    await settle();

    h.load(file);
    await settle();
    expect(received, [SshAgentVaultSignal.opened]);

    h.vault.setState(VaultSaving(h.vaultFor(file), true, false));
    h.vault.setState(VaultLoaded(h.vaultFor(file)));
    await settle();
    expect(received, [SshAgentVaultSignal.opened, SshAgentVaultSignal.saved]);

    h.vault.setState(VaultLocalFileCredentialsRequired('locked', false));
    await settle();
    expect(received.last, SshAgentVaultSignal.closed);
  });

  test('a port created over a vault that is already open does not send opened for it', () async {
    h.load(h.newFile());
    await settle();
    makePort();
    await settle();
    expect(received, isEmpty);
  });

  test('the UI calls are passed to the UI actions', () {
    final p = makePort();
    p.requestUnlock();
    p.focusApp();
    p.openEntry('ABCDEF');
    expect(ui.unlockRequests, 1);
    expect(ui.focusRequests, 1);
    expect(ui.opened, ['ABCDEF']);
  });

  test('applyChange runs the change on the open vault and saves it', () async {
    final file = h.newFile();
    makePort();
    h.load(file);
    await settle();

    await port!.applyChange<void>((f) {
      f.body.rootGroup.addEntry(
        KdbxEntry.create(f, f.body.rootGroup)..setString(KdbxKeyCommon.TITLE, PlainValue('Agent')),
      );
    });

    final saved = await h.savedFile();
    expect(saved.body.rootGroup.getAllEntries().length, 2);
    expect(file.isDirty, isFalse);
  });

  test('applyChange with no vault open throws the agent write exception', () async {
    makePort();
    await settle();
    await expectLater(
      port!.applyChange<void>((_) {}),
      throwsA(isA<SshAgentWriteException>().having((e) => e.message, 'message', sshAgentNoVaultOpenMessage)),
    );
  });

  test('a change that throws is not saved and its exception is passed on', () async {
    final file = h.newFile();
    makePort();
    h.load(file);
    await settle();
    await expectLater(port!.applyChange<void>((_) => throw StateError('boom')), throwsStateError);
    expect(file.isDirty, isFalse);
  });

  test('dispose stops the signals', () async {
    final file = h.newFile();
    final p = makePort();
    await settle();
    p.dispose();
    h.load(file);
    await settle();
    expect(received, isEmpty);
  });

  test('the write exception carries a message that names no secret', () {
    const e = SshAgentWriteException(sshAgentVaultBusyMessage);
    expect(e.toString(), contains('busy'));
  });
}
