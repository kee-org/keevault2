import 'package:keevault/kprpc/dto/group2.dart';
import 'package:keevault/kprpc/dto/icon.dart';
import 'package:keevault/kprpc/dto/json_support.dart';

/// `Models/DataExchange/V2/Database2.cs`. An open database and its group tree.
class Database2 implements KprpcJsonObject {
  Database2({this.name, this.fileName, this.root, this.active = false, this.icon});

  factory Database2.fromJson(Map<String, dynamic> json) {
    final reader = KprpcJsonReader('Database2', json);
    return Database2(
      name: reader.string('name'),
      fileName: reader.string('fileName'),
      root: reader.object('root', Group2.fromJson),
      active: reader.boolean('active') ?? false,
      icon: reader.object('icon', Icon.fromJson),
    );
  }

  final String? name;
  final String? fileName;
  final Group2? root;

  /// Whether this is the database KeePass has selected.
  final bool active;

  /// Omitted with KPRPC_FEATURE_ICON_REFERENCES.
  final Icon? icon;

  @override
  Map<String, dynamic> toJson() => kprpcJsonMap({
    'name': name,
    'fileName': fileName,
    'root': root?.toJson(),
    'active': active,
    'icon': icon?.toJson(),
  });
}
