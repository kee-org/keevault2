import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/device_approval/device_approval_approver.dart';
import 'package:keevault/device_approval/device_approval_crypto.dart';
import 'package:keevault/device_approval/device_approval_payload.dart';
import 'package:keevault/device_approval/device_approval_relay.dart';
import 'package:keevault/device_approval/device_approval_requester.dart';

import 'fake_device_approval_relay.dart';

const _emailHashed = 'email-hashed-1';
const _token = 'access-token-1';

/// Wall clock shared by the relay, the requester and the approver. Tests move it by hand.
class _Clock {
  DateTime now = DateTime.utc(2026, 12, 8, 10);
  DateTime call() => now;
}

DeviceApprovalPayload _payload({String userId = 'user-1'}) => DeviceApprovalPayload(
  userId: userId,
  emailHashed: _emailHashed,
  kdbxBase64Hash: 'kdbx-hash',
  kdbxKdfCacheKey: 'kdf-cache-key',
  kdbxKdfResultBase64: 'kdf-result',
  userPassKey: 'pass-key',
);

/// A code that is certainly not the right one.
String _wrongCode(String code) => code == '000000' ? '000001' : '000000';

/// The failure code of [future], or 'ok' when it completed.
Future<String> _failureOf<T>(Future<T> future) async {
  try {
    await future;
    return 'ok';
  } on DeviceApprovalException catch (e) {
    return e.code;
  }
}

void main() {
  late _Clock clock;
  late FakeDeviceApprovalRelay relay;
  late DeviceApprovalRequester requester;
  late DeviceApprovalApprover approver;
  final sessions = <DeviceApprovalSession>[];

  setUp(() {
    clock = _Clock();
    sessions.clear();
    relay = FakeDeviceApprovalRelay(clock: clock.call, accountByToken: {_token: _emailHashed});
    requester = DeviceApprovalRequester(relay, pollInterval: const Duration(milliseconds: 1), clock: clock.call);
    approver = DeviceApprovalApprover(relay, pollInterval: const Duration(milliseconds: 1), clock: clock.call);
  });

  tearDown(() async {
    // Move past every expiry so that any loop a test left running ends, then cancel what is still open.
    clock.now = clock.now.add(const Duration(minutes: 10));
    for (final session in sessions) {
      await session.cancel();
    }
  });

  Future<DeviceApprovalSession> start({String emailHashed = _emailHashed}) async {
    final session = await requester.start(
      emailHashed: emailHashed,
      expectedUserId: 'user-1',
      deviceDescription: 'Test browser',
    );
    sessions.add(session);
    return session;
  }

  /// The approver lists the request and accepts it.
  Future<ApprovalHandshake> acceptFor(DeviceApprovalSession session) async {
    final pending = await approver.pending(_token);
    final view = pending.singleWhere((v) => v.requestId == session.requestId);
    return approver.accept(accessToken: _token, request: view);
  }

  test('happy path: both screens show the same code, and the requester gets the payload', () async {
    final session = await start();
    final handshake = await acceptFor(session);

    final requesterCode = await session.code;
    final approverCode = await handshake.code;
    expect(approverCode, requesterCode);
    expect(requesterCode, matches(RegExp(r'^\d{6}$')));

    await handshake.confirm(typedCode: formatApprovalCode(requesterCode), payload: _payload());

    final payload = await session.result;
    expect(payload.userId, 'user-1');
    expect(payload.userPassKey, 'pass-key');
    expect(session.isFinished, isTrue);
  });

  test('the approver sees the request without a public key, and the code waits for the accept', () async {
    final session = await start();
    final pending = await approver.pending(_token);
    expect(pending, hasLength(1));
    expect(pending.single.commitment, isNotEmpty);
    expect(pending.single.deviceDescription, 'Test browser');

    var codeReady = false;
    session.code.then((_) => codeReady = true, onError: (Object _) => codeReady = true).ignore();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(codeReady, isFalse);

    final handshake = await acceptFor(session);
    expect(await session.code, await handshake.code);
    await handshake.deny();
  });

  test('grinding: a relay that swaps the revealed requester key fails the commitment check', () async {
    // The relay replaces pubR at reveal time with a key of its choosing. Its only chance to pass the codes is to
    // find a key whose code collides with the requester's, and the commitment stops that: the key it substitutes
    // must hash to the committed value, which a key found by grinding does not.
    final attackerKey = (await (await X25519().newKeyPair()).extractPublicKey()).bytes;
    relay.onReveal = (_) => attackerKey;

    final session = await start();
    final handshake = await acceptFor(session);

    expect(await _failureOf(handshake.code), 'commitment-mismatch');
    expect(relay.stateOf(session.requestId), ApprovalRequestState.denied);
    expect(await _failureOf(session.result), 'denied');
  });

  test(
    'a relay that swaps the approver key towards the requester gives different codes, and the approval fails',
    () async {
      final session = await start();
      final handshake = await acceptFor(session);
      final attackerApproverKey = (await (await X25519().newKeyPair()).extractPublicKey()).bytes;
      relay.onPollApproverKey = (_) => attackerApproverKey;

      final approverCode = await handshake.code;
      final requesterCode = await session.code;
      expect(requesterCode, isNot(approverCode));

      // The user compares the two codes, sees they differ and types the requesting screen's code.
      expect(await _failureOf(handshake.confirm(typedCode: requesterCode, payload: _payload())), 'code-mismatch');
      expect(relay.isSealedFor(session.requestId), isFalse);

      // Even if the approver typed its own code, the sealed payload is under the real key, which the requester
      // refuses because it does not match the key it accepted.
      await handshake.confirm(typedCode: approverCode, payload: _payload());
      expect(await _failureOf(session.result), 'corrupt');
    },
  );

  test('a second accept of the same request is refused with conflict', () async {
    final session = await start();
    final pending = await approver.pending(_token);
    final view = pending.singleWhere((v) => v.requestId == session.requestId);
    await approver.accept(accessToken: _token, request: view);

    expect(await _failureOf(approver.accept(accessToken: _token, request: view)), 'conflict');
  });

  test('three wrong codes deny the request; the next attempt is refused', () async {
    final session = await start();
    final handshake = await acceptFor(session);
    final code = await handshake.code;
    final wrong = _wrongCode(code);

    expect(await _failureOf(handshake.confirm(typedCode: wrong, payload: _payload())), 'code-mismatch');
    expect(await _failureOf(handshake.confirm(typedCode: wrong, payload: _payload())), 'code-mismatch');
    expect(relay.stateOf(session.requestId), ApprovalRequestState.accepted, reason: 'still open after two wrong codes');

    expect(await _failureOf(handshake.confirm(typedCode: wrong, payload: _payload())), 'code-mismatch');
    expect(relay.stateOf(session.requestId), ApprovalRequestState.denied);
    expect(await _failureOf(session.result), 'denied');

    expect(await _failureOf(handshake.confirm(typedCode: code, payload: _payload())), 'denied');
  });

  test('deny before a code is typed: the requester gets denied', () async {
    final session = await start();
    final handshake = await acceptFor(session);
    await handshake.deny();
    expect(await _failureOf(session.result), 'denied');
  });

  test('expiry: the requester gets expired once the clock passes the request lifetime', () async {
    final session = await start();
    clock.now = session.expiresAt.add(const Duration(seconds: 1));

    expect(await _failureOf(session.result), 'expired');
    expect(await _failureOf(session.code), 'expired');
    expect(await approver.pending(_token), isEmpty);
  });

  test('an expired request is not listed to the approver', () async {
    await start();
    clock.now = clock.now.add(const Duration(minutes: 3));
    expect(await approver.pending(_token), isEmpty);
  });

  test('cancel before accept: the requester gets cancelled and the relay saw the cancel', () async {
    final session = await start();
    await session.cancel();

    expect(await _failureOf(session.result), 'cancelled');
    expect(await _failureOf(session.code), 'cancelled');
    expect(relay.cancelledRequestIds, [session.requestId]);
  });

  test('cancel after accept: the approver is told the request was cancelled', () async {
    final session = await start();
    final handshake = await acceptFor(session);
    await session.cancel();

    expect(await _failureOf(handshake.code), 'cancelled');
    expect(await _failureOf(session.result), 'cancelled');
  });

  test('two network errors while polling, then the approval, still succeeds', () async {
    final session = await start();
    relay.failNextPolls(2);
    final handshake = await acceptFor(session);
    final code = await handshake.code;
    await handshake.confirm(typedCode: code, payload: _payload());

    final payload = await session.result;
    expect(payload.userId, 'user-1');
  });

  test('a payload for another user is refused as wrong-user', () async {
    final session = await start();
    final handshake = await acceptFor(session);
    final code = await handshake.code;
    await handshake.confirm(
      typedCode: code,
      payload: _payload(userId: 'user-2'),
    );

    expect(await _failureOf(session.result), 'wrong-user');
  });

  test('a wrong poll secret is not-found at the relay', () async {
    final session = await start();
    final wrongSecret = List<int>.filled(32, 0);
    await expectLater(
      relay.poll(requestId: session.requestId, pollSecret: wrongSecret),
      throwsA(isA<DeviceApprovalException>().having((e) => e.code, 'code', 'not-found')),
    );
    await expectLater(
      relay.reveal(requestId: session.requestId, pollSecret: wrongSecret, requesterPublicKey: List<int>.filled(32, 1)),
      throwsA(isA<DeviceApprovalException>().having((e) => e.code, 'code', 'not-found')),
    );
    await expectLater(
      relay.cancel(requestId: session.requestId, pollSecret: wrongSecret),
      throwsA(isA<DeviceApprovalException>().having((e) => e.code, 'code', 'not-found')),
    );
  });

  test('the approver cannot list or answer another account\'s requests', () async {
    final session = await start(emailHashed: 'email-hashed-other');
    expect(await approver.pending(_token), isEmpty);
    await expectLater(approver.pending('unknown-token'), throwsA(isA<DeviceApprovalException>()));
    await expectLater(
      relay.accept(accessToken: _token, requestId: session.requestId, approverPublicKey: List<int>.filled(32, 1)),
      throwsA(isA<DeviceApprovalException>().having((e) => e.code, 'code', 'not-found')),
    );
  });
}
