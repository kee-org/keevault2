/// Backups of generated passwords, as KeePassRPC stores them (`KeePassRPCService.AddPasswordBackupLogin`).
///
/// When the vault's "Backup generated passwords" setting is on, a password that the user has used is stored in a
/// hidden entry of the "Generated password backups" group, so that it is not lost when the user never gets to save an
/// entry for the site it was made for. A password counts as used when the Kee extension asks for its backup
/// (`BackupGeneratedPassword`, or the older `GeneratePassword` methods, which store it at once as KeePassRPC does) or
/// when it is copied from the app's own password generator. A password generated while editing an entry is never
/// backed up: it is saved in that entry.
///
/// Plain Dart (no Flutter, no `dart:io`), so it works on every platform including the web. The password is never
/// logged.
library;

import 'package:clock/clock.dart';
import 'package:collection/collection.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/vault_settings/synced_setting.dart';

/// Where a backed up password came from. It decides the explanation in the backup entry's notes.
enum GeneratedPasswordSource {
  /// Generated for the Kee browser extension
  kee,

  /// Copied from the app's own password generator
  generator,
}

class GeneratedPasswordBackups {
  GeneratedPasswordBackups._();

  /// The name of the group that a new backup group gets
  static const groupName = 'Generated password backups';

  /// The uuid of KeePassRPC's backup group ("Kee Generated Password Backups", ea9ff2ed-0512-4747-b63e-afa515a30430).
  /// A vault that already has it (for example one that came from KeePass) keeps its backups there.
  ///
  /// It is never given to a new group: if the group was deleted permanently, its uuid is in the vault's deleted
  /// objects, and other devices would drop a new group with the same uuid when they merge.
  static const keePassRpcGroupUuid = KdbxUuid('6p/y7QUSR0e2Pq+lFaMEMA==');

  /// The Meta custom data key of the setting. It is a key of its own rather than part of `KeeVault.Config`, so that it
  /// merges on its own: changing a member of that value (the Kee browser extension's settings, for example) rewrites
  /// all of it with a new modification time, and a device that did so after this setting was changed elsewhere would
  /// undo the change when they merge. The value is `true` or `false`; anything else, or no value, is off.
  static const settingKey = 'KeeVault.BackupGeneratedPasswords';

  static final _setting = SyncedSetting<bool>(
    key: settingKey,
    defaultValue: false,
    encode: (enabled) => enabled ? 'true' : 'false',
    decode: (stored) => switch (stored) {
      'true' => true,
      'false' => false,
      _ => null,
    },
  );

  /// Whether the vault's "Backup generated passwords" setting is on. Off unless the vault says otherwise.
  static bool isEnabled(KdbxFile file) => _setting.read(file);

  /// Writes the setting, and bumps `SettingsChanged` as the browser settings setter does, so that the change merges to
  /// other devices from KDBX files that do not store a modification time for custom data. Does nothing when the stored
  /// value already reads as [enabled]. Returns whether it wrote anything. Does not save.
  static bool setEnabled(KdbxFile file, bool enabled) => _setting.write(file, enabled);

  /// The group that backups go into, which is made when there is none (directly below the root group). The first that
  /// is found, outside the bin:
  ///
  /// 1. the group with KeePassRPC's uuid ([keePassRpcGroupUuid]), wherever it is and whatever it is called;
  /// 2. a group called [groupName] directly below the root group;
  /// 3. a group called [groupName] anywhere else.
  ///
  /// A group in the bin is never used, so deleting the group starts a new one. Two devices that both make the group
  /// before they sync end up with two groups of the same name; nothing is lost.
  static KdbxGroup groupFor(KdbxFile file) => findGroup(file) ?? _createGroup(file);

  /// The group that [groupFor] would use, or null when it would make one
  static KdbxGroup? findGroup(KdbxFile file) {
    final root = file.body.rootGroup;
    final live = root.getAllGroups(enterRecycleBin: false).values.where((g) => g != root).toList();
    return live.firstWhereOrNull((g) => g.uuid == keePassRpcGroupUuid) ??
        root.groups.values.firstWhereOrNull((g) => _isNamed(g) && live.contains(g)) ??
        live.firstWhereOrNull(_isNamed);
  }

  static bool _isNamed(KdbxGroup group) => group.name.get() == groupName;

  static KdbxGroup _createGroup(KdbxFile file) => file.createGroup(parent: file.body.rootGroup, name: groupName);

  /// Adds a backup entry of [password] to [groupFor]'s group and returns it, whatever the setting says (the callers
  /// check [isEnabled]). [url] is the address of the page the password was generated for, if known. Does nothing and
  /// returns null for an empty password, as KeePassRPC does.
  ///
  /// The entry is hidden from Kee and from autofill (a Hide matcher, as KeePassRPC sets), with a Hostname URL matcher
  /// in case the user removes the Hide matcher. Does not save.
  static KdbxEntry? add(
    KdbxFile file, {
    required String password,
    String url = '',
    required GeneratedPasswordSource source,
  }) {
    if (password.isEmpty) return null;
    final group = groupFor(file);
    final entry = KdbxEntry.create(file, group);
    entry.setString(KdbxKeyCommon.TITLE, PlainValue('Generated password at ${_timestamp(clock.now())}'));
    entry.setString(KdbxKeyCommon.PASSWORD, ProtectedValue.fromString(password));
    if (url.isNotEmpty) entry.setString(KdbxKeyCommon.URL, PlainValue(url));
    entry.setString(KdbxKeyCommon.NOTES, PlainValue(notesFor(source)));
    // The default fields (UserName and Password) and authentication method come from KeePassRPC's default config
    entry.browserSettings = BrowserEntrySettings.defaultFor(MatchAccuracy.Hostname)
      ..matcherConfigs = [
        EntryMatcherConfig.forDefaultUrlMatchBehaviour(MatchAccuracy.Hostname),
        EntryMatcherConfig(matcherType: EntryMatcherType.Hide),
      ];
    group.addEntry(entry);
    return entry;
  }

  /// The explanation in a backup entry's notes
  static String notesFor(GeneratedPasswordSource source) {
    final what = switch (source) {
      GeneratedPasswordSource.kee => 'This entry is a backup of a password that Kee Vault generated for Kee.',
      GeneratedPasswordSource.generator => 'This entry is a backup of a password copied from the password generator.',
    };
    return '$what It is not visible to Kee or to autofill. You can edit it to make it visible but we recommend '
        'instead saving a new entry after you next sign in to the website. You can delete this backup when you are '
        'sure that you can sign in to the website correctly using your new password.';
  }

  /// Local time, to the second, as `2026-11-17 20:44:17`
  static String _timestamp(DateTime time) {
    final t = time.toLocal();
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
  }
}
