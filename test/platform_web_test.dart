@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/config/platform.dart';
import 'package:keevault/config/platform_capabilities.dart';

// Runs under both dart2js and dart2wasm: `flutter test --platform chrome [--wasm]`
void main() {
  test('platform is detected as web without touching dart:io Platform', () {
    expect(KeeVaultPlatform.isWeb, isTrue);
    expect(kIsWeb, isTrue);
    expect(KeeVaultPlatform.isAndroid, isFalse);
    expect(KeeVaultPlatform.isIOS, isFalse);
    expect(KeeVaultPlatform.isDesktop, isFalse);
    expect(KeeVaultPlatform.isMobile, isFalse);
    expect(KeeVaultPlatform.operatingSystem, 'web');
    expect(KeeVaultPlatform.environment, isEmpty);
  });

  test('capabilities for the detected platform are web capabilities', () {
    final c = PlatformCapabilities.detect();
    expect(c.usesChargebee, isTrue);
    expect(c.usesIdleAutoLock, isTrue);
    expect(c.supportsLockOnHide, isTrue);
    expect(c.supportsQuickUnlock, isTrue);
    expect(c.usesOsQuickUnlockStore, isFalse);
    expect(c.hasPersistentStorageGuarantee, isFalse);
    expect(c.supportsDeviceApprovalRequest, isTrue);
    expect(c.supportsDeviceApprovalResponse, isFalse);
  });
}
