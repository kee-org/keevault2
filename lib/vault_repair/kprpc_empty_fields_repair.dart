import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:kdbx/kdbx.dart';

import 'entry_repair.dart';

/// Entry custom data holding the v2 Kee browser configuration (`KeePassRPC` `GetKPRPCConfigNormalised` reads it first).
const kprpcJsonKey = 'KPRPC JSON';

// Cheap pre-filters on the stored JSON text. They only skip work: JSON written with other spacing falls through to the
// parsed check, so a miss here is never a wrong answer.
const _userNameField = '"valuePath":"UserName"';
const _passwordField = '"valuePath":"Password"';

/// Parses the v2 configuration of [entry] exactly as [KdbxEntry.repairBrowserSettings] will write it back, or returns
/// null when it cannot be read. An unreadable configuration is left alone: KeePassRPC falls back to the v1 string.
BrowserEntrySettings? _readableSettings(String json) {
  try {
    return BrowserEntrySettings.fromJson(json, minimumMatchAccuracy: MatchAccuracy.Domain);
  } on Object {
    return null;
  }
}

bool _hasField(BrowserEntrySettings settings, String valuePath) =>
    (settings.fields ?? const <Field>[]).any((f) => f.valuePath == valuePath);

/// The UserName or Password field's deterministic uuid: the same entry and field give the same uuid on every device.
/// Same format as kdbx.dart's `GuidService` (16 random bytes, base64).
String _deterministicFieldUuid(String entryUuid, String valuePath) {
  final digest = sha256.convert(utf8.encode('$entryUuid:$valuePath')).bytes;
  return base64.encode(digest.sublist(0, 16));
}

/// An entry whose v2 configuration has no UserName or Password field (`"fields":[]`), so the Kee addon has nothing to
/// fill. Written by older Kee Vault versions. The repair adds the same two default fields KeePassRPC adds for an entry
/// without a configuration (`BrowserEntrySettingsV1.convertFields`).
///
/// A configuration with exactly one of the two fields is deliberately left alone: KeePassRPC stores only the fields the
/// Kee addon sends, so an entry saved from a form with only a password (or only a username) field legitimately has one
/// of them, and KeePassRPC's own UI does not allow deleting either field.
class KprpcEmptyFieldsRepair implements EntryRepair {
  @override
  String get id => 'kprpc-empty-fields';

  @override
  bool needsRepair(KdbxEntry entry) {
    final json = entry.getCustomData(kprpcJsonKey);
    if (json == null || json.isEmpty) return false; // no v2 configuration: KeePassRPC's default, which is fine
    if (json.contains(_userNameField) || json.contains(_passwordField)) return false;

    // Confirmation for the candidates only.
    final settings = _readableSettings(json);
    if (settings == null) return false;
    if (_hasField(settings, 'UserName') || _hasField(settings, 'Password')) return false;

    // An entry with no credentials at all has nothing to fill, so there is nothing to repair.
    return _hasText(entry, KdbxKeyCommon.USER_NAME) || _hasText(entry, KdbxKeyCommon.PASSWORD);
  }

  @override
  void repair(KdbxEntry entry) {
    final settings = _readableSettings(entry.getCustomData(kprpcJsonKey)!)!;
    final entryUuid = entry.uuid.uuid;
    final fields = [
      ...?settings.fields,
      Field(
        valuePath: 'UserName',
        uuid: _deterministicFieldUuid(entryUuid, 'UserName'),
        type: FieldType.Text,
        matcherConfigs: [FieldMatcherConfig(matcherType: FieldMatcherType.UsernameDefaultHeuristic)],
      ),
      Field(
        valuePath: 'Password',
        uuid: _deterministicFieldUuid(entryUuid, 'Password'),
        type: FieldType.Password,
        matcherConfigs: [FieldMatcherConfig(matcherType: FieldMatcherType.PasswordDefaultHeuristic)],
      ),
    ];
    entry.repairBrowserSettings(settings.copyWith(fields: fields));
  }
}

bool _hasText(KdbxEntry entry, KdbxKey key) => (entry.getString(key)?.getText() ?? '').isNotEmpty;
