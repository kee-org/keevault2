import 'dart:collection';
import 'dart:convert';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/analytics/analytics_pings.dart';
import 'package:keevault/analytics/analytics_queue_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, String> action(int i) => {'action_name': 'a$i', 'rand': '$i'};
Map<String, String> ping(int i) => {'action_name': 'p$i', 'ping': '1'};

void main() {
  group('what is stored', () {
    test('pings are never stored', () {
      expect(analyticsActionsToStore([action(1), ping(2), action(3)]), [action(1), action(3)]);
    });

    test('only the newest actions are kept, in order', () {
      final actions = [for (var i = 0; i < 150; i++) action(i)];
      final kept = analyticsActionsToStore(actions);
      expect(kept.length, AnalyticsQueueLimits.maxStored);
      expect(kept.first, action(50));
      expect(kept.last, action(149));
    });

    test('the stored queue stays within its size', () {
      final big = [
        for (var i = 0; i < 50; i++) {'action_name': 'x' * 2000, 'rand': '$i'},
      ];
      final kept = analyticsActionsToStore(big);
      expect(jsonEncode(kept).length, lessThanOrEqualTo(AnalyticsQueueLimits.maxStoredChars));
      expect(kept.last['rand'], '49');
    });
  });

  test('the queue in memory loses pings first, then the oldest actions', () {
    final queue = Queue.of([ping(0), action(1), ping(2), action(3), action(4)]);
    trimAnalyticsQueue(queue, max: 3);
    expect(queue.toList(), [action(1), action(3), action(4)]);
    trimAnalyticsQueue(queue, max: 2);
    expect(queue.toList(), [action(3), action(4)]);
  });

  group('storage', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('stores a limited queue that reads back, and trims the queue in memory', () async {
      final inMemory = Queue.of([for (var i = 0; i < 400; i++) i.isEven ? ping(i) : action(i)]);
      final storage = AnalyticsQueueStorage(inMemoryQueue: () => inMemory);
      await storage.storeActions(jsonEncode(inMemory.toList()));
      expect(inMemory.length, AnalyticsQueueLimits.maxInMemory);
      final stored = decodeAnalyticsQueue(await storage.loadActions());
      expect(stored.length, AnalyticsQueueLimits.maxStored);
      expect(stored.any(isAnalyticsPing), isFalse);
      expect(stored.last, action(399));
    });

    test('an oversized queue stored by an earlier version is cut down when it is next stored', () async {
      final old = [for (var i = 0; i < 5000; i++) action(i)];
      SharedPreferences.setMockInitialValues({analyticsQueueKey: jsonEncode(old)});
      final storage = AnalyticsQueueStorage(inMemoryQueue: () => throw StateError('not loaded yet'));
      await storage.storeActions((await storage.loadActions())!);
      expect(decodeAnalyticsQueue(await storage.loadActions()).length, AnalyticsQueueLimits.maxStored);
    });

    test('a queue of only pings is removed', () async {
      SharedPreferences.setMockInitialValues({analyticsQueueKey: jsonEncode([action(1)])});
      final storage = AnalyticsQueueStorage();
      await storage.storeActions(jsonEncode([ping(1)]));
      expect(await storage.loadActions(), isNull);
    });

    test('a failure to store is never passed on', () async {
      final storage = AnalyticsQueueStorage(prefs: () async => throw Exception('QuotaExceededError'));
      await storage.storeActions(jsonEncode([action(1)]));
      await storage.setVisitorId('0123456789abcdef');
      expect(await storage.loadActions(), isNull);
    });
  });

  group('pings', () {
    late List<String> calls;
    late AnalyticsPingGate gate;
    setUp(() {
      calls = [];
      gate = AnalyticsPingGate(start: () => calls.add('start'), stop: () => calls.add('stop'));
    });

    test('only while the vault is open and the app can be seen', () {
      gate.vaultOpen = false;
      expect(calls, ['stop']);
      gate.vaultOpen = true;
      expect(calls, ['stop', 'start']);
      gate.onLifecycleChange(AppLifecycleState.inactive);
      expect(calls, ['stop', 'start'], reason: 'an app that has lost focus can still be seen');
      gate.onLifecycleChange(AppLifecycleState.hidden);
      expect(calls, ['stop', 'start', 'stop']);
      gate.vaultOpen = false;
      gate.onLifecycleChange(AppLifecycleState.resumed);
      expect(calls, ['stop', 'start', 'stop'], reason: 'still locked');
      gate.vaultOpen = true;
      expect(calls, ['stop', 'start', 'stop', 'start']);
    });

    test('an analytics failure is not passed on', () {
      final failing = AnalyticsPingGate(start: () => throw StateError('not initialised'), stop: () {});
      failing.vaultOpen = true;
    });
  });
}
