import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/analytics/analytics_queue_storage.dart';
import 'package:keevault/storage/quota_recovering_prefs_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

/// localStorage in miniature: a write fails once the total length of the values would pass [quota]
class _QuotaStore extends InMemorySharedPreferencesStore {
  _QuotaStore(this.quota, Map<String, Object> data) : _data = data, super.withData(data);

  final int quota;
  final Map<String, Object> _data;
  int writes = 0;

  int _sizeWith(String key, Object value) =>
      _data.entries.where((e) => e.key != key).fold(0, (n, e) => n + '${e.value}'.length) + '$value'.length;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    writes++;
    if (_sizeWith(key, value) > quota) {
      throw Exception('QuotaExceededError: The quota has been exceeded.');
    }
    _data[key] = value;
    return super.setValue(valueType, key, value);
  }

  @override
  Future<bool> remove(String key) async {
    _data.remove(key);
    return super.remove(key);
  }
}

Map<String, String> action(int i) => {'action_name': 'a$i', 'rand': '$i'};

void main() {
  String queueOf(int n) => jsonEncode([for (var i = 0; i < n; i++) action(i)]);

  test('recognises the quota errors of the browsers', () {
    expect(isQuotaExceeded(Exception('QuotaExceededError: The quota has been exceeded.')), isTrue);
    expect(isQuotaExceeded('NS_ERROR_DOM_QUOTA_REACHED'), isTrue);
    expect(isQuotaExceeded(Exception('NetworkError')), isFalse);
  });

  test('a write that does not fit drops the older half of the analytics queue and is stored', () async {
    final queue = queueOf(200);
    final inner = _QuotaStore(queue.length + 10, {analyticsQueueStorageKey: queue});
    final store = QuotaRecoveringPrefsStore(inner);
    expect(await store.setValue('String', 'flutter.user.x.lastRemoteEtag', 'e' * 100), isTrue);
    final all = await inner.getAll();
    expect(all['flutter.user.x.lastRemoteEtag'], 'e' * 100);
    final left = decodeAnalyticsQueue(all[analyticsQueueStorageKey] as String);
    expect(left.length, 100);
    expect(left.last, action(199), reason: 'the newest actions are kept');
  });

  test('if half is not enough the whole analytics queue goes', () async {
    final queue = queueOf(200);
    final inner = _QuotaStore(queue.length + 10, {analyticsQueueStorageKey: queue});
    final store = QuotaRecoveringPrefsStore(inner);
    expect(await store.setValue('String', 'flutter.big', 'b' * (queue.length - 100)), isTrue);
    expect((await inner.getAll()).containsKey(analyticsQueueStorageKey), isFalse);
  });

  test('without analytics data to drop the error is passed on', () async {
    final store = QuotaRecoveringPrefsStore(_QuotaStore(10, {}));
    await expectLater(store.setValue('String', 'flutter.big', 'b' * 100), throwsException);
  });

  test('other errors are passed on untouched', () async {
    final queue = queueOf(10);
    final inner = _FailingStore({analyticsQueueStorageKey: queue});
    final store = QuotaRecoveringPrefsStore(inner);
    await expectLater(store.setValue('String', 'flutter.k', 'v'), throwsA(isA<StateError>()));
    expect((await inner.getAll())[analyticsQueueStorageKey], queue);
  });

  test('works through SharedPreferences', () async {
    final queue = queueOf(200);
    SharedPreferencesStorePlatform.instance = QuotaRecoveringPrefsStore(
      _QuotaStore(queue.length + 10, {analyticsQueueStorageKey: queue}),
    );
    final prefs = await SharedPreferences.getInstance();
    expect(await prefs.setString('setting', 's' * 200), isTrue);
  });
}

class _FailingStore extends InMemorySharedPreferencesStore {
  _FailingStore(super.data) : super.withData();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async => throw StateError('disk on fire');
}
