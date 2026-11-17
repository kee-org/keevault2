import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/kee_clipboard.dart';

class _FakeBackend implements ClipboardBackend {
  String? content;
  int sensitiveWrites = 0;
  bool readFails = false;

  @override
  Future<void> clear() async => content = '';
  @override
  Future<String?> readText() async {
    if (readFails) throw Exception('no focus');
    return content;
  }

  @override
  Future<void> writeText(String text) async => content = text;

  @override
  Future<bool> writeSensitive(String text) async {
    sensitiveWrites++;
    content = text;
    return false;
  }
}

void main() {
  late _FakeBackend backend;
  late PlatformCapabilities original;
  late int Function() originalDelay;

  setUp(() {
    backend = _FakeBackend();
    KeeClipboard.backend = backend;
    original = PlatformCapabilities.current;
    originalDelay = KeeClipboard.clearDelaySeconds;
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isLinux: true);
    KeeClipboard.clearDelaySeconds = () => 60;
  });
  tearDown(() async {
    await KeeClipboard.clearIfOurs();
    PlatformCapabilities.current = original;
    KeeClipboard.clearDelaySeconds = originalDelay;
    KeeClipboard.backend = PlatformClipboardBackend();
  });

  test('a secret is cleared after the delay if the clipboard still holds it', () {
    fakeAsync((async) {
      unawaited(KeeClipboard.set('hunter2', true));
      async.flushMicrotasks();
      expect(backend.content, 'hunter2');
      expect(backend.sensitiveWrites, 1);
      async.elapse(const Duration(seconds: 59));
      expect(backend.content, 'hunter2');
      async.elapse(const Duration(seconds: 2));
      expect(backend.content, '');
    });
  });

  test('something the user copied afterwards is never cleared', () {
    fakeAsync((async) {
      unawaited(KeeClipboard.set('hunter2', true));
      async.flushMicrotasks();
      backend.content = 'a shopping list';
      async.elapse(const Duration(seconds: 61));
      expect(backend.content, 'a shopping list');
    });
  });

  test('a later non-secret copy cancels the pending clear', () {
    fakeAsync((async) {
      unawaited(KeeClipboard.set('hunter2', true));
      async.flushMicrotasks();
      unawaited(KeeClipboard.set('username', false));
      async.flushMicrotasks();
      expect(KeeClipboard.hasPendingClear, isFalse);
      async.elapse(const Duration(seconds: 120));
      expect(backend.content, 'username');
    });
  });

  test('copying a second secret restarts the delay', () {
    fakeAsync((async) {
      unawaited(KeeClipboard.set('first', true));
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 40));
      unawaited(KeeClipboard.set('second', true));
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 40));
      expect(backend.content, 'second');
      async.elapse(const Duration(seconds: 21));
      expect(backend.content, '');
    });
  });

  test('clearIfOurs clears immediately, for lock and quit, and only once', () async {
    await KeeClipboard.set('hunter2', true);
    await KeeClipboard.clearIfOurs();
    expect(backend.content, '');
    backend.content = 'new';
    await KeeClipboard.clearIfOurs();
    expect(backend.content, 'new');
  });

  test('a failure to read the clipboard is not an error', () async {
    await KeeClipboard.set('hunter2', true);
    backend.readFails = true;
    await KeeClipboard.clearIfOurs();
    expect(backend.content, 'hunter2');
  });

  test('iOS never schedules a clear or reads the pasteboard', () async {
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isIOS: true);
    fakeAsync((async) {
      unawaited(KeeClipboard.set('hunter2', true));
      async.flushMicrotasks();
      expect(KeeClipboard.hasPendingClear, isFalse);
      async.elapse(const Duration(minutes: 10));
      expect(backend.content, 'hunter2');
    });
    await KeeClipboard.clearIfOurs();
    expect(backend.content, 'hunter2');
  });

  test('Android clears after the delay on a best effort basis', () {
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isAndroid: true);
    fakeAsync((async) {
      unawaited(KeeClipboard.set('hunter2', true));
      async.flushMicrotasks();
      expect(KeeClipboard.hasPendingClear, isTrue);
      async.elapse(const Duration(seconds: 61));
      expect(backend.content, '');
    });
  });

  test('the default delay is 60 seconds when settings are not initialised', () {
    expect(originalDelay(), 60);
  });

  test('a custom delay is honoured', () {
    KeeClipboard.clearDelaySeconds = () => 20;
    fakeAsync((async) {
      unawaited(KeeClipboard.set('hunter2', true));
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 19));
      expect(backend.content, 'hunter2');
      async.elapse(const Duration(seconds: 2));
      expect(backend.content, '');
    });
  });

  test('the delay is read on each copy so a changed setting applies to the next copy', () {
    var seconds = 20;
    KeeClipboard.clearDelaySeconds = () => seconds;
    fakeAsync((async) {
      unawaited(KeeClipboard.set('first', true));
      async.flushMicrotasks();
      seconds = 300;
      unawaited(KeeClipboard.set('second', true));
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 60));
      expect(backend.content, 'second');
      async.elapse(const Duration(seconds: 241));
      expect(backend.content, '');
    });
  });

  test('a delay of 0 (never) schedules nothing', () {
    KeeClipboard.clearDelaySeconds = () => 0;
    fakeAsync((async) {
      unawaited(KeeClipboard.set('hunter2', true));
      async.flushMicrotasks();
      expect(KeeClipboard.hasPendingClear, isFalse);
      async.elapse(const Duration(hours: 5));
      expect(backend.content, 'hunter2');
    });
  });

  test('with never, locking still clears the secret we copied', () async {
    KeeClipboard.clearDelaySeconds = () => 0;
    await KeeClipboard.set('hunter2', true);
    await KeeClipboard.clearIfOurs();
    expect(backend.content, '');
  });

  test('the return value tells whether the OS notified the user', () async {
    expect(await KeeClipboard.set('x', true), isFalse);
    expect(await KeeClipboard.set('x', false), isFalse);
  });
}
