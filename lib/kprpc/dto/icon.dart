import 'package:keevault/kprpc/dto/database2.dart';
import 'package:keevault/kprpc/dto/json_support.dart';

/// `Models/DataExchange/V2/Icon.cs`. Exactly one of the members is normally set: [index] (a standard icon, with
/// KPRPC_FEATURE_ICON_REFERENCES), [refId] (a custom icon's UUID in hex, same feature) or [base64] (a PNG).
class Icon implements KprpcJsonObject {
  Icon({this.index, this.refId, this.base64});

  factory Icon.fromJson(Map<String, dynamic> json) {
    final reader = KprpcJsonReader('Icon', json);
    return Icon(index: reader.string('index'), refId: reader.string('refId'), base64: reader.string('base64'));
  }

  /// Standard icon id, as a string (`"0"` to `"68"`).
  final String? index;

  /// Custom icon UUID in hex.
  final String? refId;

  /// PNG data, base64.
  final String? base64;

  @override
  Map<String, dynamic> toJson() => kprpcJsonMap({'index': index, 'refId': refId, 'base64': base64});
}

/// `IconData` (`DatabasesAndIcons.cs`). For a standard icon [id] is the index as a string; for a custom icon it
/// is the hex UUID.
class IconData implements KprpcJsonObject {
  IconData({this.id, this.icon});

  factory IconData.fromJson(Map<String, dynamic> json) {
    final reader = KprpcJsonReader('IconData', json);
    return IconData(id: reader.string('id'), icon: reader.string('icon'));
  }

  final String? id;

  /// Base64 PNG.
  final String? icon;

  @override
  Map<String, dynamic> toJson() => kprpcJsonMap({'id': id, 'icon': icon});
}

/// `IconCollection` (`DatabasesAndIcons.cs`): the icons a client needs for one database.
class IconCollection implements KprpcJsonObject {
  IconCollection({this.databaseFilename, this.databaseIcon, this.customIcons, this.standardIcons});

  factory IconCollection.fromJson(Map<String, dynamic> json) {
    final reader = KprpcJsonReader('IconCollection', json);
    return IconCollection(
      databaseFilename: reader.string('databaseFilename'),
      databaseIcon: reader.string('databaseIcon'),
      customIcons: reader.objectList('customIcons', IconData.fromJson),
      standardIcons: reader.objectList('standardIcons', IconData.fromJson),
    );
  }

  final String? databaseFilename;

  /// The database icon. The server writes an empty string when there is none.
  final String? databaseIcon;

  final List<IconData>? customIcons;
  final List<IconData>? standardIcons;

  @override
  Map<String, dynamic> toJson() => kprpcJsonMap({
    'databaseFilename': databaseFilename,
    'databaseIcon': databaseIcon,
    'customIcons': kprpcJsonList(customIcons),
    'standardIcons': kprpcJsonList(standardIcons),
  });
}

/// `DatabaseAndIcons` (`DatabasesAndIcons.cs`): the reply element of `AllDatabasesAndIcons`.
class DatabaseAndIcons implements KprpcJsonObject {
  DatabaseAndIcons({this.database, this.icons});

  factory DatabaseAndIcons.fromJson(Map<String, dynamic> json) {
    final reader = KprpcJsonReader('DatabaseAndIcons', json);
    return DatabaseAndIcons(
      database: reader.object('database', Database2.fromJson),
      icons: reader.object('icons', IconCollection.fromJson),
    );
  }

  final Database2? database;
  final IconCollection? icons;

  @override
  Map<String, dynamic> toJson() => kprpcJsonMap({'database': database?.toJson(), 'icons': icons?.toJson()});
}
