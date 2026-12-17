import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/config/platform_capabilities.dart';
import 'package:keevault/kee_clipboard.dart';

class _FakeBackend implements ClipboardBackend {
  String? content;
  int sensitiveWrites = 0;
  bool readFails = false;

  /// Whether the fake behaves like iOS: the OS expires sensitive copies and clears only if unchanged.
  bool nativeExpiry = false;
  Duration? lastExpireAfter;
  int readCount = 0;

  // Every write (including our own clear) changes the count, as the pasteboard's changeCount does.
  int changeCount = 0;
  int? _sensitiveChangeCount;

  @override
  bool get expiresNatively => nativeExpiry;

  @override
  Future<void> clear() async {
    content = '';
    changeCount++;
  }

  @override
  Future<bool?> clearIfUnchanged() async {
    if (!nativeExpiry) return null;
    if (_sensitiveChangeCount == null || changeCount != _sensitiveChangeCount) return false;
    content = '';
    changeCount++;
    _sensitiveChangeCount = null;
    return true;
  }

  @override
  Future<String?> readText() async {
    readCount++;
    if (readFails) throw Exception('no focus');
    return content;
  }

  @override
  Future<void> writeText(String text) async {
    content = text;
    changeCount++;
  }

  @override
  Future<bool> writeSensitive(String text, {Duration? expireAfter}) async {
    sensitiveWrites++;
    lastExpireAfter = expireAfter;
    content = text;
    changeCount++;
    _sensitiveChangeCount = changeCount;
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

  test('iOS, where the OS expires copies, schedules no Dart clear and never reads the pasteboard', () async {
    PlatformCapabilities.current = PlatformCapabilities.forPlatform(isIOS: true);
    backend.nativeExpiry = true;
    fakeAsync((async) {
      unawaited(KeeClipboard.set('hunter2', true));
      async.flushMicrotasks();
      expect(KeeClipboard.hasPendingClear, isFalse);
      async.elapse(const Duration(minutes: 10));
      expect(backend.content, 'hunter2');
    });
    await KeeClipboard.clearIfOurs();
    expect(backend.content, '');
    expect(backend.readCount, 0);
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

  group('when the page is not focused (browsers refuse all clipboard access)', () {
    late Future<void>? Function() originalWhenFocused;
    Completer<void>? focus;

    void regainFocus() {
      final waiting = focus!;
      focus = null;
      waiting.complete();
    }

    setUp(() {
      originalWhenFocused = KeeClipboard.whenFocused;
      focus = null;
      KeeClipboard.whenFocused = () => focus?.future;
    });
    tearDown(() => KeeClipboard.whenFocused = originalWhenFocused);

    test('a clear that is due waits until the page is focused again', () {
      fakeAsync((async) {
        unawaited(KeeClipboard.set('hunter2', true));
        async.flushMicrotasks();
        focus = Completer<void>();
        async.elapse(const Duration(minutes: 10));
        expect(backend.content, 'hunter2');
        expect(backend.readCount, 0);
        regainFocus();
        async.flushMicrotasks();
        expect(backend.content, '');
      });
    });

    test('something copied elsewhere in the meantime is left alone', () {
      fakeAsync((async) {
        unawaited(KeeClipboard.set('hunter2', true));
        async.flushMicrotasks();
        focus = Completer<void>();
        async.elapse(const Duration(seconds: 61));
        backend.content = 'a shopping list';
        regainFocus();
        async.flushMicrotasks();
        expect(backend.content, 'a shopping list');
      });
    });

    test('a newer secret is not cleared early by the clear that was waiting', () {
      fakeAsync((async) {
        unawaited(KeeClipboard.set('hunter2', true));
        async.flushMicrotasks();
        focus = Completer<void>();
        async.elapse(const Duration(seconds: 61));
        final stale = focus!;
        focus = null;
        unawaited(KeeClipboard.set('hunter2', true));
        async.flushMicrotasks();
        stale.complete();
        async.flushMicrotasks();
        expect(backend.content, 'hunter2');
        async.elapse(const Duration(seconds: 61));
        expect(backend.content, '');
      });
    });

    test('a lock while unfocused clears once the page is focused again', () {
      fakeAsync((async) {
        KeeClipboard.clearDelaySeconds = () => 0;
        unawaited(KeeClipboard.set('hunter2', true));
        async.flushMicrotasks();
        focus = Completer<void>();
        unawaited(KeeClipboard.clearIfOurs());
        async.flushMicrotasks();
        expect(backend.content, 'hunter2');
        regainFocus();
        async.flushMicrotasks();
        expect(backend.content, '');
      });
    });

    test('focus lost while reading is retried on the next focus', () {
      fakeAsync((async) {
        unawaited(KeeClipboard.set('hunter2', true));
        async.flushMicrotasks();
        backend.readFails = true;
        var checks = 0;
        KeeClipboard.whenFocused = () {
          // Focused when the clear starts, gone by the time the read fails
          if (checks++ == 1) focus = Completer<void>();
          return focus?.future;
        };
        async.elapse(const Duration(seconds: 61));
        expect(backend.content, 'hunter2');
        backend.readFails = false;
        regainFocus();
        async.flushMicrotasks();
        expect(backend.content, '');
      });
    });
  });

  group('where the OS expires copies itself (iOS)', () {
    setUp(() => backend.nativeExpiry = true);

    test('the delay is passed to the OS and no Dart timer is scheduled', () async {
      await KeeClipboard.set('hunter2', true);
      expect(backend.lastExpireAfter, const Duration(seconds: 60));
      expect(KeeClipboard.hasPendingClear, isFalse);
      expect(KeeClipboard.hasPendingNativeClear, isTrue);
    });

    test('a delay of never passes Duration.zero', () async {
      KeeClipboard.clearDelaySeconds = () => 0;
      await KeeClipboard.set('hunter2', true);
      expect(backend.lastExpireAfter, Duration.zero);
      expect(KeeClipboard.hasPendingClear, isFalse);
      expect(KeeClipboard.hasPendingNativeClear, isTrue);
    });

    test('a plain copy passes no expiry', () async {
      await KeeClipboard.set('username', false);
      expect(backend.lastExpireAfter, isNull);
      expect(KeeClipboard.hasPendingNativeClear, isFalse);
    });

    test('clearIfOurs clears through clearIfUnchanged and never reads the clipboard', () async {
      await KeeClipboard.set('hunter2', true);
      backend.readCount = 0;
      await KeeClipboard.clearIfOurs();
      expect(backend.content, '');
      expect(backend.readCount, 0);
      expect(KeeClipboard.hasPendingNativeClear, isFalse);
    });

    test('after a plain copy, clearIfOurs leaves the clipboard alone', () async {
      await KeeClipboard.set('hunter2', true);
      await KeeClipboard.set('username', false);
      await KeeClipboard.clearIfOurs();
      expect(backend.content, 'username');
      expect(backend.readCount, 0);
    });

    test('something else copied after our secret is left alone', () async {
      await KeeClipboard.set('hunter2', true);
      await backend.writeText('a shopping list');
      await KeeClipboard.clearIfOurs();
      expect(backend.content, 'a shopping list');
      expect(backend.readCount, 0);
    });
  });
}
