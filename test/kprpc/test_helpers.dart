import 'dart:convert';

/// Shared helpers for the KeePassRPC tests.

/// True when [a] and [b] are the same JSON value. Map key order is ignored. List order is not.
bool jsonDeepEquals(Object? a, Object? b) => jsonDifference(a, b) == null;

/// Where [a] and [b] first differ, as a JSON path (`$.result[0].title`), or null when they are equal.
String? jsonDifference(Object? a, Object? b, [String path = r'$']) {
  if (a is Map && b is Map) {
    final keys = {...a.keys, ...b.keys};
    for (final key in keys) {
      if (!a.containsKey(key)) return '$path.$key is missing from the first value';
      if (!b.containsKey(key)) return '$path.$key is missing from the second value';
      final difference = jsonDifference(a[key], b[key], '$path.$key');
      if (difference != null) return difference;
    }
    return null;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return '$path has ${a.length} items, expected ${b.length}';
    for (var i = 0; i < a.length; i++) {
      final difference = jsonDifference(a[i], b[i], '$path[$i]');
      if (difference != null) return difference;
    }
    return null;
  }
  if (a is num && b is num) {
    return a == b ? null : '$path: $a != $b';
  }
  if (a == b) return null;
  return '$path: ${_shown(a)} != ${_shown(b)}';
}

/// Removes every map member whose value is null, at any depth. Jayrock never writes a null member, so a test
/// input that has one (`"realm":null`) compares equal to its serialised form after this.
Object? stripNullMembers(Object? value) {
  if (value is Map) {
    final out = <String, Object?>{};
    for (final entry in value.entries) {
      if (entry.value != null) out[entry.key as String] = stripNullMembers(entry.value);
    }
    return out;
  }
  if (value is List) return value.map(stripNullMembers).toList();
  return value;
}

String _shown(Object? value) {
  final text = jsonEncode(value);
  return text.length > 200 ? '${text.substring(0, 200)}...' : text;
}
