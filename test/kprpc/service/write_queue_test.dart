import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/kprpc/jsonrpc/dispatcher.dart';
import 'package:keevault/kprpc/service/write_queue.dart';

// The write queue (plan §9 K1 step 5): one write at a time, waiting while the vault is busy, waiting for an unsaved
// edit of the same entry, the two timeouts, the editor reload, and the locked vault. The signals are a fake, so each
// test sets the state and then emits a change, as the app adapter does.

const _entryA = '0123456789ABCDEF0123456789ABCDEF';
const _entryB = 'FEDCBA9876543210FEDCBA9876543210';

class _FakeSignals implements KprpcWriteSignals {
  final StreamController<void> _changes = StreamController<void>.broadcast();

  @override
  bool isBusy = false;

  @override
  bool isLocked = false;

  @override
  KprpcEditedEntry? editedEntry;

  @override
  Stream<void> get changes => _changes.stream;

  /// Sets the state, then tells the queue that it changed.
  void update({bool? busy, bool? locked, KprpcEditedEntry? edited, bool clearEdit = false}) {
    if (busy != null) isBusy = busy;
    if (locked != null) isLocked = locked;
    if (clearEdit) editedEntry = null;
    if (edited != null) editedEntry = edited;
    _changes.add(null);
  }

  Future<void> close() => _changes.close();
}

/// Records the order in which the changes ran.
class _Recorder {
  final List<String> ran = [];

  Future<String> change(String name, {Duration delay = Duration.zero}) async {
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    ran.add(name);
    return name;
  }
}

void main() {
  late _FakeSignals signals;

  setUp(() {
    signals = _FakeSignals();
  });

  tearDown(() async {
    await signals.close();
  });

  test('writes run one at a time, in the order they were asked for', () async {
    final queue = KprpcWriteQueue(signals);
    final recorder = _Recorder();
    final results = await Future.wait([
      queue.run(entryUuid: null, apply: () => recorder.change('first', delay: const Duration(milliseconds: 30))),
      queue.run(entryUuid: null, apply: () => recorder.change('second')),
      queue.run(entryUuid: null, apply: () => recorder.change('third')),
    ]);
    expect(results, ['first', 'second', 'third']);
    expect(recorder.ran, ['first', 'second', 'third']);
  });

  test('a write waits while the vault is busy, then runs once the vault is idle', () async {
    signals.isBusy = true;
    final queue = KprpcWriteQueue(signals);
    final recorder = _Recorder();

    var done = false;
    final future = queue.run(entryUuid: null, apply: () => recorder.change('after busy')).then((_) => done = true);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(done, isFalse);
    expect(recorder.ran, isEmpty);

    signals.update(busy: false);
    await future;
    expect(recorder.ran, ['after busy']);
  });

  test('a write waits for an unsaved edit of the same entry, then runs when the edit is committed', () async {
    signals.editedEntry = const KprpcEditedEntry(uuid: _entryA, dirty: true);
    final queue = KprpcWriteQueue(signals);
    final recorder = _Recorder();

    final future = queue.run(entryUuid: _entryA, apply: () => recorder.change('after edit'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(recorder.ran, isEmpty);

    signals.update(clearEdit: true);
    expect(await future, 'after edit');
  });

  test('the same wait ends when the edit is cancelled, and the edit becomes clean', () async {
    signals.editedEntry = const KprpcEditedEntry(uuid: _entryA, dirty: true);
    final queue = KprpcWriteQueue(signals);
    final recorder = _Recorder();
    final future = queue.run(entryUuid: _entryA, apply: () => recorder.change('after cancel'));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    signals.update(edited: const KprpcEditedEntry(uuid: _entryA, dirty: false));
    expect(await future, 'after cancel');
  });

  test('an unsaved edit that lasts longer than the edit timeout fails with the message the extension shows', () async {
    signals.editedEntry = const KprpcEditedEntry(uuid: _entryA, dirty: true);
    final queue = KprpcWriteQueue(signals, editTimeout: const Duration(milliseconds: 40));
    final recorder = _Recorder();
    await expectLater(
      queue.run(entryUuid: _entryA, apply: () => recorder.change('never')),
      throwsA(isA<KprpcMethodException>().having((e) => e.message, 'message', kprpcEntryBeingEditedMessage)),
    );
    expect(recorder.ran, isEmpty);
  });

  test('a busy vault that stays busy longer than the busy timeout fails with the busy message', () async {
    signals.isBusy = true;
    final queue = KprpcWriteQueue(signals, busyTimeout: const Duration(milliseconds: 40));
    final recorder = _Recorder();
    await expectLater(
      queue.run(entryUuid: null, apply: () => recorder.change('never')),
      throwsA(isA<KprpcMethodException>().having((e) => e.message, 'message', kprpcVaultBusyMessage)),
    );
    expect(recorder.ran, isEmpty);
  });

  test('a clean open editor of the same entry is reloaded after the change', () async {
    signals.editedEntry = const KprpcEditedEntry(uuid: _entryA, dirty: false);
    final reloaded = <String>[];
    final queue = KprpcWriteQueue(signals, onEntryChanged: reloaded.add);
    final recorder = _Recorder();

    await queue.run(entryUuid: _entryA, apply: () => recorder.change('changed'));
    expect(reloaded, [_entryA]);
  });

  test('no reload when the editor is closed, shows another entry, or the change failed', () async {
    final reloaded = <String>[];
    final queue = KprpcWriteQueue(signals, onEntryChanged: reloaded.add);

    // Closed editor
    await queue.run(entryUuid: _entryA, apply: () async => 'x');
    // Another entry open and clean
    signals.editedEntry = const KprpcEditedEntry(uuid: _entryB, dirty: false);
    await queue.run(entryUuid: _entryA, apply: () async => 'x');
    // The same entry, clean, but the change throws
    signals.editedEntry = const KprpcEditedEntry(uuid: _entryA, dirty: false);
    await expectLater(
      queue.run<String>(entryUuid: _entryA, apply: () async => throw StateError('nope')),
      throwsA(isA<StateError>()),
    );
    expect(reloaded, isEmpty);
  });

  test('an unsaved edit of another entry does not block a write', () async {
    signals.editedEntry = const KprpcEditedEntry(uuid: _entryB, dirty: true);
    final queue = KprpcWriteQueue(signals);
    final recorder = _Recorder();
    expect(await queue.run(entryUuid: _entryA, apply: () => recorder.change('A')), 'A');
  });

  test('a locked vault fails at once with the no database message', () async {
    signals.isLocked = true;
    final queue = KprpcWriteQueue(signals);
    await expectLater(
      queue.run(entryUuid: null, apply: () async => 'never'),
      throwsA(isA<KprpcMethodException>().having((e) => e.message, 'message', kprpcNoDatabaseOpenMessage)),
    );
  });

  test('a vault that is locked while a write waits fails the write with the no database message', () async {
    signals.isBusy = true;
    final queue = KprpcWriteQueue(signals);
    final recorder = _Recorder();
    final future = queue.run(entryUuid: null, apply: () => recorder.change('never'));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    signals.update(locked: true);
    await expectLater(
      future,
      throwsA(isA<KprpcMethodException>().having((e) => e.message, 'message', kprpcNoDatabaseOpenMessage)),
    );
    expect(recorder.ran, isEmpty);
  });

  test('a failed write does not stop the writes behind it', () async {
    final queue = KprpcWriteQueue(signals);
    final recorder = _Recorder();
    final failing = queue.run<String>(entryUuid: null, apply: () async => throw StateError('first failed'));
    final next = queue.run(entryUuid: null, apply: () => recorder.change('second'));
    await expectLater(failing, throwsA(isA<StateError>()));
    expect(await next, 'second');
  });
}
