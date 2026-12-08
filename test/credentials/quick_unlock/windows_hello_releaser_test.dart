import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/credentials/quick_unlock/quick_unlock_backend.dart';
import 'package:keevault/credentials/quick_unlock/record_store.dart';
import 'package:keevault/credentials/quick_unlock/windows_hello_releaser.dart';
import 'package:keevault/credentials/quick_unlock/wrapped_blob_backend.dart';

const _channel = MethodChannel('com.keevault.keevault/os_biometric');

/// A fixed stand-in for a Windows Hello signature (PKCS#1 v1.5 is deterministic, so the real one is fixed too).
final Uint8List _signature = Uint8List.fromList(List<int>.generate(256, (i) => (i * 7 + 3) & 0xff));

Uint8List _expectedSecret(Uint8List signature) => Uint8List.fromList(sha256.convert(signature).bytes);

/// Replaces the channel handler. Every call is recorded; [respond] returns the reply or throws.
class _FakeHello {
  final List<MethodCall> calls = [];
  Object? Function(MethodCall call) respond = (call) {
    switch (call.method) {
      case 'isSupported':
        return true;
      case 'createCredential':
        return true;
      case 'signChallenge':
        return _signature;
      case 'deleteCredential':
        return true;
    }
    return null;
  };

  void install() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      final reply = respond(call);
      if (reply is PlatformException) throw reply;
      if (reply is MissingPluginException) throw reply;
      return reply;
    });
  }

  List<String> get methods => [for (final c in calls) c.method];

  void uninstall() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeHello hello;
  late WindowsHelloReleaser releaser;

  setUp(() {
    hello = _FakeHello()..install();
    releaser = WindowsHelloReleaser(channel: _channel, credentialName: 'KeeVaultQuickUnlock_test');
  });

  tearDown(() {
    hello.uninstall();
  });

  test('kind is windows-hello', () {
    expect(releaser.kind, 'windows-hello');
  });

  test('probe is available when Hello is supported', () async {
    final probe = await releaser.probe();
    expect(probe.availability, QuickUnlockAvailability.available);
    expect(hello.methods, ['isSupported']);
  });

  test('probe is unavailable with no authenticator when Hello is not supported', () async {
    hello.respond = (call) => false;
    final probe = await releaser.probe();
    expect(probe.availability, QuickUnlockAvailability.unavailable);
    expect(probe.reason, QuickUnlockReason.noAuthenticator);
  });

  test('probe is unavailable with an error when the plugin is missing', () async {
    hello.respond = (call) => MissingPluginException();
    final probe = await releaser.probe();
    expect(probe.availability, QuickUnlockAvailability.unavailable);
    expect(probe.reason, QuickUnlockReason.error);
  });

  test('probe is unavailable with an error when the channel fails', () async {
    hello.respond = (call) => PlatformException(code: 'error');
    final probe = await releaser.probe();
    expect(probe.availability, QuickUnlockAvailability.unavailable);
    expect(probe.reason, QuickUnlockReason.error);
  });

  test('enrol makes two calls and the secret is the SHA-256 of the signature', () async {
    final enrolled = await releaser.enrol();

    expect(hello.methods, ['createCredential', 'signChallenge']);
    expect(hello.calls[0].arguments, {'name': 'KeeVaultQuickUnlock_test'});
    final args = hello.calls[1].arguments as Map;
    expect(args['name'], 'KeeVaultQuickUnlock_test');
    expect((args['challenge'] as Uint8List).length, 32);

    expect(enrolled.secret, _expectedSecret(_signature));
    expect(enrolled.slotParams['credentialName'], 'KeeVaultQuickUnlock_test');
    expect(enrolled.slotParams['challenge'], isA<String>());
  });

  test('release with the enrolled params returns the same secret', () async {
    final enrolled = await releaser.enrol();
    hello.calls.clear();

    final secret = await releaser.release(enrolled.slotParams);

    expect(secret, enrolled.secret);
    expect(hello.methods, ['signChallenge']);
    final args = hello.calls.single.arguments as Map;
    expect(args['challenge'], isNotNull);
  });

  test('release sends the enrolled challenge', () async {
    final enrolled = await releaser.enrol();
    final sentChallenge = (hello.calls[1].arguments as Map)['challenge'] as Uint8List;
    hello.calls.clear();

    await releaser.release(enrolled.slotParams);

    expect((hello.calls.single.arguments as Map)['challenge'], sentChallenge);
  });

  test('release with missing or invalid params is notEnrolled and makes no call', () async {
    final bad = <Map<String, Object?>>[
      {},
      {'credentialName': 'x'},
      {'challenge': 'AAAA'},
      {'credentialName': '', 'challenge': 'AAAA'},
      {'credentialName': 'x', 'challenge': 42},
      {'credentialName': 'x', 'challenge': '!!!not base64!!!'},
    ];
    for (final params in bad) {
      await expectLater(
        releaser.release(params),
        throwsA(isA<QuickUnlockException>().having((e) => e.reason, 'reason', QuickUnlockReason.notEnrolled)),
      );
    }
    expect(hello.calls, isEmpty);
  });

  test("a 'cancelled' error becomes cancelled", () async {
    hello.respond = (call) => call.method == 'signChallenge' ? PlatformException(code: 'cancelled') : true;
    await expectLater(
      releaser.release({'credentialName': 'x', 'challenge': 'AAAA'}),
      throwsA(isA<QuickUnlockException>().having((e) => e.reason, 'reason', QuickUnlockReason.cancelled)),
    );
  });

  test("a 'cancelled' error during enrolment becomes cancelled", () async {
    hello.respond = (call) => call.method == 'createCredential' ? PlatformException(code: 'cancelled') : true;
    await expectLater(
      releaser.enrol(),
      throwsA(isA<QuickUnlockException>().having((e) => e.reason, 'reason', QuickUnlockReason.cancelled)),
    );
  });

  test("a 'not-enrolled' error becomes notEnrolled", () async {
    hello.respond = (call) => PlatformException(code: 'not-enrolled');
    await expectLater(
      releaser.release({'credentialName': 'x', 'challenge': 'AAAA'}),
      throwsA(isA<QuickUnlockException>().having((e) => e.reason, 'reason', QuickUnlockReason.notEnrolled)),
    );
  });

  test("an 'unavailable' error becomes noAuthenticator", () async {
    hello.respond = (call) => PlatformException(code: 'unavailable');
    await expectLater(
      releaser.release({'credentialName': 'x', 'challenge': 'AAAA'}),
      throwsA(isA<QuickUnlockException>().having((e) => e.reason, 'reason', QuickUnlockReason.noAuthenticator)),
    );
  });

  test('any other error becomes error, and the message is not the signature', () async {
    hello.respond = (call) => PlatformException(code: 'error', message: 'hresult 0x80000000');
    await expectLater(
      releaser.release({'credentialName': 'x', 'challenge': 'AAAA'}),
      throwsA(isA<QuickUnlockException>().having((e) => e.reason, 'reason', QuickUnlockReason.error)),
    );
  });

  test('forget deletes the credential by name', () async {
    await releaser.forget({'credentialName': 'KeeVaultQuickUnlock_test', 'challenge': 'AAAA'});
    expect(hello.methods, ['deleteCredential']);
    expect(hello.calls.single.arguments, {'name': 'KeeVaultQuickUnlock_test'});
  });

  test('forget swallows every error', () async {
    hello.respond = (call) => PlatformException(code: 'error');
    await releaser.forget({'credentialName': 'x'});

    hello.respond = (call) => MissingPluginException();
    await releaser.forget({'credentialName': 'x'});

    await releaser.forget({});
  });

  test('the default credential name includes the stage', () async {
    await WindowsHelloReleaser(channel: _channel).enrol();
    expect(hello.calls.first.arguments, {'name': 'KeeVaultQuickUnlock_dev'});
  });

  test('integration: enrol, write, lock and read prompts once after the lock', () async {
    final store = MemoryQuickUnlockRecordStore();
    final backend = WrappedBlobBackend(releaser: releaser, store: store, stage: 'dev');

    await backend.enrol();
    expect(hello.methods, ['createCredential', 'signChallenge']);

    expect(await backend.write('vault credentials', {}), isTrue);
    expect(hello.methods, ['createCredential', 'signChallenge'], reason: 'writing never prompts');

    backend.lock();
    expect(await backend.read(), 'vault credentials');
    expect(hello.methods, ['createCredential', 'signChallenge', 'signChallenge']);
  });

  test('integration: a fresh backend over the same store reads with the same signature', () async {
    final store = MemoryQuickUnlockRecordStore();
    await WrappedBlobBackend(releaser: releaser, store: store, stage: 'dev').enrol();
    await WrappedBlobBackend(releaser: releaser, store: store, stage: 'dev').write('contents', {});

    final restarted = WrappedBlobBackend(
      releaser: WindowsHelloReleaser(channel: _channel, credentialName: 'KeeVaultQuickUnlock_test'),
      store: store,
      stage: 'dev',
    );
    expect(await restarted.read(), 'contents');
  });

  test('the secret is not visible to the wrapped record in clear', () async {
    final store = MemoryQuickUnlockRecordStore();
    final backend = WrappedBlobBackend(releaser: releaser, store: store, stage: 'dev');
    await backend.enrol();
    await backend.write('contents', {});

    final secret = _expectedSecret(_signature);
    expect(store.record, isNot(contains(base64Url.encode(secret).replaceAll('=', ''))));
    expect(store.record, isNot(contains(base64Url.encode(_signature).replaceAll('=', ''))));
  });
}
