import 'package:keevault/config/environment_config.dart';
import 'package:keevault/config/platform.dart';

/// What the current platform (and build) can do. Use these flags instead of checking for specific platforms
/// so that new targets only need to be described here.
class PlatformCapabilities {
  const PlatformCapabilities({
    required this.supportsOsAutofill,
    required this.supportsQuickUnlock,
    required this.usesOsQuickUnlockStore,
    required this.supportsStoreIap,
    required this.usesChargebee,
    required this.registrationEnabled,
    required this.supportsCameraScan,
    required this.supportsInAppRating,
    required this.supportsNativeShareSheet,
    required this.supportsOsLockSignal,
    required this.usesIdleAutoLock,
    required this.supportsLockOnHide,
    required this.supportsClipboardAutoClear,
    required this.hasPersistentStorageGuarantee,
    required this.usesWideLayouts,
    required this.supportsSecondaryClick,
    required this.suppressesBrowserContextMenu,
    required this.supportsKeeEventBridge,
    required this.supportsKeeWebSocketServer,
    required this.supportsSshAgent,
    required this.supportsPageant,
    required this.usesWindowsSystemOpenSsh,
    required this.supportsKv1DataRecovery,
    required this.supportsDeviceApprovalRequest,
    required this.supportsDeviceApprovalResponse,
  });

  /// Android autofill service or iOS credential provider extension.
  final bool supportsOsAutofill;

  /// Quick unlock may be offered here: biometric (or device credential) protected storage of the vault credentials.
  /// Whether it really works on this device is only known from the backend's probe ([QuickUnlocker.probe]): a
  /// browser without WebAuthn PRF, Windows without Hello or Linux without the polkit policy shows the setting with a
  /// reason instead.
  final bool supportsQuickUnlock;

  /// Quick unlock keeps the credentials in the OS's biometric-gated storage (the biometric_storage plugin: Android,
  /// iOS and macOS), which needs no enrolment and may be read at startup. Elsewhere (web, Windows, Linux) the
  /// credentials are wrapped under a key that a WebAuthn PRF, Windows Hello or polkit ceremony releases, the user
  /// enrols explicitly, and reading needs a user action (lib/credentials/quick_unlock/wrapped_blob_backend.dart).
  final bool usesOsQuickUnlockStore;

  /// Play Store / App Store in-app purchases are available in this build.
  final bool supportsStoreIap;

  /// Registration uses provider 1 (trial) and subscriptions are managed in the Chargebee portal.
  final bool usesChargebee;

  /// The user can create a new account from within the app.
  final bool registrationEnabled;

  final bool supportsCameraScan;
  final bool supportsInAppRating;
  final bool supportsNativeShareSheet;

  /// The OS can tell us when the session or screen is locked.
  final bool supportsOsLockSignal;

  /// The app locks itself after a period of inactivity. Every platform does this.
  final bool usesIdleAutoLock;

  /// The app can lock when its window or tab is hidden. Not offered on Android and iOS, where only the idle timeout is
  /// used.
  final bool supportsLockOnHide;

  /// The app clears a copied secret from the clipboard after a delay, and when the vault locks. On iOS the OS expires
  /// the copied item itself (the pasteboard expiration date is set when copying), and clearing on lock checks the
  /// pasteboard's change count rather than reading it, so no "pasted from" banner is shown. On Android 10+ only a
  /// focused app may touch the clipboard, so a clear that is due while the app is in the background fails quietly and
  /// the secret is left as it is. On the web only a focused page can, so a clear that is due while the user is in
  /// another tab or app waits until the page is focused again.
  final bool supportsClipboardAutoClear;

  /// The OS will not silently delete our local vault files.
  final bool hasPersistentStorageGuarantee;

  /// The vault screen may switch to the two-pane layouts when the window is wide enough (web and desktop). Android and
  /// iOS always use the single pane screen, whatever the width. Enabling this on tablets is a one-line change below.
  final bool usesWideLayouts;

  /// Users have a mouse or trackpad with a secondary (right) button, which does the same as a long press. Shown in the
  /// help text so people know how to reach the actions. Touch-only devices (Android and iOS) keep long press.
  final bool supportsSecondaryClick;

  /// The browser shows its own context menu on right-click unless the page suppresses it (web only). Suppressing it
  /// is only done while the widgets that use secondary click are on screen.
  final bool suppressesBrowserContextMenu;

  /// The Kee browser extension is reached through the DOM-event bridge that Kee Vault 1 uses: the page inserts a magic
  /// span, the extension injects its link script, and the two exchange messages through custom events (web only; the
  /// active-tab lock decides which tab runs it).
  final bool supportsKeeEventBridge;

  /// This app listens on a loopback WebSocket for the Kee extension (KeePassRPC's transport, paired with SRP). Desktop
  /// only: a web page cannot listen on a port.
  final bool supportsKeeWebSocketServer;

  /// This app serves an SSH agent on a Unix socket (Linux and macOS) or a named pipe (Windows) that ordinary `ssh`, `git`
  /// and PuTTY clients can use, signing with keys from the unlocked vault. Desktop only: a web page or a phone cannot
  /// serve a socket or a pipe. The agent itself is turned on by a device setting, and this only says the platform can.
  final bool supportsSshAgent;

  /// The agent can also serve PuTTY's Pageant transports: the Pageant named pipe and the Pageant `WM_COPYDATA` window.
  /// Windows only (the transports are native code in the Windows runner). The settings for them only appear where this
  /// is true, and each is off by default.
  final bool supportsPageant;

  /// Git for Windows ships its own ssh, which does not reach the vault's agent pipe, so the Git signing helper points
  /// `core.sshCommand` and `gpg.ssh.program` at the System32 OpenSSH programs. Windows only.
  final bool usesWindowsSystemOpenSsh;

  /// Kee Vault 1 ran on this origin before this app replaced it, so the browser may hold its data (an encrypted copy of
  /// the vault and its settings), including changes that it never uploaded (web only).
  final bool supportsKv1DataRecovery;

  /// The Kee browser extension can connect to this app (by either transport)
  bool get supportsKeeBrowserExtension => supportsKeeEventBridge || supportsKeeWebSocketServer;

  /// A locked web or desktop app can ask the user's phone to approve the sign-in ("Approve from your phone"), so the
  /// master password need not be typed. Phones have no lock screen of this kind, so they are not requesters.
  final bool supportsDeviceApprovalRequest;

  /// This app can approve another device's sign-in request from the signed-in account. Only the phone app does, since
  /// it holds the vault unlocked and is the device the user carries.
  final bool supportsDeviceApprovalResponse;

  /// Allows tests to substitute the capabilities for another platform. Restore the previous value afterwards.
  static PlatformCapabilities current = PlatformCapabilities.detect();

  static PlatformCapabilities detect() => PlatformCapabilities.forPlatform(
    isWeb: KeeVaultPlatform.isWeb,
    isAndroid: KeeVaultPlatform.isAndroid,
    isIOS: KeeVaultPlatform.isIOS,
    isWindows: KeeVaultPlatform.isWindows,
    isMacOS: KeeVaultPlatform.isMacOS,
    isLinux: KeeVaultPlatform.isLinux,
    iapGooglePlay: EnvironmentConfig.iapGooglePlay,
    iapAppleAppStore: EnvironmentConfig.iapAppleAppStore,
    channel: EnvironmentConfig.channel,
  );

  factory PlatformCapabilities.forPlatform({
    bool isWeb = false,
    bool isAndroid = false,
    bool isIOS = false,
    bool isWindows = false,
    bool isMacOS = false,
    bool isLinux = false,
    bool iapGooglePlay = false,
    bool iapAppleAppStore = false,
    String channel = 'dev',
  }) {
    final isMobile = isAndroid || isIOS;
    final isDesktop = isWindows || isMacOS || isLinux;
    final supportsStoreIap = (iapGooglePlay && isAndroid) || (iapAppleAppStore && isIOS);
    // A Mac App Store build must use Apple's IAP rules so cannot link to the Chargebee portal.
    final usesChargebee = isWeb || isWindows || isLinux || (isMacOS && channel != 'mas');
    return PlatformCapabilities(
      supportsOsAutofill: isMobile,
      supportsQuickUnlock: isMobile || isWeb || isDesktop,
      usesOsQuickUnlockStore: isMobile || isMacOS,
      supportsStoreIap: supportsStoreIap,
      usesChargebee: usesChargebee,
      registrationEnabled: isMobile ? supportsStoreIap : usesChargebee,
      supportsCameraScan: isMobile,
      supportsInAppRating: isMobile,
      supportsNativeShareSheet: isMobile || isWindows || isMacOS,
      supportsOsLockSignal: isDesktop,
      usesIdleAutoLock: true,
      supportsLockOnHide: isWeb || isDesktop,
      supportsClipboardAutoClear: true,
      hasPersistentStorageGuarantee: !isWeb,
      usesWideLayouts: isWeb || isDesktop,
      supportsSecondaryClick: isWeb || isDesktop,
      suppressesBrowserContextMenu: isWeb,
      supportsKeeEventBridge: isWeb,
      supportsKeeWebSocketServer: isDesktop,
      supportsSshAgent: isDesktop,
      supportsPageant: isWindows,
      usesWindowsSystemOpenSsh: isWindows,
      supportsKv1DataRecovery: isWeb,
      supportsDeviceApprovalRequest: isWeb || isDesktop,
      supportsDeviceApprovalResponse: isMobile,
    );
  }
}
