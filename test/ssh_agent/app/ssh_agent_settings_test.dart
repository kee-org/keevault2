import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:keevault/ssh_agent/app/ssh_agent_settings.dart';
import 'package:keevault/ssh_agent/policy/approval.dart';

import 'ssh_agent_app_test_support.dart';

// The vault-wide SSH agent settings: the synced values, their defaults, and the device default they fall back to.

void main() {
  late KdbxFile file;

  setUp(() => file = memoryVault());

  group('vault-wide settings', () {
    test('nothing is stored by default, and reading stores nothing', () {
      expect(sshAgentAlwaysConfirmSetting.read(file), isFalse);
      expect(sshAgentDefaultApprovalSetting.read(file), SshVaultApprovalDefault.eachDevice);
      expect(sshAgentDefaultApprovalSetting.isStored(file), isFalse);
      expect(file.body.meta.customData['KeeVault.SshAgent.AlwaysConfirm'], isNull);
    });

    test('a value is stored under its own key and read back', () {
      expect(SshAgentVaultSettings.applyAlwaysConfirm(file, true), isTrue);
      expect(file.body.meta.customData['KeeVault.SshAgent.AlwaysConfirm']?.value, 'true');
      expect(sshAgentAlwaysConfirmSetting.read(file), isTrue);

      expect(SshAgentVaultSettings.applyDefaultApproval(file, SshVaultApprovalDefault.neverAsk), isTrue);
      expect(file.body.meta.customData['KeeVault.SshAgent.DefaultApproval']?.value, 'never-ask');
      expect(sshAgentDefaultApprovalSetting.read(file), SshVaultApprovalDefault.neverAsk);
    });

    test('writing the value that is already there changes nothing', () {
      SshAgentVaultSettings.applyAlwaysConfirm(file, true);
      expect(SshAgentVaultSettings.applyAlwaysConfirm(file, true), isFalse);
      expect(SshAgentVaultSettings.applyDefaultApproval(file, SshVaultApprovalDefault.eachDevice), isFalse);
    });

    test('an unknown stored value reads as the default', () {
      file.body.meta.customData['KeeVault.SshAgent.DefaultApproval'] = (value: 'sometimes', lastModified: null);
      file.body.meta.customData['KeeVault.SshAgent.AlwaysConfirm'] = (value: 'maybe', lastModified: null);
      expect(sshAgentDefaultApprovalSetting.read(file), SshVaultApprovalDefault.eachDevice);
      expect(sshAgentAlwaysConfirmSetting.read(file), isFalse);
      expect(SshAgentVaultSettings.approvalSettings(file).defaultMode, sshAgentApprovalModeDefault);
    });

    test('an old stored mode name still reads as that mode', () {
      file.body.meta.customData['KeeVault.SshAgent.DefaultApproval'] = (
        value: 'remember-until-lock',
        lastModified: null,
      );
      expect(sshAgentDefaultApprovalSetting.read(file), SshVaultApprovalDefault.rememberUntilLock);
      expect(
        SshAgentVaultSettings.approvalSettings(file, deviceDefault: SshApprovalDefault.askEveryTime).defaultMode,
        SshApprovalDefault.rememberUntilLock,
      );
    });

    test('nothing stored: the approval settings use the device default', () {
      expect(
        SshAgentVaultSettings.approvalSettings(file, deviceDefault: SshApprovalDefault.askEveryTime).defaultMode,
        SshApprovalDefault.askEveryTime,
      );
      expect(SshAgentVaultSettings.approvalSettings(file).defaultMode, sshAgentApprovalModeDefault);
    });

    test('a stored mode wins over the device default', () {
      SshAgentVaultSettings.applyDefaultApproval(file, SshVaultApprovalDefault.neverAsk);
      SshAgentVaultSettings.applyAlwaysConfirm(file, true);
      final settings = SshAgentVaultSettings.approvalSettings(file, deviceDefault: SshApprovalDefault.askEveryTime);
      expect(settings.defaultMode, SshApprovalDefault.neverAsk);
      expect(settings.alwaysConfirm, isTrue);
    });

    test('choosing each device after a stored mode stores it and gives the device default again', () {
      SshAgentVaultSettings.applyDefaultApproval(file, SshVaultApprovalDefault.neverAsk);
      expect(SshAgentVaultSettings.applyDefaultApproval(file, SshVaultApprovalDefault.eachDevice), isTrue);
      expect(file.body.meta.customData['KeeVault.SshAgent.DefaultApproval']?.value, 'device');
      expect(sshAgentDefaultApprovalSetting.read(file), SshVaultApprovalDefault.eachDevice);
      expect(
        SshAgentVaultSettings.approvalSettings(file, deviceDefault: SshApprovalDefault.askEveryTime).defaultMode,
        SshApprovalDefault.askEveryTime,
      );
    });
  });

  test('the storage names of the approval defaults are stable', () {
    expect(SshApprovalDefault.askEveryTime.storageName, 'ask-every-time');
    expect(SshApprovalDefault.rememberUntilLock.storageName, 'remember-until-lock');
    expect(SshApprovalDefault.neverAsk.storageName, 'never-ask');
    expect(SshVaultApprovalDefault.eachDevice.storageName, 'device');
    for (final mode in SshApprovalDefault.values) {
      final vaultValue = SshVaultApprovalDefault.fromMode(mode);
      expect(vaultValue.storageName, mode.storageName);
      expect(vaultValue.mode, mode);
    }
    expect(SshVaultApprovalDefault.eachDevice.mode, isNull);
  });
}
