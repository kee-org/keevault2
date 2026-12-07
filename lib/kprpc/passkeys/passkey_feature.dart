/// Whether this server offers the passkey methods (`KPRPC_FEATURE_PASSKEYS`, plan 14.1). The server offers the feature
/// only when its self-test passed and the Kee Vault setting is on. The self-test runs once per process, as in KeePassRPC.
///
/// Web-safe: no dart:io.
library;

import 'package:keevault/kprpc/kprpc_features.dart';
import 'package:keevault/kprpc/passkeys/passkey_crypto.dart';

bool? _selfTestResult;

/// [PasskeyCrypto.selfTest], run on the first call and then remembered. Never throws.
bool passkeySelfTestPassed() => _selfTestResult ??= PasskeyCrypto.selfTest();

/// The passkey part of the server's feature gate. [enabled] is the device setting and [selfTestPassed] the self-test.
/// Both are read when they are needed, so a change to the setting applies to the next call or session.
class KprpcPasskeyGate {
  const KprpcPasskeyGate({required this.enabled, required this.selfTestPassed});

  /// The gate the app uses: the setting and the cached self-test.
  KprpcPasskeyGate.defaults({required bool Function() enabled})
    : this(enabled: enabled, selfTestPassed: passkeySelfTestPassed);

  /// Whether the setting allows passkeys.
  final bool Function() enabled;

  /// Whether the self-test passed.
  final bool Function() selfTestPassed;

  /// True when the server must advertise [kprpcFeaturePasskeys] and serve the passkey methods.
  bool get offered => enabled() && selfTestPassed();
}

/// [features] with [kprpcFeaturePasskeys] added at the end when [offered]. The existing feature lists are not changed.
List<String> withPasskeyFeature(List<String> features, {required bool offered}) {
  return offered ? [...features, kprpcFeaturePasskeys] : features;
}
