import 'package:keevault/kprpc/dto/entry2.dart';
import 'package:keevault/kprpc/dto/icon.dart';
import 'package:keevault/kprpc/dto/json_support.dart';
import 'package:keevault/kprpc/dto/light_entry2.dart';

/// `Models/DataExchange/V2/Group2.cs`. A group of the database tree.
///
/// The child lists are null when KeePassRPC does not send them. A group inside an entry's `parent` carries none.
class Group2 implements KprpcJsonObject {
  Group2({
    this.title,
    this.uniqueID,
    this.icon,
    this.path,
    this.childGroups,
    this.childEntries,
    this.childLightEntries,
  });

  factory Group2.fromJson(Map<String, dynamic> json) {
    final reader = KprpcJsonReader('Group2', json);
    return Group2(
      title: reader.string('title'),
      uniqueID: reader.string('uniqueID'),
      icon: reader.object('icon', Icon.fromJson),
      path: reader.string('path'),
      childGroups: reader.objectList('childGroups', Group2.fromJson),
      childEntries: reader.objectList('childEntries', Entry2.fromJson),
      childLightEntries: reader.objectList('childLightEntries', LightEntry2.fromJson),
    );
  }

  final String? title;

  /// Hex UUID.
  final String? uniqueID;
  final Icon? icon;

  /// Titles joined with `/`.
  final String? path;
  final List<Group2>? childGroups;

  /// Full entries. Only sent with `fullDetails`.
  final List<Entry2>? childEntries;

  /// Entries without their fields.
  final List<LightEntry2>? childLightEntries;

  @override
  Map<String, dynamic> toJson() => kprpcJsonMap({
    'title': title,
    'uniqueID': uniqueID,
    'icon': icon?.toJson(),
    'path': path,
    'childGroups': kprpcJsonList(childGroups),
    'childEntries': kprpcJsonList(childEntries),
    'childLightEntries': kprpcJsonList(childLightEntries),
  });
}
