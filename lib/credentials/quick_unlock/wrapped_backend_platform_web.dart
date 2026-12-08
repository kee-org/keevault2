import '../../config/environment_config.dart';
import 'quick_unlock_backend.dart';
import 'record_store_web.dart';
import 'webauthn_prf_releaser.dart';
import 'wrapped_blob_backend.dart';

QuickUnlockBackend? createWrappedQuickUnlockBackend({
  required String Function() credentialUserName,
  bool Function()? isActiveTab,
}) => WrappedBlobBackend(
  releaser: WebAuthnPrfReleaser(userName: credentialUserName, isActiveTab: isActiveTab),
  store: createQuickUnlockRecordStore(),
  stage: EnvironmentConfig.stage,
);
