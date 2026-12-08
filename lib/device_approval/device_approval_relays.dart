import 'package:keevault/config/environment_config.dart';
import 'package:keevault/device_approval/device_approval_relay.dart';
import 'package:keevault/device_approval/http_device_approval_relay.dart';
import 'package:keevault/vault_backend/remote_service.dart';

/// The relay the app talks to. Tests assign [instance] (and restore it afterwards).
abstract final class DeviceApprovalRelays {
  static DeviceApprovalRelay instance = deviceApprovalBuildEnabled
      ? HttpDeviceApprovalRelay(RemoteService(EnvironmentConfig.stage.toStage(), 'deviceApproval'))
      : const DisabledDeviceApprovalRelay();
}
