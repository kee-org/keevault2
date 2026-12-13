import 'dart:collection';
import 'dart:convert';

import 'package:matomo_tracker/matomo_tracker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../logging/logger.dart';

/// The key of the analytics actions that wait to be sent. The same as matomo_tracker's own storage uses, so the queue
/// that earlier versions stored is picked up (and cut down to size).
const analyticsQueueKey = 'matomo_persistent_queue';

/// [analyticsQueueKey] as SharedPreferences stores it (with its `flutter.` prefix), which is what its platform store
/// and the browser's localStorage see.
const analyticsQueueStorageKey = 'flutter.$analyticsQueueKey';

const _visitorIdKey = 'matomo_visitor_id';
const _optOutKey = 'matomo_opt_out';

/// How much of the analytics queue is kept. matomo_tracker keeps every action until a send succeeds, and a send that
/// never reaches the server (offline, an ad blocker, a CORS failure) never does, so without limits the queue grows for
/// as long as the app runs. Every change rewrites the whole stored queue, and on the web it shares the origin's small
/// localStorage quota with the app's own settings and sync records.
abstract final class AnalyticsQueueLimits {
  /// Actions kept on the device to be sent later, newest first
  static const int maxStored = 100;

  /// The stored queue, JSON encoded, is kept below this many characters
  static const int maxStoredChars = 32 * 1024;

  /// Actions kept in memory while they cannot be sent. They are all sent together in one request.
  static const int maxInMemory = 300;
}

/// A ping only extends the time of the last page view. It is worth nothing later, so it is never stored.
bool isAnalyticsPing(Map<String, String> action) => action['ping'] == '1';

/// The newest actions that are worth keeping on the device: no pings, and within the [AnalyticsQueueLimits].
List<Map<String, String>> analyticsActionsToStore(
  List<Map<String, String>> actions, {
  int maxCount = AnalyticsQueueLimits.maxStored,
  int maxChars = AnalyticsQueueLimits.maxStoredChars,
}) {
  final kept = <Map<String, String>>[];
  var chars = 2; // []
  for (final action in actions.reversed) {
    if (isAnalyticsPing(action)) continue;
    if (kept.length >= maxCount) break;
    final size = jsonEncode(action).length + 1; // and a comma
    if (chars + size > maxChars) break;
    chars += size;
    kept.add(action);
  }
  return kept.reversed.toList();
}

/// Cuts the queue in memory down to [max] actions: pings go first, then the oldest actions.
void trimAnalyticsQueue(Queue<Map<String, String>> queue, {int max = AnalyticsQueueLimits.maxInMemory}) {
  if (queue.length <= max) return;
  final excess = queue.length - max;
  final pings = Set<Map<String, String>>.identity()..addAll(queue.where(isAnalyticsPing).take(excess));
  if (pings.isNotEmpty) queue.removeWhere(pings.contains);
  while (queue.length > max) {
    queue.removeFirst();
  }
}

/// Decodes a stored queue. Anything that is not a list of string maps is ignored.
List<Map<String, String>> decodeAnalyticsQueue(String? data) {
  if (data == null) return [];
  final decoded = jsonDecode(data);
  if (decoded is! List) return [];
  return [
    for (final item in decoded)
      if (item is Map) item.map((k, v) => MapEntry('$k', '$v')),
  ];
}

/// matomo_tracker's storage, with the queue kept within [AnalyticsQueueLimits]. Analytics must never get in the way,
/// so nothing here throws: a value that cannot be stored is dropped.
class AnalyticsQueueStorage implements LocalStorage {
  AnalyticsQueueStorage({Future<SharedPreferences> Function()? prefs, this.inMemoryQueue})
    : _prefs = prefs ?? SharedPreferences.getInstance;

  final Future<SharedPreferences> Function() _prefs;

  /// The queue that matomo_tracker keeps in memory, trimmed whenever it changes. Null, or throwing, while it does not
  /// exist yet (the queue is first stored while it is being loaded).
  final Queue<Map<String, String>>? Function()? inMemoryQueue;

  @override
  Future<String?> loadActions() async {
    try {
      return (await _prefs()).getString(analyticsQueueKey);
    } catch (e) {
      l.w('The stored analytics queue could not be read: ${e.runtimeType}');
      return null;
    }
  }

  @override
  Future<void> storeActions(String serializedActions) async {
    try {
      _trimInMemory();
      final kept = analyticsActionsToStore(decodeAnalyticsQueue(serializedActions));
      final prefs = await _prefs();
      if (kept.isEmpty) {
        await prefs.remove(analyticsQueueKey);
      } else {
        await prefs.setString(analyticsQueueKey, jsonEncode(kept));
      }
    } catch (e) {
      l.w('The analytics queue could not be stored on this device: ${e.runtimeType}');
      try {
        await (await _prefs()).remove(analyticsQueueKey);
      } catch (_) {}
    }
  }

  void _trimInMemory() {
    Queue<Map<String, String>>? queue;
    try {
      queue = inMemoryQueue?.call();
    } catch (_) {
      return;
    }
    if (queue != null) trimAnalyticsQueue(queue);
  }

  @override
  Future<String?> getVisitorId() async {
    try {
      return (await _prefs()).getString(_visitorIdKey);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> setVisitorId(String visitorId) async {
    try {
      await (await _prefs()).setString(_visitorIdKey, visitorId);
    } catch (_) {}
  }

  @override
  Future<bool?> getOptOut() async {
    try {
      return (await _prefs()).getBool(_optOutKey);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> setOptOut({required bool optOut}) async {
    try {
      await (await _prefs()).setBool(_optOutKey, optOut);
    } catch (_) {}
  }

  @override
  Future<void> clear() async {
    try {
      final prefs = await _prefs();
      await prefs.remove(_visitorIdKey);
      await prefs.remove(analyticsQueueKey);
    } catch (_) {}
  }
}
