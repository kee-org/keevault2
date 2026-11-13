import 'package:keevault/kprpc/dto/enums.dart';
import 'package:keevault/kprpc/dto/field_matcher.dart';
import 'package:keevault/kprpc/dto/json_support.dart';

/// `Models/Shared/Field.cs`. A field of an entry: where its value comes from and how the browser finds its form field.
class Field implements KprpcJsonObject {
  Field({
    this.uuid,
    this.name,
    this.valuePath,
    this.value,
    this.page = 1,
    this.type = FieldType.text,
    this.placeholderHandling,
    this.matcherConfigs,
  });

  factory Field.fromJson(Map<String, dynamic> json) => Field.fromReader(KprpcJsonReader('Field', json));

  factory Field.fromReader(KprpcJsonReader reader) => Field(
    uuid: reader.string('uuid'),
    name: reader.string('name'),
    valuePath: reader.string('valuePath'),
    value: reader.string('value'),
    page: reader.integer('page') ?? 1,
    type: reader.enumValue('type', FieldType.values) ?? FieldType.text,
    placeholderHandling: reader.enumValue('placeholderHandling', PlaceholderHandling.values),
    matcherConfigs: reader.objectList('matcherConfigs', FieldMatcherConfig.fromJson),
  );

  /// The field's identifier. KeePassRPC's C# comment says base64, but the browser treats it as an opaque string.
  final String? uuid;

  /// Display name, not the form field's name attribute.
  final String? name;

  /// Where the value comes from: `UserName`, `Password`, another KeePass string key, or `.` for [value].
  final String? valuePath;

  /// The literal value, sent only when [valuePath] is `.`.
  final String? value;

  /// Fields with several positive page numbers are treated as separate logins (for example a two-step login).
  final int page;

  final FieldType type;

  /// Null means the default, which is omitted on export.
  final PlaceholderHandling? placeholderHandling;

  final List<FieldMatcherConfig>? matcherConfigs;

  Map<String, Object?> get _members => {
    'uuid': uuid,
    'name': name,
    'valuePath': valuePath,
    'value': value,
    'page': page,
    'type': type.wire,
    'placeholderHandling': placeholderHandling?.wire,
    'matcherConfigs': kprpcJsonList(matcherConfigs),
  };

  @override
  Map<String, dynamic> toJson() => kprpcJsonMap(_members);
}

/// `Models/Shared/ResolvedField.cs`. A field sent with its value resolved (placeholders expanded by the server).
class ResolvedField extends Field {
  ResolvedField({
    super.uuid,
    super.name,
    super.valuePath,
    super.value,
    super.page = 1,
    super.type = FieldType.text,
    super.placeholderHandling,
    super.matcherConfigs,
    this.resolvedValue,
  });

  factory ResolvedField.fromJson(Map<String, dynamic> json) {
    final reader = KprpcJsonReader('ResolvedField', json);
    return ResolvedField(
      uuid: reader.string('uuid'),
      name: reader.string('name'),
      valuePath: reader.string('valuePath'),
      value: reader.string('value'),
      page: reader.integer('page') ?? 1,
      type: reader.enumValue('type', FieldType.values) ?? FieldType.text,
      placeholderHandling: reader.enumValue('placeholderHandling', PlaceholderHandling.values),
      matcherConfigs: reader.objectList('matcherConfigs', FieldMatcherConfig.fromJson),
      resolvedValue: reader.string('resolvedValue'),
    );
  }

  final String? resolvedValue;

  @override
  Map<String, dynamic> toJson() => kprpcJsonMap({..._members, 'resolvedValue': resolvedValue});
}
