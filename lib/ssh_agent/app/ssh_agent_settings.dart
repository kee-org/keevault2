/// The SSH agent's settings. Device settings are `flutter_settings_screens` keys, read through
/// [SshAgentSettingsSource] (as `kprpc_settings.dart` does). Two settings are vault-wide: they are stored in the vault's
/// Meta custom data as `SyncedSetting`s, so every device that opens the vault shares them (plan D3). Reading never
/// writes; the apply helpers only change the vault when a value really differs, and the caller saves.
library;

import 'package:collection/collection.dart';
import 'package:flutter_settings_screens/flutter_settings_screens.dart';
import 'package:keevault/ssh_agent/policy/approval.dart';

import 'ssh_agent_vault_settings.dart';

export 'ssh_agent_vault_settings.dart';

// ---- Device settings -------------------------------------------------------------------------------------------------

/// Whether the agent runs at all. Off until the user turns it on.
const String sshAgentEnabledSettingKey = 'sshAgentEnabled';
const bool sshAgentEnabledDefault = false;

/// What a list request answers while the vault has never been unlocked this session (after the first unlock the public
/// keys are kept in memory). Stored as the enum's name.
const String sshAgentListWhileLockedSettingKey = 'sshAgentListWhileLocked';
const SshAgentListWhileLocked sshAgentListWhileLockedDefault = SshAgentListWhileLocked.empty;

/// Overrides the socket path. Empty means the default path (see `socket_paths.dart`).
const String sshAgentSocketPathSettingKey = 'sshAgentSocketPath';
const String sshAgentSocketPathDefault = '';

/// Whether closing the window hides the app instead of quitting it, so that the agent keeps running (plan D11). Only
/// meaningful while the agent is enabled.
const String sshAgentCloseHidesSettingKey = 'sshAgentCloseHides';
const bool sshAgentCloseHidesDefault = true;

/// Whether each signature with a vault key shows a desktop notification (plan "Prompt content": every use is notified).
/// Off turns the use notifications off; approval requests are always shown. Read by [FlutterSshAgentSettingsSource]
/// only, so the controller's fakes do not need it.
const String sshAgentNotifyUseSettingKey = 'sshAgentNotifyUse';
const bool sshAgentNotifyUseDefault = true;

/// The approval mode on this device, used when the vault has no vault-wide default (see
/// [SshAgentVaultSettings.approvalSettings]). Stored as [SshApprovalDefault.storageName]. The default is
/// [sshAgentApprovalModeDefault], in `ssh_agent_vault_settings.dart`.
const String sshAgentApprovalModeSettingKey = 'sshAgentApprovalMode';

/// Windows only: serve the Pageant named pipe (`\\.\pipe\pageant.<user>.<hex>`, PuTTY's name) so that PuTTY, plink and
/// psftp 0.75+ use Kee Vault. Off by default. Ignored elsewhere.
const String sshAgentPageantPipeSettingKey = 'sshAgentPageantPipe';
const bool sshAgentPageantPipeDefault = false;

/// Windows only: serve the Pageant `WM_COPYDATA` window for older PuTTY and PuTTY-derived tools. Off by default.
/// Ignored elsewhere.
const String sshAgentPageantWindowSettingKey = 'sshAgentPageantWindow';
const bool sshAgentPageantWindowDefault = false;

/// What a list request does while the vault is locked and has not been unlocked this session.
enum SshAgentListWhileLocked {
  /// Answer with an empty list.
  empty,

  /// Ask the user to unlock, then answer with the keys.
  promptUnlock,
}

/// What the agent reads from the device settings. Tests pass their own; the app uses [FlutterSshAgentSettingsSource].
abstract interface class SshAgentSettingsSource {
  bool get enabled;
  SshAgentListWhileLocked get listWhileLocked;

  /// The socket path override, or empty for the default.
  String get socketPath;
  bool get closeHides;
  SshApprovalDefault get approvalMode;

  /// Windows only: serve PuTTY's Pageant named pipe and Pageant window as well (both off by default).
  bool get pageantPipe;
  bool get pageantWindow;
}

/// Reads the settings through `Settings`. A value of the wrong type, or an unknown name, gives the default.
final class FlutterSshAgentSettingsSource implements SshAgentSettingsSource {
  const FlutterSshAgentSettingsSource();

  @override
  bool get enabled => _read<bool>(sshAgentEnabledSettingKey) ?? sshAgentEnabledDefault;

  @override
  SshAgentListWhileLocked get listWhileLocked {
    final name = _read<String>(sshAgentListWhileLockedSettingKey);
    return SshAgentListWhileLocked.values.firstWhereOrNull((v) => v.name == name) ?? sshAgentListWhileLockedDefault;
  }

  @override
  String get socketPath => (_read<String>(sshAgentSocketPathSettingKey) ?? sshAgentSocketPathDefault).trim();

  @override
  bool get closeHides => _read<bool>(sshAgentCloseHidesSettingKey) ?? sshAgentCloseHidesDefault;

  @override
  SshApprovalDefault get approvalMode {
    final name = _read<String>(sshAgentApprovalModeSettingKey);
    return SshApprovalDefault.values.firstWhereOrNull((v) => v.storageName == name) ?? sshAgentApprovalModeDefault;
  }

  /// Whether signatures show desktop use notifications. Not part of [SshAgentSettingsSource] (see the key's comment).
  bool get notifyUse => _read<bool>(sshAgentNotifyUseSettingKey) ?? sshAgentNotifyUseDefault;

  /// Windows only: whether the Pageant named pipe is served.
  @override
  bool get pageantPipe => _read<bool>(sshAgentPageantPipeSettingKey) ?? sshAgentPageantPipeDefault;

  @override
  bool get pageantWindow => _read<bool>(sshAgentPageantWindowSettingKey) ?? sshAgentPageantWindowDefault;

  static T? _read<T>(String key) {
    try {
      return Settings.getValue<T>(key);
    } on TypeError {
      return null;
    }
  }
}
