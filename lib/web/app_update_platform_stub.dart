import 'app_update_platform.dart';

AppUpdatePlatform createAppUpdatePlatform() => _NoUpdates();

class _NoUpdates implements AppUpdatePlatform {
  @override
  Stream<String?> get updateReady => const Stream<String?>.empty();

  @override
  String? get ownBuildId => null;

  @override
  Future<String?> waitingBuildId() async => null;

  @override
  Future<bool> applyWaitingWorkerIfAlone() async => false;

  @override
  Future<void> activateWaitingWorkerAndReload() async {}
}
