import 'dart:convert';

import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

import '../analytics/analytics_queue_storage.dart';
import '../logging/logger.dart';

/// Whether [error] says that the browser's storage quota is used up. Compared by text because a browser's
/// DOMException reaches Dart as a different type under each compiler.
bool isQuotaExceeded(Object error) =>
    RegExp(r'QuotaExceeded|QUOTA_EXCEEDED|NS_ERROR_DOM_QUOTA_REACHED').hasMatch(error.toString());

/// Wraps the SharedPreferences platform store (localStorage on the web, where the whole origin has about 5 MB) so that a
/// write refused because the quota is used up makes room by dropping analytics data, the only thing stored there that
/// can be lost, and tries again: first without the older half of the queued analytics actions, then without any.
///
/// Settings and the sync records (SyncRecord) are written through SharedPreferences, so a full localStorage would
/// otherwise break them too.
class QuotaRecoveringPrefsStore extends SharedPreferencesStorePlatform {
  QuotaRecoveringPrefsStore(this._inner);

  final SharedPreferencesStorePlatform _inner;

  static QuotaRecoveringPrefsStore? _installed;

  /// Wraps the current platform store. Call before SharedPreferences is first used.
  static void install() {
    if (_installed != null) return;
    final store = QuotaRecoveringPrefsStore(SharedPreferencesStorePlatform.instance);
    SharedPreferencesStorePlatform.instance = store;
    _installed = store;
  }

  /// Drops the stored analytics queue, for a quota error that something else ran into. False if there was nothing to
  /// drop or the store is not installed.
  static Future<bool> freeAnalyticsData() async {
    final store = _installed;
    if (store == null) return false;
    try {
      return await store._dropAnalytics(all: true);
    } catch (e) {
      l.w('Analytics data could not be removed: ${e.runtimeType}');
      return false;
    }
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    try {
      return await _inner.setValue(valueType, key, value);
    } catch (e) {
      if (!isQuotaExceeded(e)) rethrow;
      // The key is not logged: some contain the user's email address
      l.w('Browser storage is full. Removing queued analytics data to make room.');
      // The analytics queue itself is being rewritten: the older copy may as well go entirely
      if (key != analyticsQueueStorageKey && await _dropAnalytics(all: false)) {
        try {
          return await _inner.setValue(valueType, key, value);
        } catch (e) {
          if (!isQuotaExceeded(e)) rethrow;
        }
      }
      if (await _dropAnalytics(all: true)) {
        return await _inner.setValue(valueType, key, value);
      }
      l.e('Browser storage is full and there is no analytics data left to remove');
      rethrow;
    }
  }

  /// Removes the older half of the queued analytics actions, or all of them. False if there were none.
  Future<bool> _dropAnalytics({required bool all}) async {
    final stored = (await _inner.getAll())[analyticsQueueStorageKey];
    if (stored == null) return false;
    if (!all && stored is String) {
      List<Map<String, String>> actions;
      try {
        actions = decodeAnalyticsQueue(stored);
      } on FormatException {
        actions = [];
      }
      if (actions.length > 1) {
        // Smaller than what is there now, so it fits
        await _inner.setValue('String', analyticsQueueStorageKey, jsonEncode(actions.sublist(actions.length ~/ 2)));
        return true;
      }
    }
    await _inner.remove(analyticsQueueStorageKey);
    return true;
  }

  @override
  Future<bool> remove(String key) => _inner.remove(key);

  @override
  Future<bool> clear() => _inner.clear();

  @override
  // ignore: deprecated_member_use
  Future<bool> clearWithPrefix(String prefix) => _inner.clearWithPrefix(prefix);

  @override
  Future<bool> clearWithParameters(ClearParameters parameters) => _inner.clearWithParameters(parameters);

  @override
  Future<Map<String, Object>> getAll() => _inner.getAll();

  @override
  // ignore: deprecated_member_use
  Future<Map<String, Object>> getAllWithPrefix(String prefix) => _inner.getAllWithPrefix(prefix);

  @override
  Future<Map<String, Object>> getAllWithParameters(GetAllParameters parameters) =>
      _inner.getAllWithParameters(parameters);
}
