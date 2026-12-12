// Builds the marketing demo vault (the one both Kee Vault's and the Kee add-on's screenshots show) from
// the canonical demo_data.json in the kee-marketing repository. Pure Dart, so it runs under `dart run` (see
// make_demo_vault.dart) and inside `flutter test` (test/marketing_demo_vault_test.dart, the screenshot renderer).
//
// Everything that would otherwise vary is fixed: every time comes from `fixedClock` (kdbx.dart reads the clock
// through package:clock), every UUID is derived from the entry or group id / path, and the key derivation salt is
// a constant. Only the encryption IVs and the master seed are random, as for any KDBX file, so the bytes differ
// between builds while the decrypted content does not.
import 'dart:convert';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:crypto/crypto.dart';
import 'package:kdbx/kdbx.dart';
// Not exported by kdbx.dart: the same internal imports lib/colors.dart uses.
import 'package:kdbx/src/kdbx_object.dart' show KdbxObjectInternal;
import 'package:kdbx/src/kdbx_xml.dart' show KdbxColor;
import 'package:keevault/argon2_params.dart';

/// The master password of the marketing vault. It is a fixed, public value: the vault holds only fictional data.
const demoVaultPassword = 'marketing';

/// Builds the vault described by [json] (the parsed demo_data.json) as a KDBX 4.1 file.
///
/// Throws [FormatException] for input that does not follow the schema (unknown group, duplicate id, icon out of
/// range, a group named "Imported ...").
Future<Uint8List> buildDemoVault(Map<String, dynamic> json, {String password = demoVaultPassword}) {
  final vaultName = _string(json, 'vaultName');
  final fixedClock = DateTime.parse(_string(json, 'fixedClock')).toUtc();
  final groupsByPath = <String, KdbxGroup>{};
  final groupSpecs = _groupSpecs(json['groups'], '');
  final entrySpecs = _entrySpecs(json['entries'], _groupPaths(groupSpecs));

  return withClock(Clock.fixed(fixedClock), () async {
    final format = KdbxFormat();
    final file = format.create(
      Credentials(ProtectedValue.fromString(password)),
      vaultName,
      generator: 'Kee Vault marketing demo',
      header: _header(),
    );
    final root = file.body.rootGroup;
    root.forceSetUuid(_uuid('root:$vaultName'));
    root.icon.set(KdbxIcon.Folder);

    void addGroups(KdbxGroup parent, List<_GroupSpec> specs) {
      for (final spec in specs) {
        final group = file.createGroup(parent: parent, name: spec.name);
        group.forceSetUuid(_uuid('group:${spec.path}'));
        group.icon.set(KdbxIcon.values[spec.icon]);
        groupsByPath[spec.path] = group;
        addGroups(group, spec.children);
      }
    }

    addGroups(root, groupSpecs);

    for (final spec in entrySpecs) {
      final group = groupsByPath[spec.group]!;
      final entry = KdbxEntry.create(file, group);
      group.addEntry(entry);
      entry.forceSetUuid(_uuid('entry:${spec.id}'));
      entry.icon.set(KdbxIcon.values[spec.icon]);
      entry.setString(KdbxKeyCommon.TITLE, PlainValue(spec.title));
      entry.setString(KdbxKeyCommon.USER_NAME, PlainValue(spec.username));
      entry.setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString(spec.password));
      if (spec.urls.isNotEmpty) {
        entry.setString(KdbxKeyCommon.URL, PlainValue(spec.urls.first));
      }
      if (spec.notes != null) {
        entry.setString(KdbxKeyCommon.NOTES, PlainValue(spec.notes!));
      }
      if (spec.totp != null) {
        entry.setString(KdbxKeyCommon.OTP, ProtectedValue.fromString(spec.totp!));
      }
      if (spec.colour != null) {
        entry.backgroundColor.set(KdbxColor.parse(_entryHexColors[spec.colour]!));
      }
      // The Kee configuration (KPRPC JSON custom data, written the way the app's own writer does). The secondary
      // URLs of the entry are its altUrls; the main URL is the entry's URL field.
      final settings = BrowserEntrySettings.defaultFor(
        file.body.meta.browserSettings.defaultMatchAccuracy,
        guidService: _FixedGuids('kprpc:${spec.id}'),
      );
      settings.includeUrls = [for (final url in spec.urls.skip(1)) url];
      entry.browserSettings = settings;
      if (spec.tags.isNotEmpty) {
        entry.tags.set(spec.tags);
      }
      for (final attachment in spec.attachments) {
        entry.createBinary(
          isProtected: false,
          name: attachment.name,
          bytes: Uint8List.fromList(utf8.encode(attachment.text)),
        );
      }
    }

    return format.save(file);
  });
}

/// The key derivation the app gives a password of low strength, which its Vault settings screen shows as a "High"
/// security boost (Argon2BoostLevel is the inverse of the password strength). The marketing `security` scene shows
/// that screen, so the cheapest parameters ("Very low") would send the wrong message. The salt is a constant so that
/// the derived key is reproducible.
KdbxHeader _header() {
  final params = Argon2Params.forStrength(Argon2StrengthCategory.low);
  final salt = Uint8List.fromList(sha256.convert(utf8.encode('kee-vault-marketing-demo-kdf')).bytes);
  assert(salt.length == params.saltLength);
  return KdbxHeader.createV4_1()..writeKdfParameters(
    VarDictionary([
      KdfField.uuid.item(KeyEncrypterKdf.kdfUuidForType(KdfType.Argon2d).toBytes()),
      KdfField.salt.item(salt),
      KdfField.parallelism.item(params.parallelism),
      KdfField.iterations.item(params.iterations),
      KdfField.memory.item(params.memory),
      KdfField.version.item(params.version),
    ]),
  );
}

KdbxUuid _uuid(String key) {
  final digest = sha256.convert(utf8.encode('kee-vault-marketing-demo:$key')).bytes;
  return KdbxUuid.fromBytes(Uint8List.fromList(digest.sublist(0, 16)));
}

List<_GroupSpec> _groupSpecs(Object? raw, String prefix) {
  return [
    for (final item in _list(raw, 'groups'))
      () {
        final map = _map(item, 'group');
        final name = _string(map, 'name');
        if (name.isEmpty || name.startsWith('Imported')) {
          throw FormatException('Invalid group name "$name"');
        }
        final path = prefix.isEmpty ? name : '$prefix/$name';
        return _GroupSpec(name, path, _icon(map, 'icon'), _groupSpecs(map['children'] ?? const [], path));
      }(),
  ];
}

Set<String> _groupPaths(List<_GroupSpec> specs) => {
  for (final s in specs) ...{s.path, ..._groupPaths(s.children)},
};

List<_EntrySpec> _entrySpecs(Object? raw, Set<String> groupPaths) {
  final specs = <_EntrySpec>[];
  final ids = <String>{};
  for (final item in _list(raw, 'entries')) {
    final map = _map(item, 'entry');
    final id = _string(map, 'id');
    if (!RegExp(r'^[a-z0-9-]+$').hasMatch(id)) {
      throw FormatException('Entry id "$id" must be a lowercase slug');
    }
    if (!ids.add(id)) {
      throw FormatException('Duplicate entry id "$id"');
    }
    final group = _string(map, 'group');
    if (!groupPaths.contains(group)) {
      throw FormatException('Entry "$id" refers to unknown group "$group"');
    }
    final icon = _icon(map, 'icon');
    final urls = [for (final u in _list(map['urls'] ?? const [], 'urls')) u as String];
    final tags = [for (final t in _list(map['tags'] ?? const [], 'tags')) t as String];
    final attachments = [
      for (final a in _list(map['attachments'] ?? const [], 'attachments'))
        _Attachment(_string(_map(a, 'attachment'), 'name'), _string(a as Map<String, dynamic>, 'text')),
    ];
    specs.add(
      _EntrySpec(
        id: id,
        group: group,
        title: _string(map, 'title'),
        username: _string(map, 'username'),
        password: _string(map, 'password'),
        urls: urls,
        notes: map['notes'] as String?,
        icon: icon,
        colour: _colour(map),
        tags: tags,
        totp: map['totp'] as String?,
        attachments: attachments,
      ),
    );
  }
  return specs;
}

String _string(Map<String, dynamic> map, String key) {
  final value = map[key];
  if (value is! String) {
    throw FormatException('"$key" must be a string');
  }
  return value;
}

/// A KeePass standard icon, by its name in the kdbx.dart `KdbxIcon` enum (e.g. "EMail"). Returns its index.
int _icon(Map<String, dynamic> map, String key) {
  final name = _string(map, key);
  final icon = KdbxIcon.values.where((i) => i.name == name).firstOrNull;
  if (icon == null) {
    throw FormatException('"$key" is not a KeePass standard icon name: "$name"');
  }
  return icon.index;
}

/// The six entry colours. Copied from `entryHexColors` in lib/colors.dart, which cannot be imported here: that file
/// imports material_ui, and this builder must run with `dart run`. Keep the two in step.
const _entryHexColors = {
  'yellow': 'cfcf00',
  'green': '00ff00',
  'red': 'ff0000',
  'orange': 'ff8800',
  'blue': '0000ff',
  'violet': 'ff00ff',
};

String? _colour(Map<String, dynamic> map) {
  final name = map['colour'];
  if (name == null) return null;
  if (name is! String || !_entryHexColors.containsKey(name)) {
    throw FormatException('"colour" must be one of ${_entryHexColors.keys.join(', ')}');
  }
  return name;
}

/// Deterministic stand-in for the random GUIDs kdbx.dart gives its field ids in the KPRPC JSON.
class _FixedGuids implements IGuidService {
  _FixedGuids(this.seed);
  final String seed;
  int _next = 0;

  @override
  String newGuidAsBase64() {
    final digest = sha256.convert(utf8.encode('$seed:${_next++}')).bytes;
    return base64.encode(digest.sublist(0, 16));
  }
}

List<dynamic> _list(Object? value, String what) {
  if (value is! List) {
    throw FormatException('$what must be a list');
  }
  return value;
}

Map<String, dynamic> _map(Object? value, String what) {
  if (value is! Map<String, dynamic>) {
    throw FormatException('each $what must be an object');
  }
  return value;
}

class _GroupSpec {
  _GroupSpec(this.name, this.path, this.icon, this.children);
  final String name;
  final String path;
  final int icon;
  final List<_GroupSpec> children;
}

class _Attachment {
  _Attachment(this.name, this.text);
  final String name;
  final String text;
}

class _EntrySpec {
  _EntrySpec({
    required this.id,
    required this.group,
    required this.title,
    required this.username,
    required this.password,
    required this.urls,
    required this.notes,
    required this.icon,
    required this.colour,
    required this.tags,
    required this.totp,
    required this.attachments,
  });
  final String id;
  final String group;
  final String title;
  final String username;
  final String password;
  final List<String> urls;
  final String? notes;
  final int icon;
  final String? colour;
  final List<String> tags;
  final String? totp;
  final List<_Attachment> attachments;
}
