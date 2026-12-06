import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/current_strings.dart';
import 'package:keevault/generated/l10n.dart';
import 'package:keevault/ssh_agent/agent/connection_context.dart';
import 'package:keevault/ssh_agent/keys/key_type.dart';
import 'package:keevault/ssh_agent/policy/approval.dart';
import 'package:keevault/ssh_agent/ssh_agent_ui_delegate.dart';
import 'package:keevault/widgets/ssh_agent/approval_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// Shows an [ApprovalDialog] for [request] from a button, and records what it answers.
class _Host {
  _Host(this.request);

  final SshApprovalRequest request;
  final List<SshApprovalDecision> answers = [];
}

SshApprovalRequest _request({
  SshApprovalPayloadKind payloadKind = SshApprovalPayloadKind.userAuth,
  String? user = 'alice',
  String? namespace,
  bool forwarded = false,
  String? hostFingerprint = 'SHA256:hostfp',
  SshPeerInfo? peer,
  bool canRemember = true,
  Future<void>? abandoned,
}) => SshApprovalRequest(
  entryUuid: 'A' * 32,
  title: 'Work key',
  groupPath: 'Servers/Prod',
  fingerprint: 'SHA256:keyfp',
  keyType: SshKeyType.ed25519,
  payloadKind: payloadKind,
  user: user,
  namespace: namespace,
  forwarded: forwarded,
  hostFingerprint: hostFingerprint,
  peer: peer ?? const SshPeerInfo(pid: 4242, exePath: '/usr/bin/ssh', verified: true),
  reasons: const [ApprovalAskReason.askEveryTime],
  canRemember: canRemember,
  abandoned: abandoned ?? Completer<void>().future,
);

void main() {
  setUp(() async {
    await CurrentStrings.load(const Locale('en'));
  });

  /// Pumps a button that opens the dialog. The answers are in the returned host.
  Future<_Host> pumpDialog(WidgetTester tester, SshApprovalRequest request) async {
    final host = _Host(request);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: S.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                barrierDismissible: false,
                builder: (_) => ApprovalDialog(request: request, onAnswer: host.answers.add),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return host;
  }

  group('the content of the prompt', () {
    testWidgets('a login shows the entry, group, key, program, pid, user and the host key', (tester) async {
      await pumpDialog(tester, _request());
      expect(find.text('Use an SSH key?'), findsOneWidget);
      expect(find.text('Entry: Work key'), findsOneWidget);
      expect(find.text('Group: Servers/Prod'), findsOneWidget);
      expect(find.text('Key: ssh-ed25519, fingerprint SHA256:keyfp'), findsOneWidget);
      expect(find.text('Program: /usr/bin/ssh (process 4242)'), findsOneWidget);
      expect(find.text('SSH login as user alice.'), findsOneWidget);
      expect(find.text('To host SHA256:hostfp.'), findsOneWidget);
      expect(find.textContaining('Unverified'), findsNothing);
      expect(find.textContaining('Forwarded'), findsNothing);
    });

    testWidgets('an unknown program says so and is marked unverified', (tester) async {
      await pumpDialog(tester, _request(peer: SshPeerInfo.unknown));
      expect(find.text('Unknown program. Kee Vault cannot tell which program is asking.'), findsOneWidget);
      expect(find.textContaining('Program:'), findsNothing);
      expect(find.textContaining('Unverified: the system did not confirm'), findsOneWidget);
    });

    testWidgets('a program that is known but not verified is marked unverified, and its parents are listed', (
      tester,
    ) async {
      await pumpDialog(
        tester,
        _request(
          peer: const SshPeerInfo(
            exePath: '/opt/tool',
            verified: false,
            parentChain: ['/usr/bin/bash', '/usr/bin/sshd'],
          ),
        ),
      );
      expect(find.text('Program: /opt/tool'), findsOneWidget);
      expect(find.textContaining('Unverified: the system did not confirm'), findsOneWidget);
      expect(find.text('Started by: /usr/bin/bash, /usr/bin/sshd'), findsOneWidget);
    });

    testWidgets('a signature names the namespace and calls out git', (tester) async {
      await pumpDialog(
        tester,
        _request(payloadKind: SshApprovalPayloadKind.sshSig, user: null, namespace: 'git', hostFingerprint: null),
      );
      expect(find.text('Sign data in namespace git.'), findsOneWidget);
      expect(find.text('Namespace git: a Git commit, tag or other object is being signed.'), findsOneWidget);
      expect(find.textContaining('SSH login'), findsNothing);
    });

    testWidgets('a file signature calls out file', (tester) async {
      await pumpDialog(
        tester,
        _request(payloadKind: SshApprovalPayloadKind.sshSig, user: null, namespace: 'file', hostFingerprint: null),
      );
      expect(find.text('Sign data in namespace file.'), findsOneWidget);
      expect(find.text('Namespace file: ssh-keygen is signing a file.'), findsOneWidget);
    });

    testWidgets('another namespace gets no note', (tester) async {
      await pumpDialog(
        tester,
        _request(payloadKind: SshApprovalPayloadKind.sshSig, user: null, namespace: 'example', hostFingerprint: null),
      );
      expect(find.text('Sign data in namespace example.'), findsOneWidget);
      expect(find.textContaining('Namespace git'), findsNothing);
      expect(find.textContaining('Namespace file'), findsNothing);
    });

    testWidgets('a forwarded request names the host in a warning', (tester) async {
      await pumpDialog(tester, _request(forwarded: true));
      expect(find.text('Forwarded via host SHA256:hostfp. Only allow this if you trust that host.'), findsOneWidget);
      // The host key is not repeated as a binding while forwarded
      expect(find.text('To host SHA256:hostfp.'), findsNothing);
    });

    testWidgets('a forwarded request with no known host still warns', (tester) async {
      await pumpDialog(tester, _request(forwarded: true, hostFingerprint: null));
      expect(find.text('Forwarded through another host. Only allow this if you trust that host.'), findsOneWidget);
    });

    testWidgets('any other payload gets a strong warning', (tester) async {
      await pumpDialog(tester, _request(payloadKind: SshApprovalPayloadKind.other, user: null, hostFingerprint: null));
      expect(
        find.text(
          'This is neither a login nor a signature the agent recognises. Only allow it if you know what it is for.',
        ),
        findsOneWidget,
      );
    });
  });

  group('the buttons', () {
    testWidgets('Deny is answered with deny', (tester) async {
      final host = await pumpDialog(tester, _request());
      await tester.tap(find.text('Deny'));
      await tester.pumpAndSettle();
      expect(host.answers, [SshApprovalDecision.deny]);
      expect(find.text('Use an SSH key?'), findsNothing);
    });

    testWidgets('Allow once is answered with allowOnce', (tester) async {
      final host = await pumpDialog(tester, _request());
      await tester.tap(find.text('Allow once'));
      await tester.pumpAndSettle();
      expect(host.answers, [SshApprovalDecision.allowOnce]);
    });

    testWidgets('Allow until the vault locks is answered with allowAndRemember', (tester) async {
      final host = await pumpDialog(tester, _request());
      await tester.tap(find.text('Allow until the vault locks'));
      await tester.pumpAndSettle();
      expect(host.answers, [SshApprovalDecision.allowAndRemember]);
    });

    testWidgets('the remember button is hidden when the request cannot be remembered', (tester) async {
      await pumpDialog(tester, _request(canRemember: false));
      expect(find.text('Allow until the vault locks'), findsNothing);
      expect(find.text('Allow once'), findsOneWidget);
      expect(find.text('Deny'), findsOneWidget);
    });

    testWidgets('Escape denies', (tester) async {
      final host = await pumpDialog(tester, _request());
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(host.answers, [SshApprovalDecision.deny]);
      expect(find.text('Use an SSH key?'), findsNothing);
    });

    testWidgets('the back button denies', (tester) async {
      final host = await pumpDialog(tester, _request());
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(host.answers, [SshApprovalDecision.deny]);
      expect(find.text('Use an SSH key?'), findsNothing);
    });

    testWidgets('Enter on the focused button denies, because Deny has the focus', (tester) async {
      final host = await pumpDialog(tester, _request());
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(host.answers, [SshApprovalDecision.deny]);
    });

    testWidgets('an answer is given once even when two things close the dialog', (tester) async {
      final host = await pumpDialog(tester, _request());
      await tester.tap(find.text('Allow once'));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(host.answers, [SshApprovalDecision.allowOnce]);
    });
  });

  testWidgets('the dialog closes with deny when the request is abandoned', (tester) async {
    final abandoned = Completer<void>();
    final request = _request(abandoned: abandoned.future);
    final host = await pumpDialog(tester, request);
    expect(find.text('Use an SSH key?'), findsOneWidget);

    abandoned.complete();
    await tester.pumpAndSettle();
    expect(find.text('Use an SSH key?'), findsNothing);
    expect(host.answers, [SshApprovalDecision.deny]);
  });

  testWidgets('a dialog that is closed by something else still answers deny', (tester) async {
    final answers = <SshApprovalDecision>[];
    final request = _request();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [S.delegate, ...GlobalMaterialLocalizations.delegates],
        supportedLocales: S.supportedLocales,
        home: ApprovalDialog(request: request, onAnswer: answers.add),
      ),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(answers, [SshApprovalDecision.deny]);
  });
}
