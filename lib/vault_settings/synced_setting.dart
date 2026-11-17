/// A typed setting that is stored in a vault's Meta custom data under a key of its own, so that it is shared by every
/// device and client that uses the vault.
///
/// Plain Dart (no Flutter, no `dart:io`), so it works on every platform including the web.
library;

import 'package:clock/clock.dart';
import 'package:kdbx/kdbx.dart';

/// One setting stored in the Meta custom data of a KDBX file, as a plain string under [key].
///
/// Each setting has its own custom data item with its own modification time, and a merge of two files keeps the item
/// with the later modification time, for each key separately. That is the reason to give a setting a key of its own
/// instead of a member of a larger value such as `KeeVault.Config`: changing one member of such a value rewrites all
/// of it with a new modification time, so a device that changed a different member can undo this change when the files
/// are merged. Reading never writes anything.
///
/// Writes compare first. [write] does nothing when the vault already holds the value, so saving a vault never changes
/// a setting (its modification time or `SettingsChanged`) as a side effect: only a real change does. A written setting
/// bumps `SettingsChanged` too, as the Kee browser settings setter does, because merging custom data of a KDBX file
/// that does not store modification times follows it.
///
/// [T] must have value equality (`==`), which [write] uses to decide whether anything changed.
class SyncedSetting<T> {
  const SyncedSetting({required this.key, required this.defaultValue, required this.encode, required this.decode});

  /// The Meta custom data key
  final String key;

  /// What [read] returns when the vault has no value, or one that [decode] does not accept
  final T defaultValue;

  /// The string that is stored for a value
  final String Function(T value) encode;

  /// The value that a stored string stands for, or null (or an exception) when it is not a value of this setting
  final T? Function(String stored) decode;

  /// Whether the vault has any value stored under [key], valid or not
  bool isStored(KdbxFile file) => file.body.meta.customData[key] != null;

  /// The vault's value, or [defaultValue] when there is none or it is not valid
  T read(KdbxFile file) {
    final stored = file.body.meta.customData[key]?.value;
    if (stored == null) return defaultValue;
    try {
      return decode(stored) ?? defaultValue;
    } on Object {
      // The stored string is not logged: it can hold the user's data
      return defaultValue;
    }
  }

  /// When the value was last written, or null when the vault has none or its format does not keep modification times
  DateTime? lastModified(KdbxFile file) => file.body.meta.customData[key]?.lastModified;

  /// Stores [value], stamped with the current time (or [at]), and bumps `SettingsChanged`. Does nothing when [read]
  /// already returns [value] (so an absent value is not written to set the default). Returns whether it wrote
  /// anything. Does not save.
  bool write(KdbxFile file, T value, {DateTime? at}) {
    if (read(file) == value) return false;
    final meta = file.body.meta;
    meta.customData[key] = (value: encode(value), lastModified: (at ?? clock.now()).toUtc());
    meta.settingsChanged.setToNow();
    return true;
  }
}
