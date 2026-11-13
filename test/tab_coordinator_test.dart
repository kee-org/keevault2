import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/web/connectivity_monitor.dart';
import 'package:keevault/web/tab_coordinator.dart';
import 'package:keevault/web/tab_lock_platform.dart';

/// Shared state of "the browser" for several tabs
class _Browser {
  _Handle? holder;
  final waiting = <Completer<_Handle>>[];
  final channels = <_Tab>[];
  int steals = 0;
}

class _Handle implements TabLockHandle {
  _Handle(this.browser);
  final _Browser browser;
  final _lost = Completer<void>();
  bool released = false;

  @override
  Future<void> get lost => _lost.future;

  @override
  void release() {
    if (released) return;
    released = true;
    if (identical(browser.holder, this)) {
      browser.holder = null;
      if (browser.waiting.isNotEmpty) {
        final next = _Handle(browser)..released = false;
        browser.holder = next;
        browser.waiting.removeAt(0).complete(next);
      }
    }
    if (!_lost.isCompleted) _lost.complete();
  }
}

class _Tab implements TabLockPlatform {
  _Tab(this.browser) {
    browser.channels.add(this);
  }
  final _Browser browser;
  final _incoming = StreamController<String>.broadcast(sync: true);

  @override
  Future<TabLockHandle?> tryAcquire() async {
    if (browser.holder != null) return null;
    return browser.holder = _Handle(browser);
  }

  @override
  Future<TabLockHandle> acquire({bool steal = false}) {
    if (steal) {
      browser.steals++;
      final old = browser.holder;
      browser.holder = null;
      old?._lost.complete();
      return Future.value(browser.holder = _Handle(browser));
    }
    if (browser.holder == null) return Future.value(browser.holder = _Handle(browser));
    final c = Completer<_Handle>();
    browser.waiting.add(c);
    return c.future;
  }

  @override
  void post(String message) {
    for (final other in browser.channels) {
      if (!identical(other, this)) other._incoming.add(message);
    }
  }

  @override
  Stream<String> get messages => _incoming.stream;
}

void main() {
  group('TabCoordinator', () {
    test('the first tab is active, a second is told the vault is open elsewhere', () async {
      final browser = _Browser();
      final a = TabCoordinator(_Tab(browser), yieldToOtherTab: () async => true);
      final b = TabCoordinator(_Tab(browser), yieldToOtherTab: () async => true);
      await a.start();
      await b.start();
      expect(a.role.value, TabRole.active);
      expect(b.role.value, TabRole.inactive);
    });

    test('"use here instead" makes the first tab save and lock, then the second becomes active', () async {
      final browser = _Browser();
      var aSavedAndLocked = false;
      final a = TabCoordinator(
        _Tab(browser),
        yieldToOtherTab: () async {
          aSavedAndLocked = true;
          return true;
        },
      );
      final b = TabCoordinator(_Tab(browser), yieldToOtherTab: () async => true);
      await a.start();
      await b.start();
      await b.useHere();
      expect(aSavedAndLocked, isTrue);
      expect(b.role.value, TabRole.active);
      expect(a.role.value, TabRole.inactive);
      // and back again
      await a.useHere();
      expect(a.role.value, TabRole.active);
      expect(b.role.value, TabRole.inactive);
    });

    test('a tab that cannot save keeps the vault, and the requester overrules it after the timeout', () {
      fakeAsync((async) {
        final browser = _Browser();
        final a = TabCoordinator(_Tab(browser), yieldToOtherTab: () async => false);
        final b = TabCoordinator(
          _Tab(browser),
          yieldToOtherTab: () async => true,
          takeoverTimeout: const Duration(seconds: 5),
        );
        unawaited(a.start());
        async.flushMicrotasks();
        unawaited(b.start());
        async.flushMicrotasks();
        unawaited(b.useHere());
        async.flushMicrotasks();
        expect(a.role.value, TabRole.active);
        expect(b.role.value, TabRole.inactive);
        async.elapse(const Duration(seconds: 6));
        expect(browser.steals, 1);
        expect(b.role.value, TabRole.active);
        expect(a.role.value, TabRole.inactive);
      });
    });

    test('useHere does nothing in the active tab', () async {
      final browser = _Browser();
      final a = TabCoordinator(_Tab(browser), yieldToOtherTab: () async => true);
      await a.start();
      await a.useHere();
      expect(browser.steals, 0);
      expect(a.role.value, TabRole.active);
    });
  });

  group('ConnectivityMonitor', () {
    test('offline when the browser says so or the last request failed, until something works', () {
      final monitor = ConnectivityMonitor.forTesting(initiallyOnline: true);
      var notifications = 0;
      monitor.addListener(() => notifications++);
      expect(monitor.isOffline, isFalse);
      monitor.noteTransportFailure();
      expect(monitor.isOffline, isTrue);
      monitor.noteTransportFailure();
      expect(notifications, 1);
      monitor.noteSuccess();
      expect(monitor.isOffline, isFalse);
      monitor.setBrowserOffline(true);
      expect(monitor.isOffline, isTrue);
      monitor.noteSuccess();
      expect(monitor.isOffline, isTrue);
    });

    test('starts offline if the browser starts offline', () {
      expect(ConnectivityMonitor.forTesting(initiallyOnline: false).isOffline, isTrue);
      expect(ConnectivityMonitor.forTesting(initiallyOnline: null).isOffline, isFalse);
    });
  });
}
