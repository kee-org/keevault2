import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/ssh_agent/app/ssh_agent_write_queue.dart';
import 'package:keevault/ssh_agent/service/vault_port.dart';

// The write queue: one write at a time, waiting for a busy vault, and for an unsaved edit of the same entry.

class _Signals implements SshAgentWriteSignals {
  bool busy = false;
  bool locked = false;
  SshAgentEditedEntry? edited;
  final StreamController<void> _changes = StreamController<void>.broadcast(sync: true);

  @override
  bool get isBusy => busy;

  @override
  bool get isLocked => locked;

  @override
  SshAgentEditedEntry? get editedEntry => edited;

  @override
  Stream<void> get changes => _changes.stream;

  void changed() => _changes.add(null);
}

void main() {
  late _Signals signals;

  setUp(() => signals = _Signals());

  test('writes run one after another, in the order they were asked for', () async {
    final queue = SshAgentWriteQueue(signals);
    final order = <String>[];
    final first = queue.run<void>(
      entryUuid: null,
      apply: () async {
        await Future<void>.delayed(const Duration(milliseconds: 5));
        order.add('first');
      },
    );
    final second = queue.run<void>(entryUuid: null, apply: () async => order.add('second'));
    await Future.wait([first, second]);
    expect(order, ['first', 'second']);
  });

  test('a busy vault is waited for, and the write runs when it is idle', () async {
    signals.busy = true;
    final queue = SshAgentWriteQueue(signals, busyTimeout: const Duration(seconds: 5));
    var ran = false;
    final write = queue.run<void>(entryUuid: null, apply: () async => ran = true);
    await Future<void>.delayed(const Duration(milliseconds: 5));
    expect(ran, isFalse);
    signals.busy = false;
    signals.changed();
    await write;
    expect(ran, isTrue);
  });

  test('a vault that stays busy past the timeout refuses the write with the agent exception', () async {
    signals.busy = true;
    final queue = SshAgentWriteQueue(signals, busyTimeout: const Duration(milliseconds: 10));
    await expectLater(
      queue.run<void>(entryUuid: null, apply: () async {}),
      throwsA(isA<SshAgentWriteException>().having((e) => e.message, 'message', sshAgentVaultBusyMessage)),
    );
  });

  test('no vault open refuses the write', () async {
    signals.locked = true;
    final queue = SshAgentWriteQueue(signals);
    await expectLater(
      queue.run<void>(entryUuid: null, apply: () async {}),
      throwsA(isA<SshAgentWriteException>().having((e) => e.message, 'message', sshAgentNoVaultOpenMessage)),
    );
  });

  test('an unsaved edit of the same entry blocks the write until it ends, or refuses it at the timeout', () async {
    signals.edited = const SshAgentEditedEntry(uuid: 'ABC', dirty: true);
    final queue = SshAgentWriteQueue(signals, editTimeout: const Duration(milliseconds: 10));
    await expectLater(
      queue.run<void>(entryUuid: 'ABC', apply: () async {}),
      throwsA(isA<SshAgentWriteException>().having((e) => e.message, 'message', sshAgentEntryBeingEditedMessage)),
    );
  });

  test('a clean open edit of the entry is reloaded after the write', () async {
    signals.edited = const SshAgentEditedEntry(uuid: 'ABC', dirty: false);
    final reloaded = <String>[];
    final queue = SshAgentWriteQueue(signals, onEntryChanged: reloaded.add);
    await queue.run<void>(entryUuid: 'ABC', apply: () async {});
    expect(reloaded, ['ABC']);
  });
}
