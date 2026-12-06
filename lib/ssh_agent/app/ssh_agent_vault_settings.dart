// The SSH agent's vault-wide settings, stored in the vault's Meta custom data as `SyncedSetting`s (plan D3).
//
// Plain Dart (no Flutter, no `dart:io`): `lib/vault_settings/vault_settings.dart` edits these settings, and that model
// must run on every platform including the web. The device settings are in `ssh_agent_settings.dart`, which re-exports
// this file.
library;

import 'package:collection/collection.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/ssh_agent/policy/approval.dart';
import 'package:keevault/vault_settings/synced_setting.dart';

/// The approval mode on this device, used when the vault has no vault-wide default (see
/// [SshAgentVaultSettings.approvalSettings]). Stored in the device settings as [SshApprovalDefault.storageName].
const SshApprovalDefault sshAgentApprovalModeDefault = SshApprovalDefault.rememberUntilLock;

// ---- Vault-wide settings ---------------------------------------------------------------------------------------------

/// "Require confirmation for every key" (KeeAgent's per-installation `AlwaysConfirm`, vault-wide here). Off by default.
const SyncedSetting<bool> sshAgentAlwaysConfirmSetting = SyncedSetting<bool>(
  key: 'KeeVault.SshAgent.AlwaysConfirm',
  defaultValue: false,
  encode: _encodeBool,
  decode: _decodeBool,
);

/// The vault-wide default approval for entries that say `inherit`. Stored as [SshVaultApprovalDefault.storageName].
/// Nothing stored, or a value this version does not know, means [SshVaultApprovalDefault.eachDevice]: every device uses
/// its own setting.
const SyncedSetting<SshVaultApprovalDefault> sshAgentDefaultApprovalSetting = SyncedSetting<SshVaultApprovalDefault>(
  key: 'KeeVault.SshAgent.DefaultApproval',
  defaultValue: SshVaultApprovalDefault.eachDevice,
  encode: _encodeVaultApproval,
  decode: _decodeVaultApproval,
);

/// The vault-wide default approval as the vault settings screen offers it: each device decides, or one of the three
/// modes that the vault then fixes for every device.
enum SshVaultApprovalDefault {
  /// Each device uses its own approval mode ([sshAgentApprovalModeDefault] or the device's setting). Not a mode itself.
  eachDevice('device'),

  /// Ask every time.
  askEveryTime('ask-every-time'),

  /// Ask once per key, peer and scope, then allow until the vault locks.
  rememberUntilLock('remember-until-lock'),

  /// Allow without asking, except forwarded and unrecognised requests.
  neverAsk('never-ask');

  const SshVaultApprovalDefault(this.storageName);

  /// The stable name used when this value is stored. The three modes use the names of [SshApprovalDefault], so values
  /// stored before this enum existed keep their meaning.
  final String storageName;

  /// The mode that the vault fixes, or null for [eachDevice].
  SshApprovalDefault? get mode => switch (this) {
    SshVaultApprovalDefault.eachDevice => null,
    SshVaultApprovalDefault.askEveryTime => SshApprovalDefault.askEveryTime,
    SshVaultApprovalDefault.rememberUntilLock => SshApprovalDefault.rememberUntilLock,
    SshVaultApprovalDefault.neverAsk => SshApprovalDefault.neverAsk,
  };

  /// The vault-wide value that fixes [mode].
  static SshVaultApprovalDefault fromMode(SshApprovalDefault mode) => switch (mode) {
    SshApprovalDefault.askEveryTime => SshVaultApprovalDefault.askEveryTime,
    SshApprovalDefault.rememberUntilLock => SshVaultApprovalDefault.rememberUntilLock,
    SshApprovalDefault.neverAsk => SshVaultApprovalDefault.neverAsk,
  };
}

String _encodeBool(bool value) => value ? 'true' : 'false';

bool? _decodeBool(String stored) => switch (stored) {
  'true' => true,
  'false' => false,
  _ => null,
};

String _encodeVaultApproval(SshVaultApprovalDefault value) => value.storageName;

SshVaultApprovalDefault? _decodeVaultApproval(String stored) =>
    SshVaultApprovalDefault.values.firstWhereOrNull((v) => v.storageName == stored);

/// Reads and writes the vault-wide agent settings. Nothing here saves the vault.
class SshAgentVaultSettings {
  SshAgentVaultSettings._();

  /// The approval settings the policy takes for [file]. The vault-wide default wins when the vault fixes a mode; otherwise
  /// (nothing stored, or "each device decides") [deviceDefault] applies.
  static SshApprovalSettings approvalSettings(
    KdbxFile file, {
    SshApprovalDefault deviceDefault = sshAgentApprovalModeDefault,
  }) {
    final defaultMode = sshAgentDefaultApprovalSetting.read(file).mode ?? deviceDefault;
    return SshApprovalSettings(defaultMode: defaultMode, alwaysConfirm: sshAgentAlwaysConfirmSetting.read(file));
  }

  /// Stores the "require confirmation for every key" value in [file]. Returns whether anything changed.
  static bool applyAlwaysConfirm(KdbxFile file, bool value) => sshAgentAlwaysConfirmSetting.write(file, value);

  /// Stores the vault-wide default approval in [file]. Returns whether anything changed.
  static bool applyDefaultApproval(KdbxFile file, SshVaultApprovalDefault value) =>
      sshAgentDefaultApprovalSetting.write(file, value);
}
