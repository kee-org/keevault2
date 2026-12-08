import 'package:flutter_test/flutter_test.dart';
import 'package:keevault/config/platform_capabilities.dart';

void main() {
  PlatformCapabilities caps({
    bool isWeb = false,
    bool isAndroid = false,
    bool isIOS = false,
    bool isWindows = false,
    bool isMacOS = false,
    bool isLinux = false,
    bool play = false,
    bool apple = false,
    String channel = 'dev',
  }) => PlatformCapabilities.forPlatform(
    isWeb: isWeb,
    isAndroid: isAndroid,
    isIOS: isIOS,
    isWindows: isWindows,
    isMacOS: isMacOS,
    isLinux: isLinux,
    iapGooglePlay: play,
    iapAppleAppStore: apple,
    channel: channel,
  );

  group('android', () {
    test('with play define', () {
      final c = caps(isAndroid: true, play: true);
      expect(c.supportsOsAutofill, isTrue);
      expect(c.supportsQuickUnlock, isTrue);
      expect(c.usesOsQuickUnlockStore, isTrue);
      expect(c.supportsStoreIap, isTrue);
      expect(c.usesChargebee, isFalse);
      expect(c.registrationEnabled, isTrue);
      expect(c.supportsCameraScan, isTrue);
      expect(c.supportsInAppRating, isTrue);
      expect(c.supportsNativeShareSheet, isTrue);
      expect(c.supportsOsLockSignal, isFalse);
      expect(c.usesIdleAutoLock, isTrue);
      expect(c.supportsLockOnHide, isFalse);
      expect(c.hasPersistentStorageGuarantee, isTrue);
      expect(c.usesWideLayouts, isFalse);
    });

    test('without play define (sideload)', () {
      final c = caps(isAndroid: true, apple: true);
      expect(c.supportsStoreIap, isFalse);
      expect(c.registrationEnabled, isFalse);
      expect(c.usesChargebee, isFalse);
    });
  });

  test('clipboard auto clear is on everywhere', () {
    expect(caps(isAndroid: true).supportsClipboardAutoClear, isTrue);
    expect(caps(isIOS: true).supportsClipboardAutoClear, isTrue);
    expect(caps(isWeb: true).supportsClipboardAutoClear, isTrue);
    expect(caps(isWindows: true).supportsClipboardAutoClear, isTrue);
    expect(caps(isMacOS: true).supportsClipboardAutoClear, isTrue);
    expect(caps(isLinux: true).supportsClipboardAutoClear, isTrue);
  });

  group('ios', () {
    test('with apple define', () {
      final c = caps(isIOS: true, apple: true);
      expect(c.supportsOsAutofill, isTrue);
      expect(c.supportsQuickUnlock, isTrue);
      expect(c.supportsStoreIap, isTrue);
      expect(c.registrationEnabled, isTrue);
      expect(c.usesChargebee, isFalse);
      expect(c.usesIdleAutoLock, isTrue);
      expect(c.supportsLockOnHide, isFalse);
      expect(c.supportsClipboardAutoClear, isTrue);
      expect(c.usesWideLayouts, isFalse);
    });

    test('without apple define', () {
      final c = caps(isIOS: true, play: true);
      expect(c.supportsStoreIap, isFalse);
      expect(c.registrationEnabled, isFalse);
    });
  });

  test('web', () {
    final c = caps(isWeb: true, play: true, apple: true);
    expect(c.supportsOsAutofill, isFalse);
    expect(c.supportsQuickUnlock, isTrue);
    expect(c.usesOsQuickUnlockStore, isFalse);
    expect(c.supportsStoreIap, isFalse);
    expect(c.usesChargebee, isTrue);
    expect(c.registrationEnabled, isTrue);
    expect(c.supportsCameraScan, isFalse);
    expect(c.supportsInAppRating, isFalse);
    expect(c.supportsNativeShareSheet, isFalse);
    expect(c.supportsOsLockSignal, isFalse);
    expect(c.usesIdleAutoLock, isTrue);
    expect(c.supportsLockOnHide, isTrue);
    expect(c.hasPersistentStorageGuarantee, isFalse);
    expect(c.usesWideLayouts, isTrue);
  });

  for (final os in ['windows', 'linux']) {
    test(os, () {
      final c = caps(isWindows: os == 'windows', isLinux: os == 'linux', play: true, apple: true);
      expect(c.supportsOsAutofill, isFalse);
      expect(c.supportsQuickUnlock, isTrue);
      expect(c.usesOsQuickUnlockStore, isFalse);
      expect(c.supportsStoreIap, isFalse);
      expect(c.usesChargebee, isTrue);
      expect(c.registrationEnabled, isTrue);
      expect(c.supportsCameraScan, isFalse);
      expect(c.supportsInAppRating, isFalse);
      expect(c.supportsNativeShareSheet, os == 'windows');
      expect(c.supportsOsLockSignal, isTrue);
      expect(c.usesIdleAutoLock, isTrue);
      expect(c.supportsLockOnHide, isTrue);
      expect(c.hasPersistentStorageGuarantee, isTrue);
      expect(c.usesWideLayouts, isTrue);
    });
  }

  test('the SSH agent is offered on desktop only', () {
    expect(caps(isWindows: true).supportsSshAgent, isTrue);
    expect(caps(isMacOS: true).supportsSshAgent, isTrue);
    expect(caps(isLinux: true).supportsSshAgent, isTrue);
    expect(caps(isWeb: true).supportsSshAgent, isFalse);
    expect(caps(isAndroid: true).supportsSshAgent, isFalse);
    expect(caps(isIOS: true).supportsSshAgent, isFalse);
  });

  test('the Pageant transports are offered on Windows only', () {
    expect(caps(isWindows: true).supportsPageant, isTrue);
    expect(caps(isMacOS: true).supportsPageant, isFalse);
    expect(caps(isLinux: true).supportsPageant, isFalse);
    expect(caps(isWeb: true).supportsPageant, isFalse);
    expect(caps(isAndroid: true).supportsPageant, isFalse);
    expect(caps(isIOS: true).supportsPageant, isFalse);
  });

  group('secondary click', () {
    test('mouse platforms use right-click, touch-only platforms keep long press', () {
      expect(caps(isWeb: true).supportsSecondaryClick, isTrue);
      expect(caps(isWindows: true).supportsSecondaryClick, isTrue);
      expect(caps(isMacOS: true).supportsSecondaryClick, isTrue);
      expect(caps(isLinux: true).supportsSecondaryClick, isTrue);
      expect(caps(isAndroid: true).supportsSecondaryClick, isFalse);
      expect(caps(isIOS: true).supportsSecondaryClick, isFalse);
    });

    test('only web suppresses the browser context menu', () {
      expect(caps(isWeb: true).suppressesBrowserContextMenu, isTrue);
      expect(caps(isWindows: true).suppressesBrowserContextMenu, isFalse);
      expect(caps(isMacOS: true).suppressesBrowserContextMenu, isFalse);
      expect(caps(isLinux: true).suppressesBrowserContextMenu, isFalse);
      expect(caps(isAndroid: true).suppressesBrowserContextMenu, isFalse);
      expect(caps(isIOS: true).suppressesBrowserContextMenu, isFalse);
    });
  });

  test('only web can hold Kee Vault 1 data to recover', () {
    expect(caps(isWeb: true).supportsKv1DataRecovery, isTrue);
    expect(caps(isWindows: true).supportsKv1DataRecovery, isFalse);
    expect(caps(isMacOS: true).supportsKv1DataRecovery, isFalse);
    expect(caps(isLinux: true).supportsKv1DataRecovery, isFalse);
    expect(caps(isAndroid: true).supportsKv1DataRecovery, isFalse);
    expect(caps(isIOS: true).supportsKv1DataRecovery, isFalse);
  });

  test('a locked web or desktop app can ask a phone, and only a phone approves', () {
    expect(caps(isWeb: true).supportsDeviceApprovalRequest, isTrue);
    expect(caps(isWindows: true).supportsDeviceApprovalRequest, isTrue);
    expect(caps(isMacOS: true).supportsDeviceApprovalRequest, isTrue);
    expect(caps(isLinux: true).supportsDeviceApprovalRequest, isTrue);
    expect(caps(isAndroid: true).supportsDeviceApprovalRequest, isFalse);
    expect(caps(isIOS: true).supportsDeviceApprovalRequest, isFalse);

    expect(caps(isAndroid: true).supportsDeviceApprovalResponse, isTrue);
    expect(caps(isIOS: true).supportsDeviceApprovalResponse, isTrue);
    expect(caps(isWeb: true).supportsDeviceApprovalResponse, isFalse);
    expect(caps(isWindows: true).supportsDeviceApprovalResponse, isFalse);
    expect(caps(isMacOS: true).supportsDeviceApprovalResponse, isFalse);
    expect(caps(isLinux: true).supportsDeviceApprovalResponse, isFalse);
  });

  group('macos', () {
    test('direct channel', () {
      final c = caps(isMacOS: true, channel: 'direct');
      expect(c.supportsOsAutofill, isFalse);
      expect(c.supportsQuickUnlock, isTrue);
      expect(c.usesOsQuickUnlockStore, isTrue);
      expect(c.usesChargebee, isTrue);
      expect(c.registrationEnabled, isTrue);
      expect(c.supportsNativeShareSheet, isTrue);
      expect(c.supportsOsLockSignal, isTrue);
      expect(c.usesIdleAutoLock, isTrue);
    });

    test('Mac App Store channel cannot use Chargebee', () {
      final c = caps(isMacOS: true, channel: 'mas');
      expect(c.usesChargebee, isFalse);
      expect(c.registrationEnabled, isFalse);
    });
  });
}
