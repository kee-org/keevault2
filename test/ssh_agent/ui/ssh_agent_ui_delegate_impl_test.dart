// The delegate's approval race (dialog against notification) and the use notifications (setting and rate limit).
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/desktop/window_controller.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/ssh_agent/agent/connection_context.dart';
import 'package:keevault/ssh_agent/app/ssh_agent_notifier.dart';
import 'package:keevault/ssh_agent/keys/key_type.dart';
import 'package:keevault/ssh_agent/policy/approval.dart';
import 'package:keevault/ssh_agent/ssh_agent_ui_delegate.dart';
import 'package:keevault/widgets/ssh_agent/approval_dialog.dart';
import 'package:keevault/widgets/ssh_agent/ssh_agent_ui_delegate_impl.dart';
import 'package:material_ui/material_ui.dart';

/// A notifier whose approval answer the test controls. Use notices are recorded.
class _FakeNotifier implements SshAgentNotifier {
  final approvals = <SshApprovalRequest>[];
  final uses = <SshAgentUseNotice>[];
  Completer<SshApprovalDecision?> answer = Completer<SshApprovalDecision?>();

  @override
  Future<void> notifyUse(SshAgentUseNotice notice) async => uses.add(notice);

  @override
  Future<SshApprovalDecision?> requestApprovalByNotification(SshApprovalRequest request) {
    approvals.add(request);
    return answer.future;
  }

  @override
  void dispose() {}
}

/// A window with a fixed focus state. Only focus and isFocused are used.
class _Window implements DesktopWindow {
  _Window({required this.focused});

  final bool focused;

  @override
  Future<bool> isFocused() async => focused;

  @override
  Future<void> focus() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

SshApprovalRequest _request({Future<void>? abandoned}) => SshApprovalRequest(
  entryUuid: 'A' * 32,
  title: 'Work key',
  groupPath: 'Servers',
  fingerprint: 'SHA256:keyfp',
  keyType: SshKeyType.ed25519,
  payloadKind: SshApprovalPayloadKind.userAuth,
  user: 'alice',
  forwarded: false,
  peer: const SshPeerInfo(pid: 4242, exePath: '/usr/bin/ssh', verified: true),
  reasons: const [ApprovalAskReason.askEveryTime],
  canRemember: true,
  abandoned: abandoned ?? Completer<void>().future,
);

SshAgentUseNotice _use(String program) => SshAgentUseNotice(
  entryUuid: 'A' * 32,
  title: 'Work key',
  fingerprint: 'SHA256:keyfp',
  payloadKind: SshApprovalPayloadKind.sshSig,
  authorisation: SshAgentUseAuthorisation.prompted,
  forwarded: false,
  peer: SshPeerInfo(pid: 1, exePath: program, startTime: 100, verified: true),
);

void main() {
  late GlobalKey<NavigatorState> navigatorKey;

  setUp(() async {
    await CurrentStrings.load(const Locale('en'));
    navigatorKey = GlobalKey<NavigatorState>();
  });

  /// Pumps the app shell with a navigator, so the delegate has a screen to show the dialog on.
  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: S.supportedLocales,
        home: const Scaffold(body: SizedBox.shrink()),
      ),
    );
    await tester.pumpAndSettle();
  }

  SshAgentUiDelegateImpl delegateWith(
    _FakeNotifier notifier, {
    DesktopWindow? window,
    bool alwaysNotify = true,
    bool Function()? notifyUseEnabled,
    SshAgentUseRateLimiter? rateLimiter,
  }) => SshAgentUiDelegateImpl(
    navigatorKey: navigatorKey,
    window: window,
    notifier: notifier,
    alwaysNotifyApprovals: alwaysNotify,
    notifyUseEnabled: notifyUseEnabled ?? () => true,
    rateLimiter: rateLimiter,
  );

  group('approval race', () {
    testWidgets('the dialog answers first: the dialog allows, and the notification is left to be closed', (
      tester,
    ) async {
      await pumpApp(tester);
      final notifier = _FakeNotifier();
      final request = _request();
      final answer = delegateWith(notifier).requestApproval(request);
      await tester.pumpAndSettle();

      expect(find.byType(ApprovalDialog), findsOneWidget);
      expect(notifier.approvals, [request], reason: 'the notification is raised alongside the dialog');
      await tester.tap(find.text(S.of(tester.element(find.byType(Scaffold))).sshAgentApprovalAllowOnce));
      await tester.pumpAndSettle();

      expect(await answer, SshApprovalDecision.allowOnce);
      expect(find.byType(ApprovalDialog), findsNothing);
    });

    testWidgets('the notification allows first: the dialog closes with that decision', (tester) async {
      await pumpApp(tester);
      final notifier = _FakeNotifier();
      final answer = delegateWith(notifier).requestApproval(_request());
      await tester.pumpAndSettle();
      expect(find.byType(ApprovalDialog), findsOneWidget);

      notifier.answer.complete(SshApprovalDecision.allowOnce);
      await tester.pumpAndSettle();

      expect(await answer, SshApprovalDecision.allowOnce);
      expect(find.byType(ApprovalDialog), findsNothing);
    });

    testWidgets('the notification denies first: the dialog closes and the request is denied', (tester) async {
      await pumpApp(tester);
      final notifier = _FakeNotifier();
      final answer = delegateWith(notifier).requestApproval(_request());
      await tester.pumpAndSettle();

      notifier.answer.complete(SshApprovalDecision.deny);
      await tester.pumpAndSettle();

      expect(await answer, SshApprovalDecision.deny);
      expect(find.byType(ApprovalDialog), findsNothing);
    });

    testWidgets('a notification cannot offer remember: an answer of remember counts as allow once', (tester) async {
      await pumpApp(tester);
      final notifier = _FakeNotifier();
      final answer = delegateWith(notifier).requestApproval(_request());
      await tester.pumpAndSettle();

      notifier.answer.complete(SshApprovalDecision.allowAndRemember);
      await tester.pumpAndSettle();

      expect(await answer, SshApprovalDecision.allowOnce);
    });

    testWidgets('a notification that gives no answer leaves the dialog to answer', (tester) async {
      await pumpApp(tester);
      final notifier = _FakeNotifier();
      final answer = delegateWith(notifier).requestApproval(_request());
      await tester.pumpAndSettle();

      notifier.answer.complete(null);
      await tester.pumpAndSettle();
      expect(find.byType(ApprovalDialog), findsOneWidget, reason: 'the dialog is still open');

      await tester.tap(find.text(S.of(tester.element(find.byType(Scaffold))).sshAgentApprovalDeny));
      await tester.pumpAndSettle();
      expect(await answer, SshApprovalDecision.deny);
    });

    testWidgets('a focused window does not raise a notification where focus is kept', (tester) async {
      await pumpApp(tester);
      final notifier = _FakeNotifier();
      final answer = delegateWith(
        notifier,
        window: _Window(focused: true),
        alwaysNotify: false,
      ).requestApproval(_request());
      await tester.pumpAndSettle();

      expect(find.byType(ApprovalDialog), findsOneWidget);
      expect(notifier.approvals, isEmpty);
      await tester.tap(find.text(S.of(tester.element(find.byType(Scaffold))).sshAgentApprovalDeny));
      await tester.pumpAndSettle();
      expect(await answer, SshApprovalDecision.deny);
    });

    testWidgets('an unfocused window raises a notification', (tester) async {
      await pumpApp(tester);
      final notifier = _FakeNotifier();
      final answer = delegateWith(
        notifier,
        window: _Window(focused: false),
        alwaysNotify: false,
      ).requestApproval(_request());
      await tester.pumpAndSettle();

      expect(notifier.approvals, hasLength(1));
      notifier.answer.complete(SshApprovalDecision.deny);
      await tester.pumpAndSettle();
      expect(await answer, SshApprovalDecision.deny);
    });

    testWidgets('without a screen the notification alone answers, and none means deny', (tester) async {
      final notifier = _FakeNotifier();
      final answer = delegateWith(notifier).requestApproval(_request());
      notifier.answer.complete(SshApprovalDecision.allowOnce);

      expect(await answer, SshApprovalDecision.allowOnce);
    });
  });

  group('use notifications', () {
    test('a use is shown when the setting is on', () async {
      final notifier = _FakeNotifier();
      delegateWith(notifier).notifyUse(_use('/usr/bin/git'));
      await Future<void>.delayed(Duration.zero);

      expect(notifier.uses, hasLength(1));
    });

    test('no use is shown when the setting is off', () async {
      final notifier = _FakeNotifier();
      delegateWith(notifier, notifyUseEnabled: () => false).notifyUse(_use('/usr/bin/git'));
      await Future<void>.delayed(Duration.zero);

      expect(notifier.uses, isEmpty);
    });

    test(
      'the same key and program are notified once inside the rate limit, another program is not held back',
      () async {
        final notifier = _FakeNotifier();
        final delegate = delegateWith(notifier, rateLimiter: SshAgentUseRateLimiter());
        delegate.notifyUse(_use('/usr/bin/git'));
        delegate.notifyUse(_use('/usr/bin/git'));
        delegate.notifyUse(_use('/usr/bin/ssh'));
        await Future<void>.delayed(Duration.zero);

        expect(notifier.uses.map((u) => u.peer?.exePath), ['/usr/bin/git', '/usr/bin/ssh']);
      },
    );
  });
}
