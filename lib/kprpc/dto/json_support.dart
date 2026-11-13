/// JSON helpers shared by the KeePassRPC DTOs.
///
/// The rules mirror the Jayrock serialiser that KeePassRPC uses on the wire:
///
/// * exported member names are camelCase (the first letter is lower-cased, so `NETCLR` becomes `nETCLR`);
/// * null members are omitted on export;
/// * on import, member names match case-insensitively, unknown members are ignored, and a JSON null is the
///   same as an absent member;
/// * enums are exported as their names and imported from their names only, case-insensitively. A number is
///   rejected, as Jayrock's `EnumImporter` does.
///
/// Error messages name the type and the member, never the value, because values can be passwords.
library;

/// A DTO that can be written as a JSON object. The dispatcher uses this to encode results.
abstract interface class KprpcJsonObject {
  Map<String, dynamic> toJson();
}

/// An enum that goes over the wire as its C# member name, for example `FieldType.text` is `Text`.
abstract interface class KprpcWireEnum {
  String get wire;
}

/// Builds the export object: members whose value is null are omitted, the rest keep their order.
Map<String, dynamic> kprpcJsonMap(Map<String, Object?> members) {
  final out = <String, dynamic>{};
  members.forEach((name, value) {
    if (value != null) out[name] = value;
  });
  return out;
}

/// Exports a list of DTOs. A null list stays null (the member is omitted); an empty list stays empty.
List<Map<String, dynamic>>? kprpcJsonList(List<KprpcJsonObject>? items) {
  return items?.map((item) => item.toJson()).toList();
}

/// Reads one JSON object for a DTO of type [typeName].
class KprpcJsonReader {
  KprpcJsonReader(this.typeName, Map<String, dynamic> json) : _members = {} {
    for (final entry in json.entries) {
      // Member names are matched case-insensitively. If two names differ only by case, the first wins.
      final key = entry.key.toLowerCase();
      if (entry.value != null && !_members.containsKey(key)) {
        _members[key] = entry.value;
      }
    }
  }

  final String typeName;
  final Map<String, Object?> _members;

  Object? _raw(String name) => _members[name.toLowerCase()];

  FormatException _wrongType(String name, String expected) {
    return FormatException('$typeName.$name must be $expected');
  }

  String? string(String name) {
    final value = _raw(name);
    if (value == null) return null;
    if (value is String) return value;
    throw _wrongType(name, 'a string');
  }

  int? integer(String name) {
    final value = _raw(name);
    if (value == null) return null;
    if (value is int) return value;
    if (value is double && value == value.truncateToDouble()) return value.toInt();
    throw _wrongType(name, 'an integer');
  }

  bool? boolean(String name) {
    final value = _raw(name);
    if (value == null) return null;
    if (value is bool) return value;
    throw _wrongType(name, 'a boolean');
  }

  List<String>? stringList(String name) {
    final value = _raw(name);
    if (value == null) return null;
    if (value is! List) throw _wrongType(name, 'an array of strings');
    return value.map((item) {
      if (item is String) return item;
      throw _wrongType(name, 'an array of strings');
    }).toList();
  }

  List<T>? objectList<T>(String name, T Function(Map<String, dynamic> json) fromJson) {
    final value = _raw(name);
    if (value == null) return null;
    if (value is! List) throw _wrongType(name, 'an array of objects');
    return value.map((item) {
      if (item is Map<String, dynamic>) return fromJson(item);
      throw _wrongType(name, 'an array of objects');
    }).toList();
  }

  T? object<T>(String name, T Function(Map<String, dynamic> json) fromJson) {
    final value = _raw(name);
    if (value == null) return null;
    if (value is Map<String, dynamic>) return fromJson(value);
    throw _wrongType(name, 'an object');
  }

  /// Reads an enum by its wire name, ignoring case and surrounding white space. A number is rejected, as
  /// Jayrock's `EnumImporter` rejects it.
  T? enumValue<T extends KprpcWireEnum>(String name, List<T> values) {
    final value = _raw(name);
    if (value == null) return null;
    if (value is! String) throw _wrongType(name, 'an enum name');
    final wanted = value.trim().toLowerCase();
    for (final candidate in values) {
      if (candidate.wire.toLowerCase() == wanted) return candidate;
    }
    throw FormatException('$typeName.$name is not a known name');
  }
}
