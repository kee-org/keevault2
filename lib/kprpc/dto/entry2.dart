import 'package:keevault/kprpc/dto/database2.dart';
import 'package:keevault/kprpc/dto/enums.dart';
import 'package:keevault/kprpc/dto/entry_matcher.dart';
import 'package:keevault/kprpc/dto/field.dart';
import 'package:keevault/kprpc/dto/group2.dart';
import 'package:keevault/kprpc/dto/icon.dart';
import 'package:keevault/kprpc/dto/json_support.dart';
import 'package:keevault/kprpc/dto/light_entry2.dart';
import 'package:keevault/kprpc/dto/passkey_dtos.dart';

/// `Models/DataExchange/V2/Entry2.cs`. A full entry, as returned by FindEntries, AddEntry and UpdateEntry.
class Entry2 extends LightEntry2 {
  Entry2({
    super.urls,
    super.title,
    super.uniqueID,
    super.usernameValue,
    super.usernameName,
    super.icon,
    super.authenticationMethods,
    super.expiryTime,
    super.passwordLeaked,
    super.passwordLeakCount,
    super.passkey,
    this.realm,
    this.fields,
    this.behaviour,
    this.matchAccuracy = 0,
    this.parent,
    this.db,
    this.matcherConfigs,
  });

  factory Entry2.fromJson(Map<String, dynamic> json) {
    final reader = KprpcJsonReader('Entry2', json);
    return Entry2(
      urls: reader.stringList('urls'),
      title: reader.string('title'),
      uniqueID: reader.string('uniqueID'),
      usernameValue: reader.string('usernameValue'),
      usernameName: reader.string('usernameName'),
      icon: reader.object('icon', Icon.fromJson),
      authenticationMethods: reader.stringList('authenticationMethods'),
      expiryTime: reader.string('expiryTime'),
      passwordLeaked: reader.boolean('passwordLeaked'),
      passwordLeakCount: reader.integer('passwordLeakCount'),
      passkey: reader.object('passkey', EntryPasskeySummary.fromJson),
      realm: reader.string('realm'),
      fields: reader.objectList('fields', ResolvedField.fromJson),
      behaviour: reader.enumValue('behaviour', EntryAutomationBehaviour.values),
      matchAccuracy: reader.integer('matchAccuracy') ?? 0,
      parent: reader.object('parent', Group2.fromJson),
      db: reader.object('db', Database2.fromJson),
      matcherConfigs: reader.objectList('matcherConfigs', EntryMatcherConfig.fromJson),
    );
  }

  final String? realm;
  final List<ResolvedField>? fields;

  /// Null when the entry has no behaviour set (the default is omitted on export).
  final EntryAutomationBehaviour? behaviour;

  /// How accurately the entry's URLs match the URL searched for (see [MatchAccuracyEnum]). 0 is no match.
  final int matchAccuracy;
  final Group2? parent;
  final Database2? db;

  /// Only sent when the client has KPRPC_FEATURE_ENTRY_CLIENT_MATCHERS.
  final List<EntryMatcherConfig>? matcherConfigs;

  @override
  Map<String, dynamic> toJson() => kprpcJsonMap({
    ...super.toJsonMembers(),
    'realm': realm,
    'fields': kprpcJsonList(fields),
    'behaviour': behaviour?.wire,
    'matchAccuracy': matchAccuracy,
    'parent': parent?.toJson(),
    'db': db?.toJson(),
    'matcherConfigs': kprpcJsonList(matcherConfigs),
  });
}
