import 'dart:io';
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';
import 'package:keevault/config/platform_capabilities.dart';

/// The platform whose capabilities a target simulates (see [PlatformCapabilities.current]).
enum MarketingPlatform { android, ios, web, macos, windows, linux }

/// Which vault layout a target must show: the single pane screen, or the list and detail panes.
enum MarketingLayout { compact, wide }

/// One device or window that the renderer captures. The logical size and pixel ratio are the app's; the captured PNG
/// is `width * pixelRatio` by `height * pixelRatio` pixels.
@immutable
class MarketingTarget {
  const MarketingTarget({
    required this.id,
    required this.width,
    required this.height,
    required this.pixelRatio,
    required this.platform,
    required this.layout,
    this.statusBarHeight = 0,
    this.bottomInset = 0,
  });

  /// Directory name under build/marketing/raw/kee-vault/ and the value of MARKETING_TARGETS.
  final String id;

  /// Logical size in dp (CSS px on the web).
  final double width;
  final double height;
  final double pixelRatio;

  /// The capabilities simulated for this target, and the font family the platform uses.
  final MarketingPlatform platform;

  /// What the vault screen must look like: compact (one pane) or wide (list and detail side by side).
  final MarketingLayout layout;

  /// Phones and tablets get a drawn status bar of this height, and the matching top inset. Zero means none.
  final double statusBarHeight;

  /// Bottom inset (the iPhone home indicator area). Android uses gesture navigation, which has no inset here.
  final double bottomInset;

  Size get logicalSize => Size(width, height);

  bool get isIOS => platform == MarketingPlatform.ios;
  bool get isWide => layout == MarketingLayout.wide;
  bool get drawsStatusBar => statusBarHeight > 0;

  /// Roboto is the platform font on Android, web and desktop (the app's own theme uses it there). iOS uses San Francisco,
  /// loaded from the Mac's system fonts under this family name (see harness.dart).
  String get fontFamily => isIOS ? iosFontFamily : 'Roboto';

  /// Why this target cannot be rendered on this machine, or null when it can.
  String? get skipReason {
    if (isIOS && !Platform.isMacOS) {
      return 'iOS targets render only on macOS, where the system San Francisco font is available '
          '(on the Mac: flutter test --tags marketing --run-skipped test/marketing --dart-define MARKETING_TARGETS=$id)';
    }
    return null;
  }

  /// The simulated capabilities. On the web the app would turn off the browser's own context menu, which is a call
  /// that only works in a real browser (BrowserContextMenu asserts kIsWeb), so the renderer keeps it on: the menu is
  /// never on screen in a capture.
  PlatformCapabilities get capabilities {
    final caps = switch (platform) {
      MarketingPlatform.android => PlatformCapabilities.forPlatform(
        isAndroid: true,
        iapGooglePlay: true,
        channel: 'play',
      ),
      MarketingPlatform.ios => PlatformCapabilities.forPlatform(isIOS: true, iapAppleAppStore: true),
      MarketingPlatform.web => PlatformCapabilities.forPlatform(isWeb: true, channel: 'web'),
      MarketingPlatform.macos => PlatformCapabilities.forPlatform(isMacOS: true, channel: 'dev'),
      MarketingPlatform.windows => PlatformCapabilities.forPlatform(isWindows: true),
      MarketingPlatform.linux => PlatformCapabilities.forPlatform(isLinux: true),
    };
    if (!caps.suppressesBrowserContextMenu) return caps;
    return _withoutBrowserContextMenu(caps);
  }

  @override
  String toString() => id;
}

PlatformCapabilities _withoutBrowserContextMenu(PlatformCapabilities c) => PlatformCapabilities(
  supportsOsAutofill: c.supportsOsAutofill,
  supportsQuickUnlock: c.supportsQuickUnlock,
  supportsStoreIap: c.supportsStoreIap,
  usesChargebee: c.usesChargebee,
  registrationEnabled: c.registrationEnabled,
  supportsCameraScan: c.supportsCameraScan,
  supportsInAppRating: c.supportsInAppRating,
  supportsNativeShareSheet: c.supportsNativeShareSheet,
  supportsOsLockSignal: c.supportsOsLockSignal,
  usesIdleAutoLock: c.usesIdleAutoLock,
  supportsLockOnHide: c.supportsLockOnHide,
  supportsClipboardAutoClear: c.supportsClipboardAutoClear,
  hasPersistentStorageGuarantee: c.hasPersistentStorageGuarantee,
  usesWideLayouts: c.usesWideLayouts,
  supportsSecondaryClick: c.supportsSecondaryClick,
  suppressesBrowserContextMenu: false,
  supportsKeeEventBridge: c.supportsKeeEventBridge,
  supportsKeeWebSocketServer: c.supportsKeeWebSocketServer,
  supportsKv1DataRecovery: c.supportsKv1DataRecovery,
  usesOsQuickUnlockStore: c.usesOsQuickUnlockStore,
  supportsSshAgent: c.supportsSshAgent,
  supportsPageant: c.supportsPageant,
  usesWindowsSystemOpenSsh: c.usesWindowsSystemOpenSsh,
  supportsDeviceApprovalRequest: c.supportsDeviceApprovalRequest,
  supportsDeviceApprovalResponse: c.supportsDeviceApprovalResponse,
);

/// The family name the iOS font is registered under in the tests.
const iosFontFamily = 'SanFrancisco';

/// Every target, in the order they are rendered. The sizes are the store or window sizes listed in kee-marketing/MARKETING_SCREENSHOTS_PLAN.md (3.4).
const marketingTargets = <MarketingTarget>[
  MarketingTarget(
    id: 'android_phone',
    width: 412,
    height: 915,
    pixelRatio: 2.625,
    platform: MarketingPlatform.android,
    layout: MarketingLayout.compact,
    statusBarHeight: 24,
  ),
  MarketingTarget(
    id: 'android_tablet10',
    // A 10" tablet (1600x2560) at a larger display-size setting (2.5 rather than 2): at 800 dp the compact layout's
    // text was too small to read in a store thumbnail.
    width: 640,
    height: 1024,
    pixelRatio: 2.5,
    platform: MarketingPlatform.android,
    layout: MarketingLayout.compact,
    statusBarHeight: 24,
  ),
  MarketingTarget(
    id: 'iphone_6_9',
    width: 440,
    height: 956,
    pixelRatio: 3,
    platform: MarketingPlatform.ios,
    layout: MarketingLayout.compact,
    statusBarHeight: 59,
    bottomInset: 34,
  ),
  MarketingTarget(
    id: 'ipad_13',
    width: 1032,
    height: 1376,
    pixelRatio: 2,
    platform: MarketingPlatform.ios,
    layout: MarketingLayout.compact,
    statusBarHeight: 24,
  ),
  MarketingTarget(
    id: 'web_wide',
    width: 1440,
    height: 900,
    pixelRatio: 2,
    platform: MarketingPlatform.web,
    layout: MarketingLayout.wide,
  ),
  MarketingTarget(
    id: 'web_narrow',
    width: 412,
    height: 915,
    pixelRatio: 2.625,
    platform: MarketingPlatform.web,
    layout: MarketingLayout.compact,
  ),
  MarketingTarget(
    id: 'desktop_16_10',
    width: 1440,
    height: 900,
    pixelRatio: 2,
    platform: MarketingPlatform.macos,
    layout: MarketingLayout.wide,
  ),
  MarketingTarget(
    id: 'desktop_windows',
    width: 1920,
    height: 1080,
    pixelRatio: 1,
    platform: MarketingPlatform.windows,
    layout: MarketingLayout.wide,
  ),
  MarketingTarget(
    id: 'linux_window',
    width: 1280,
    height: 800,
    pixelRatio: 1,
    platform: MarketingPlatform.linux,
    layout: MarketingLayout.wide,
  ),
];

/// The targets to render: all of them, or those named in `--dart-define MARKETING_TARGETS=a,b`.
List<MarketingTarget> selectedTargets() {
  final filter = _split(const String.fromEnvironment('MARKETING_TARGETS'));
  final unknown = [
    for (final id in filter ?? const <String>[])
      if (!marketingTargets.any((t) => t.id == id)) id,
  ];
  if (unknown.isNotEmpty) {
    throw ArgumentError('Unknown MARKETING_TARGETS ${unknown.join(', ')}. Known: ${marketingTargets.map((t) => t.id)}');
  }
  return [
    for (final t in marketingTargets)
      if (filter == null || filter.contains(t.id)) t,
  ];
}

/// The scenes to render from `--dart-define MARKETING_SCENES=x,y`, or null for all of them.
Set<String>? selectedSceneIds() => _split(const String.fromEnvironment('MARKETING_SCENES'))?.toSet();

/// Splits a comma separated define. Null when it is not set.
List<String>? _split(String value) {
  if (value.trim().isEmpty) return null;
  return [
    for (final part in value.split(','))
      if (part.trim().isNotEmpty) part.trim(),
  ];
}
