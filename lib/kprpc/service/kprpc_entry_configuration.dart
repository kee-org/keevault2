/// The Kee configuration of one entry, read the way KeePassRPC's `GetKPRPCConfigNormalised` reads it, for the DTO v2
/// mapping (plan §8.1). It keeps the members that appear in DTOs: the alternative URLs, the realm, the authentication
/// methods, the behaviour, the matchers and the fields.
///
/// Matching does not use this file: `KprpcEntryConfig` (lib/kprpc/matching) reads the URL part. This file keeps the
/// rest, and it reads the JSON into the DTO classes without compiling any regular expression, so an invalid pattern
/// does not make the entry unreadable (kdbx.dart's `browserSettings` does).
library;

import 'dart:convert';
import 'dart:math';

import 'package:kdbx/kdbx.dart' as k;
import 'package:keevault/kprpc/dto/entry_matcher.dart';
import 'package:keevault/kprpc/dto/enums.dart';
import 'package:keevault/kprpc/dto/field.dart';
import 'package:keevault/kprpc/dto/field_matcher.dart';
import 'package:keevault/kprpc/dto/json_support.dart';
import 'package:keevault/kprpc/matching/match_accuracy.dart';

/// Makes a new random value for a field uuid. KeePassRPC gives every field of a converted configuration a fresh
/// random uuid (`EntryConfigv1.ConvertToV2(new GuidService())`). The service takes this as a parameter, so tests can
/// number the values.
typedef KprpcUuidGenerator = String Function();

final Random _secureRandom = Random.secure();

/// A new random field uuid, base64 of 16 random bytes, as `Convert.ToBase64String(guid.ToByteArray())` writes it.
String kprpcRandomUuid() {
  final bytes = List<int>.generate(16, (_) => _secureRandom.nextInt(256));
  return base64.encode(bytes);
}

/// The DTO-level configuration of an entry (`EntryConfigv2`).
class KprpcEntryConfiguration {
  const KprpcEntryConfiguration({
    this.altUrls,
    this.httpRealm,
    this.authenticationMethods,
    this.behaviour,
    this.matcherConfigs,
    this.fields,
  });

  /// `AltUrls`: extra URLs. Null when the configuration has none.
  final List<String>? altUrls;

  /// `HttpRealm`. Null when there is none.
  final String? httpRealm;

  /// `AuthenticationMethods`, for example `password`.
  final List<String>? authenticationMethods;

  /// `Behaviour`. Null means the default, which is omitted on export.
  final EntryAutomationBehaviour? behaviour;

  /// `MatcherConfigs`: the Url matcher, and a Hide matcher when the entry is hidden.
  final List<EntryMatcherConfig>? matcherConfigs;

  /// `Fields`.
  final List<Field>? fields;

  /// True when a Hide matcher is present (`EntryVisibility.IsHiddenFromClient`).
  bool get isHidden => matcherConfigs?.any((m) => m.matcherType == EntryMatcherType.hide) ?? false;
}

/// Reads the configuration of [entry] as KeePassRPC's `GetKPRPCConfigNormalised` does.
///
/// A v2 configuration (`KPRPC JSON` custom data) is used when it can be read. Otherwise the v1 `KPRPC JSON` string is
/// converted with `EntryConfigv1.ConvertToV2`. Otherwise the default for [defaultMethod] is used, which is the v1
/// default converted the same way. The fallback keeps an entry whose configuration cannot be read, as
/// `KprpcEntryConfig.forEntry` does for matching. [onReadError] is called once for each configuration that exists but
/// cannot be read. This is KeePassRPC's behaviour, not a choice made here.
KprpcEntryConfiguration readKprpcEntryConfiguration(
  k.KdbxEntry entry, {
  required KprpcUrlMatchMethod defaultMethod,
  required KprpcUuidGenerator uuid,
  void Function()? onReadError,
}) {
  final v2 = entry.getCustomData('KPRPC JSON');
  if (v2 != null) {
    try {
      if (v2.isEmpty) throw const FormatException('Empty configuration');
      return kprpcConfigurationFromV2Json(_objectOf(jsonDecode(v2), 'EntryConfigv2'));
    } on FormatException {
      onReadError?.call();
    }
  }
  final v1 = entry.getString(k.KdbxKey('KPRPC JSON'))?.getText() ?? '';
  if (v1.isNotEmpty) {
    try {
      return _convertToV2(_legacyFromJson(_objectOf(jsonDecode(v1), 'EntryConfigv1')), uuid);
    } on FormatException {
      onReadError?.call();
    }
  }
  return _convertToV2(_LegacyConfig.defaultFor(defaultMethod), uuid);
}

/// The configuration a new entry starts from: `new EntryConfigv1(defaultMethod).ConvertToV2(guids)` (AddEntry in
/// `setPwEntryFromEntry2`). It has the Url matcher with the database default, and the password authentication method.
/// Its fields are KeePassRPC's default username and password fields, with random uuids. The caller replaces them, so
/// those uuids are never stored.
KprpcEntryConfiguration kprpcDefaultEntryConfiguration({required KprpcUrlMatchMethod defaultMethod}) {
  return _convertToV2(_LegacyConfig.defaultFor(defaultMethod), () => '');
}

/// Reads a v2 configuration (`EntryConfigv2`) into the DTO classes. Member names are case-insensitive, as Jayrock's are.
KprpcEntryConfiguration kprpcConfigurationFromV2Json(Map<String, dynamic> json) {
  final reader = KprpcJsonReader('EntryConfigv2', json);
  final fields = reader.objectList('fields', Field.fromJson);
  return KprpcEntryConfiguration(
    altUrls: reader.stringList('altUrls'),
    httpRealm: reader.string('httpRealm'),
    // An empty list is the same as no list: kdbx.dart writes `[]` where KeePassRPC writes nothing (golden updateentry-06)
    authenticationMethods: _nonEmptyStrings(reader.stringList('authenticationMethods')),
    behaviour: reader.enumValue('behaviour', EntryAutomationBehaviour.values),
    matcherConfigs: reader.objectList('matcherConfigs', EntryMatcherConfig.fromJson),
    fields: fields?.map(_withDefaultFieldMatcherType).toList(),
  );
}

List<String>? _nonEmptyStrings(List<String>? values) => (values == null || values.isEmpty) ? null : values;

/// A field matcher without a `matcherType` is a custom matcher. Custom is the first member of KeePassRPC's enum, which is
/// the value a missing member deserialises to. kdbx.dart does not write the default, so stored configurations lack it
/// (goldens addentry-01 and updateentry-01 to 05 show `"matcherType":"Custom"`).
Field _withDefaultFieldMatcherType(Field field) {
  final matchers = field.matcherConfigs;
  if (matchers == null || matchers.every((m) => m.matcherType != null)) return field;
  return Field(
    uuid: field.uuid,
    name: field.name,
    valuePath: field.valuePath,
    value: field.value,
    page: field.page,
    type: field.type,
    placeholderHandling: field.placeholderHandling,
    matcherConfigs: [
      for (final m in matchers)
        m.matcherType == null
            ? FieldMatcherConfig(
                matcherType: FieldMatcherType.custom,
                customMatcher: m.customMatcher,
                weight: m.weight,
                actionOnMatch: m.actionOnMatch,
              )
            : m,
    ],
  );
}

// ---- The v1 configuration and its conversion (EntryConfigv1.cs) -------------------------------------------------------

/// The FormFieldType enum (`Models/Shared/FormFieldType.cs`). Its first member is the default when a v1 field has no
/// `Type`, as in C#.
enum _FormFieldType { radio, username, text, password, select, checkbox }

class _LegacyFormField {
  const _LegacyFormField({
    this.name,
    this.displayName,
    this.value,
    this.type = _FormFieldType.radio,
    this.id,
    this.page = 0,
    this.placeholderHandling = PlaceholderHandling.defaultHandling,
  });

  final String? name;
  final String? displayName;
  final String? value;
  final _FormFieldType type;
  final String? id;
  final int page;
  final PlaceholderHandling placeholderHandling;
}

class _LegacyConfig {
  const _LegacyConfig({
    this.alwaysAutoFill = false,
    this.neverAutoFill = false,
    this.alwaysAutoSubmit = false,
    this.neverAutoSubmit = false,
    this.hide = false,
    this.blockHostnameOnlyMatch = false,
    this.blockDomainOnlyMatch = false,
    this.httpRealm,
    this.altUrls,
    this.formFieldList,
  });

  /// `EntryConfigv1(MatchAccuracyMethod)`: the flags the database default sets.
  factory _LegacyConfig.defaultFor(KprpcUrlMatchMethod method) {
    return _LegacyConfig(
      blockHostnameOnlyMatch: method == KprpcUrlMatchMethod.exact,
      blockDomainOnlyMatch: method == KprpcUrlMatchMethod.hostname,
    );
  }

  final bool alwaysAutoFill;
  final bool neverAutoFill;
  final bool alwaysAutoSubmit;
  final bool neverAutoSubmit;
  final bool hide;
  final bool blockHostnameOnlyMatch;
  final bool blockDomainOnlyMatch;
  final String? httpRealm;
  final List<String>? altUrls;
  final List<_LegacyFormField>? formFieldList;
}

/// Reads a v1 configuration. Member names are case-insensitive. A value of the wrong type is a [FormatException],
/// which makes the configuration unreadable, as Jayrock's import does.
_LegacyConfig _legacyFromJson(Map<String, dynamic> json) {
  final members = _CaseInsensitive(json);
  bool flag(String name) => members.get(name) == true;
  return _LegacyConfig(
    alwaysAutoFill: flag('alwaysAutoFill'),
    neverAutoFill: flag('neverAutoFill'),
    alwaysAutoSubmit: flag('alwaysAutoSubmit'),
    neverAutoSubmit: flag('neverAutoSubmit'),
    hide: flag('hide'),
    blockHostnameOnlyMatch: flag('blockHostnameOnlyMatch'),
    blockDomainOnlyMatch: flag('blockDomainOnlyMatch'),
    httpRealm: _optionalString(members.get('HTTPRealm'), 'HTTPRealm'),
    altUrls: _optionalStrings(members.get('AltURLs'), 'AltURLs'),
    formFieldList: _formFieldList(members.get('FormFieldList')),
  );
}

List<_LegacyFormField>? _formFieldList(Object? value) {
  if (value == null) return null;
  if (value is! List) throw const FormatException('FormFieldList must be an array');
  return [for (final item in value) _formFieldFromJson(item)];
}

_LegacyFormField _formFieldFromJson(Object? item) {
  if (item is! Map<String, dynamic>) throw const FormatException('FormField must be an object');
  final members = _CaseInsensitive(item);
  return _LegacyFormField(
    name: _optionalString(members.get('Name'), 'Name'),
    displayName: _optionalString(members.get('DisplayName'), 'DisplayName'),
    value: _optionalString(members.get('Value'), 'Value'),
    type: _formFieldTypeFromName(members.get('Type')),
    id: _optionalString(members.get('Id'), 'Id'),
    page: _optionalInt(members.get('Page')) ?? 0,
    placeholderHandling: _placeholderFromName(members.get('PlaceholderHandling')),
  );
}

_FormFieldType _formFieldTypeFromName(Object? value) {
  if (value == null) return _FormFieldType.radio;
  switch (value) {
    case 'FFTradio':
      return _FormFieldType.radio;
    case 'FFTusername':
      return _FormFieldType.username;
    case 'FFTtext':
      return _FormFieldType.text;
    case 'FFTpassword':
      return _FormFieldType.password;
    case 'FFTselect':
      return _FormFieldType.select;
    case 'FFTcheckbox':
      return _FormFieldType.checkbox;
  }
  throw const FormatException('FormFieldType is not a known name');
}

PlaceholderHandling _placeholderFromName(Object? value) {
  if (value == null) return PlaceholderHandling.defaultHandling;
  for (final candidate in PlaceholderHandling.values) {
    if (candidate.wire == value) return candidate;
  }
  throw const FormatException('PlaceholderHandling is not a known name');
}

/// `EntryConfigv1.ConvertToV2`.
KprpcEntryConfiguration _convertToV2(_LegacyConfig v1, KprpcUuidGenerator uuid) {
  final EntryAutomationBehaviour? behaviour;
  if (v1.neverAutoFill) {
    behaviour = EntryAutomationBehaviour.neverAutoFillNeverAutoSubmit;
  } else if (v1.alwaysAutoSubmit) {
    behaviour = EntryAutomationBehaviour.alwaysAutoFillAlwaysAutoSubmit;
  } else if (v1.alwaysAutoFill && v1.neverAutoSubmit) {
    behaviour = EntryAutomationBehaviour.alwaysAutoFillNeverAutoSubmit;
  } else if (v1.neverAutoSubmit) {
    behaviour = EntryAutomationBehaviour.neverAutoSubmit;
  } else if (v1.alwaysAutoFill) {
    behaviour = EntryAutomationBehaviour.alwaysAutoFill;
  } else {
    behaviour = null;
  }

  final urlMethod = _urlMatchMethodFromFlags(v1);
  final matchers = [EntryMatcherConfig(matcherType: EntryMatcherType.url, urlMatchMethod: urlMethod)];
  if (v1.hide) matchers.add(EntryMatcherConfig(matcherType: EntryMatcherType.hide));

  final realm = v1.httpRealm;
  return KprpcEntryConfiguration(
    altUrls: v1.altUrls,
    httpRealm: (realm == null || realm.isEmpty) ? null : realm,
    authenticationMethods: const ['password'],
    behaviour: behaviour,
    matcherConfigs: matchers,
    fields: _convertFields(v1.formFieldList, uuid),
  );
}

/// `GetMatchAccuracyMethod(true)`: Exact, Hostname, or null (read as Domain). KeePassRPC checks the Exact flag first.
MatchAccuracyMethod? _urlMatchMethodFromFlags(_LegacyConfig v1) {
  if (v1.blockHostnameOnlyMatch) return MatchAccuracyMethod.exact;
  if (v1.blockDomainOnlyMatch) return MatchAccuracyMethod.hostname;
  return null;
}

/// `EntryConfigv1.ConvertFields`. Username and password fields come first, in the order of the v1 list, then the
/// default username and password fields when the list has none.
List<Field> _convertFields(List<_LegacyFormField>? formFields, KprpcUuidGenerator uuid) {
  final fields = <Field>[];
  var usernameFound = false;
  var passwordFound = false;
  for (final ff in formFields ?? const <_LegacyFormField>[]) {
    if (ff.value == '{USERNAME}') {
      usernameFound = true;
      final matcher = _isEmpty(ff.id) && _isEmpty(ff.name)
          ? FieldMatcherConfig(matcherType: FieldMatcherType.usernameDefaultHeuristic)
          : _singleClientMatch(ff.id, ff.name, 'text');
      fields.add(
        Field(
          page: max(ff.page, 1),
          valuePath: 'UserName',
          uuid: uuid(),
          type: FieldType.text,
          matcherConfigs: [matcher],
          placeholderHandling: _placeholderOrNull(ff.placeholderHandling),
        ),
      );
    } else if (ff.value == '{PASSWORD}') {
      passwordFound = true;
      final matcher = _isEmpty(ff.id) && _isEmpty(ff.name)
          ? FieldMatcherConfig(matcherType: FieldMatcherType.passwordDefaultHeuristic)
          : _singleClientMatch(ff.id, ff.name, 'password');
      fields.add(
        Field(
          page: max(ff.page, 1),
          valuePath: 'Password',
          uuid: uuid(),
          type: FieldType.password,
          matcherConfigs: [matcher],
          placeholderHandling: _placeholderOrNull(ff.placeholderHandling),
        ),
      );
    } else {
      final matcher = _singleClientMatch(ff.id, ff.name, _htmlTypeOf(ff.type));
      final newUniqueId = uuid();
      final displayName = ff.displayName;
      fields.add(
        Field(
          name: (displayName != null && displayName.trim().isNotEmpty) ? displayName : newUniqueId,
          page: max(ff.page, 1),
          valuePath: '.',
          uuid: newUniqueId,
          type: _fieldTypeOf(ff.type),
          matcherConfigs: [matcher],
          value: ff.value,
          placeholderHandling: _placeholderOrNull(ff.placeholderHandling),
        ),
      );
    }
  }
  if (!usernameFound) {
    fields.add(
      Field(
        valuePath: 'UserName',
        uuid: uuid(),
        type: FieldType.text,
        matcherConfigs: [FieldMatcherConfig(matcherType: FieldMatcherType.usernameDefaultHeuristic)],
      ),
    );
  }
  if (!passwordFound) {
    fields.add(
      Field(
        valuePath: 'Password',
        uuid: uuid(),
        type: FieldType.password,
        matcherConfigs: [FieldMatcherConfig(matcherType: FieldMatcherType.passwordDefaultHeuristic)],
      ),
    );
  }
  return fields;
}

PlaceholderHandling? _placeholderOrNull(PlaceholderHandling handling) {
  return handling == PlaceholderHandling.defaultHandling ? null : handling;
}

/// `FieldMatcherConfig.ForSingleClientMatch(id, name, htmlType)`: empty values give empty arrays, not nulls.
FieldMatcherConfig _singleClientMatch(String? id, String? name, String htmlType) {
  return FieldMatcherConfig(
    customMatcher: FieldMatcher(
      ids: _isEmpty(id) ? <String>[] : [id!],
      names: _isEmpty(name) ? <String>[] : [name!],
      types: [htmlType],
      queries: <String>[],
    ),
  );
}

/// `FormFieldType` to the HTML type (`Utilities.FormFieldTypeToHtmlType`).
String _htmlTypeOf(_FormFieldType type) {
  switch (type) {
    case _FormFieldType.password:
      return 'password';
    case _FormFieldType.select:
      return 'select-one';
    case _FormFieldType.radio:
      return 'radio';
    case _FormFieldType.checkbox:
      return 'checkbox';
    case _FormFieldType.username:
    case _FormFieldType.text:
      return 'text';
  }
}

/// `FormFieldType` to `FieldType` (`Utilities.FormFieldTypeToFieldType`).
FieldType _fieldTypeOf(_FormFieldType type) {
  switch (type) {
    case _FormFieldType.password:
      return FieldType.password;
    case _FormFieldType.select:
    case _FormFieldType.radio:
      return FieldType.existing;
    case _FormFieldType.checkbox:
      return FieldType.toggle;
    case _FormFieldType.username:
    case _FormFieldType.text:
      return FieldType.text;
  }
}

// ---- JSON helpers --------------------------------------------------------------------------------------------------

bool _isEmpty(String? value) => value == null || value.isEmpty;

Map<String, dynamic> _objectOf(Object? decoded, String typeName) {
  if (decoded is Map<String, dynamic>) return decoded;
  throw FormatException('$typeName must be an object');
}

String? _optionalString(Object? value, String name) {
  if (value == null) return null;
  if (value is String) return value;
  throw FormatException('$name must be a string');
}

List<String>? _optionalStrings(Object? value, String name) {
  if (value == null) return null;
  if (value is! List) throw FormatException('$name must be an array of strings');
  return [
    for (final item in value)
      if (item is String) item else throw FormatException('$name must be an array of strings'),
  ];
}

int? _optionalInt(Object? value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is double && value == value.truncateToDouble()) return value.toInt();
  throw const FormatException('Page must be an integer');
}

/// Reads JSON members by name, ignoring case, as Jayrock does. The first member with a name wins.
class _CaseInsensitive {
  _CaseInsensitive(Map<String, dynamic> json) {
    for (final entry in json.entries) {
      _members.putIfAbsent(entry.key.toLowerCase(), () => entry.value);
    }
  }

  final Map<String, Object?> _members = {};

  Object? get(String name) => _members[name.toLowerCase()];
}
