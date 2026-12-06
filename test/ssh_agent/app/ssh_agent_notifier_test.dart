import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/ssh_agent/agent/connection_context.dart';
import 'package:keevault/ssh_agent/app/ssh_agent_notifier.dart';
import 'package:keevault/ssh_agent/app/ssh_agent_notifier_text.dart';
import 'package:keevault/ssh_agent/keys/key_type.dart';
import 'package:keevault/ssh_agent/policy/approval.dart';
import 'package:keevault/ssh_agent/ssh_agent_ui_delegate.dart';

/// Records the calls the Linux notifier makes, and lets a test send the server's signals.
class _FakeBus implements SshNotificationsBus {
  final notifications = <({String summary, String body, List<String> actions, bool critical, int expireMs})>[];
  final closed = <int>[];
  final _events = StreamController<SshNotificationEvent>.broadcast();
  bool failNotify = false;
  bool disposed = false;
  int _nextId = 7;

  @override
  Future<int> notify({
    required String summary,
    required String body,
    required List<String> actions,
    required bool critical,
    required int expireMs,
  }) async {
    if (failNotify) throw StateError('no notification server');
    notifications.add((summary: summary, body: body, actions: actions, critical: critical, expireMs: expireMs));
    return _nextId++;
  }

  @override
  Future<void> close(int id) async => closed.add(id);

  @override
  Stream<SshNotificationEvent> get events => _events.stream;

  void send(SshNotificationEvent event) => _events.add(event);

  @override
  Future<void> dispose() async {
    disposed = true;
    await _events.close();
  }
}

SshApprovalRequest _request({Future<void>? abandoned, bool forwarded = false}) => SshApprovalRequest(
  entryUuid: 'A' * 32,
  title: 'Work <key> & more',
  groupPath: 'Servers',
  fingerprint: 'SHA256:keyfp',
  keyType: SshKeyType.ed25519,
  payloadKind: SshApprovalPayloadKind.userAuth,
  user: 'alice',
  forwarded: forwarded,
  hostFingerprint: forwarded ? 'SHA256:hostfp' : null,
  peer: const SshPeerInfo(pid: 4242, exePath: '/usr/bin/ssh', verified: true),
  reasons: const [ApprovalAskReason.askEveryTime],
  canRemember: false,
  abandoned: abandoned ?? Completer<void>().future,
);

SshAgentUseNotice _use({String entryUuid = 'A', String program = '/usr/bin/git', bool forwarded = false}) =>
    SshAgentUseNotice(
      entryUuid: entryUuid * 32,
      title: 'Work key',
      fingerprint: 'SHA256:keyfp',
      payloadKind: SshApprovalPayloadKind.sshSig,
      authorisation: SshAgentUseAuthorisation.prompted,
      forwarded: forwarded,
      peer: SshPeerInfo(pid: 1, exePath: program, verified: true),
      hostFingerprint: forwarded ? 'SHA256:hostfp' : null,
    );

void main() {
  setUp(() async {
    await CurrentStrings.load(const Locale('en'));
  });

  group('FreedesktopSshAgentNotifier', () {
    late _FakeBus bus;
    late FreedesktopSshAgentNotifier notifier;

    setUp(() {
      bus = _FakeBus();
      notifier = FreedesktopSshAgentNotifier(bus);
    });

    tearDown(() => notifier.dispose());

    test('a use notification has no actions, is not critical and names the key and program', () async {
      await notifier.notifyUse(_use(forwarded: true));

      final sent = bus.notifications.single;
      expect(sent.actions, isEmpty);
      expect(sent.critical, isFalse);
      expect(sent.summary, CurrentStrings.current.sshAgentNotifyUseSummary);
      expect(sent.body, contains('Work key'));
      expect(sent.body, contains('git'));
      expect(sent.body, contains('Forwarded via host SHA256:hostfp'));
    });

    test('an approval notification offers approve once and deny, is critical and does not expire', () async {
      final answer = notifier.requestApprovalByNotification(_request());
      await pumpEventQueue();

      final sent = bus.notifications.single;
      expect(sent.actions, [
        'approve',
        CurrentStrings.current.sshAgentNotifyApprove,
        'deny',
        CurrentStrings.current.sshAgentNotifyDeny,
      ]);
      expect(sent.critical, isTrue);
      expect(sent.expireMs, 0);
      expect(sent.body, contains('Key: Work <key> & more'));
      expect(sent.body, contains('SSH login as user alice'));
      expect(sent.body, contains(CurrentStrings.current.sshAgentNotifyRememberNote));
      bus.send(const SshNotificationActionInvoked(7, 'approve'));
      expect(await answer, SshApprovalDecision.allowOnce);
    });

    test('the approve action gives allow once and closes the notification', () async {
      final answer = notifier.requestApprovalByNotification(_request());
      await pumpEventQueue();

      bus.send(const SshNotificationActionInvoked(7, 'approve'));

      expect(await answer, SshApprovalDecision.allowOnce);
      await pumpEventQueue();
      expect(bus.closed, [7]);
    });

    test('the deny action gives deny', () async {
      final answer = notifier.requestApprovalByNotification(_request());
      await pumpEventQueue();

      bus.send(const SshNotificationActionInvoked(7, 'deny'));

      expect(await answer, SshApprovalDecision.deny);
    });

    test('a click on the body (the default action) answers nothing', () async {
      final answer = notifier.requestApprovalByNotification(_request());
      await pumpEventQueue();
      var completed = false;
      unawaited(answer.whenComplete(() => completed = true));

      bus.send(const SshNotificationActionInvoked(7, 'default'));
      await pumpEventQueue();

      expect(completed, isFalse);
      bus.send(const SshNotificationClosed(7));
      expect(await answer, isNull);
    });

    test('a dismissed notification answers null and does not close anything again', () async {
      final answer = notifier.requestApprovalByNotification(_request());
      await pumpEventQueue();

      bus.send(const SshNotificationClosed(7));

      expect(await answer, isNull);
      await pumpEventQueue();
      expect(bus.closed, isEmpty);
    });

    test('when the request is abandoned the notification is closed and the answer is null', () async {
      final abandoned = Completer<void>();
      final answer = notifier.requestApprovalByNotification(_request(abandoned: abandoned.future));
      await pumpEventQueue();

      abandoned.complete();

      expect(await answer, isNull);
      await pumpEventQueue();
      expect(bus.closed, [7]);
    });

    test('an answer that came first is not overridden by abandonment', () async {
      final abandoned = Completer<void>();
      final answer = notifier.requestApprovalByNotification(_request(abandoned: abandoned.future));
      await pumpEventQueue();
      bus.send(const SshNotificationActionInvoked(7, 'deny'));
      expect(await answer, SshApprovalDecision.deny);
      await pumpEventQueue();

      abandoned.complete();
      await pumpEventQueue();

      expect(bus.closed, [7], reason: 'closed once, by the answer, not again by abandonment');
    });

    test('with no notification server the approval answers null and nothing throws', () async {
      bus.failNotify = true;

      expect(await notifier.requestApprovalByNotification(_request()), isNull);
      await notifier.notifyUse(_use());
      expect(bus.notifications, isEmpty);
    });

    test('events for other notifications are ignored', () async {
      final answer = notifier.requestApprovalByNotification(_request());
      await pumpEventQueue();

      bus.send(const SshNotificationActionInvoked(99, 'approve'));
      bus.send(const SshNotificationClosed(99));
      await pumpEventQueue();
      bus.send(const SshNotificationActionInvoked(7, 'deny'));

      expect(await answer, SshApprovalDecision.deny);
    });

    test('dispose answers pending requests null, closes them and releases the bus', () async {
      final answer = notifier.requestApprovalByNotification(_request());
      await pumpEventQueue();

      notifier.dispose();

      expect(await answer, isNull);
      expect(bus.disposed, isTrue);
      expect(bus.closed, [7]);
    });
  });

  group('SshAgentNoopNotifier', () {
    test('answers null and shows nothing', () async {
      const notifier = SshAgentNoopNotifier();
      await notifier.notifyUse(_use());
      expect(await notifier.requestApprovalByNotification(_request()), isNull);
      notifier.dispose();
    });
  });

  group('SshAgentUseRateLimiter', () {
    test('one notification per entry and program in the window, and later ones after it', () {
      fakeAsync((async) {
        final start = DateTime(2026, 1, 1);
        final limiter = SshAgentUseRateLimiter(now: () => start.add(async.elapsed));

        expect(limiter.allow('A', 'git'), isTrue);
        async.elapse(const Duration(seconds: 3));
        expect(limiter.allow('A', 'git'), isFalse);
        async.elapse(const Duration(seconds: 6));
        expect(limiter.allow('A', 'git'), isFalse, reason: '9 s after the first one is still inside the window');
        async.elapse(const Duration(seconds: 1));
        expect(limiter.allow('A', 'git'), isTrue, reason: 'exactly 10 s after the last one allowed');
      });
    });

    test('a different program or a different entry is not limited by the first one', () {
      fakeAsync((async) {
        final start = DateTime(2026, 1, 1);
        final limiter = SshAgentUseRateLimiter(now: () => start.add(async.elapsed));

        expect(limiter.allow('A', 'git'), isTrue);
        expect(limiter.allow('A', 'ssh'), isTrue);
        expect(limiter.allow('B', 'git'), isTrue);
        expect(limiter.allow('A', 'git'), isFalse);
      });
    });
  });

  group('notification text', () {
    test('a program name without a path, and an unknown program', () {
      expect(useNotificationBody(_use(program: '/opt/tools/ssh')), contains('Program: ssh'));
      final unknown = SshAgentUseNotice(
        entryUuid: 'A' * 32,
        title: 'Work key',
        fingerprint: 'SHA256:keyfp',
        payloadKind: SshApprovalPayloadKind.other,
        authorisation: SshAgentUseAuthorisation.unprompted,
        forwarded: false,
      );
      expect(useNotificationBody(unknown), contains(CurrentStrings.current.sshAgentNotifyUnknownProgram));
    });
  });
}
