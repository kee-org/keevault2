/// KeePassRPC feature flags and the protocol version that Kee Vault 2 puts on the wire.
///
/// Source of truth: KeePassRPC 2.1.0 `KeePassRPCClientConnection.featuresOffered`,
/// `KeePassRPCClientConnection.featuresRequired` and `KeePassRPCClientConnection.ProtocolVersion`. The extension side is
/// `browser-addon` `FeatureFlags.ts`.
/// The lists and the version are checked against `test/kprpc/vectors/srp_vectors.json` in `test/kprpc/session/`, which
/// `tool/kprpc_vectors/run.sh` generates from the real C# and extension code.
library;

// Features offered by the server (KeePassRPC `featuresOffered`).

const String kprpcFeatureVersion16 = 'KPRPC_FEATURE_VERSION_1_6';
const String kprpcGeneralClients = 'KPRPC_GENERAL_CLIENTS';
const String kprpcFeatureKeeBrand = 'KPRPC_FEATURE_KEE_BRAND';
const String kprpcEntriesWithNoUrl = 'KPRPC_ENTRIES_WITH_NO_URL';
const String kprpcFieldDefaultNameAndIdEmpty = 'KPRPC_FIELD_DEFAULT_NAME_AND_ID_EMPTY';
const String kprpcOpenAndFocusDatabase = 'KPRPC_OPEN_AND_FOCUS_DATABASE';
const String kprpcFeatureEntryUrlReplacement = 'KPRPC_FEATURE_ENTRY_URL_REPLACEMENT';
const String kprpcSecurityFix20200729 = 'KPRPC_SECURITY_FIX_20200729';
const String kprpcFeatureDtoV2 = 'KPRPC_FEATURE_DTO_V2';
const String kprpcFeatureDtoV2R2 = 'KPRPC_FEATURE_DTO_V2_R2';
const String kprpcFeatureCustomPasswordProfile = 'KPRPC_FEATURE_CUSTOM_PASSWORD_PROFILE';
const String kprpcFeatureEntryExpiryWrite = 'KPRPC_FEATURE_ENTRY_EXPIRY_WRITE';
const String kprpcFeaturePasswordLeakStatus = 'KPRPC_FEATURE_PASSWORD_LEAK_STATUS';

// Offered by Kee Vault 2 only (not by KeePassRPC). The event session (web) offers BROWSER_HOSTED on top of the
// KeePassRPC list. BROWSER_SETTINGS_SYNC is offered on both sessions and tells the extension that this server serves
// the Kee settings (`KeeVault.Config.addon`), through `{dbs, config}` on the event session or `GetAddonSettings` on the
// WebSocket session. KeePassRPC never advertises it, so the extension never sends settings calls to it.

const String kprpcFeatureBrowserHosted = 'KPRPC_FEATURE_BROWSER_HOSTED';
const String kprpcBrowserSettingsSync = 'BROWSER_SETTINGS_SYNC';

// Passkeys (plan 14.1). Not in the lists below: a session adds it at the end, through `withPasskeyFeature`, only when the
// self-test passed and the setting is on (`lib/kprpc/passkeys/passkey_feature.dart`). KeePassRPC advertises it the same
// way.
const String kprpcFeaturePasskeys = 'KPRPC_FEATURE_PASSKEYS';

// Client features that the server requires (KeePassRPC `featuresRequired`, plus DTO v2 from decision P1-D1).

const String kprpcFeatureWarnUserWhenFeatureMissing = 'KPRPC_FEATURE_WARN_USER_WHEN_FEATURE_MISSING';

// Client features that Kee Vault 2 reacts to.

const String kprpcFeatureIconReferences = 'KPRPC_FEATURE_ICON_REFERENCES';
const String kprpcFeatureEntryClientMatchers = 'KPRPC_FEATURE_ENTRY_CLIENT_MATCHERS';
const String kprpcFeatureIconSet1 = 'KPRPC_FEATURE_ICON_SET_1';

/// The features KeePassRPC offers. This is the list of the real C# class in the vectors (`csharpFeaturesOffered`), in
/// the same order. Anything that is checked against KeePassRPC itself uses this list.
const List<String> keePassRpcFeaturesOffered = [
  kprpcFeatureVersion16,
  kprpcGeneralClients,
  kprpcFeatureKeeBrand,
  kprpcEntriesWithNoUrl,
  kprpcFieldDefaultNameAndIdEmpty,
  kprpcOpenAndFocusDatabase,
  kprpcFeatureEntryUrlReplacement,
  kprpcSecurityFix20200729,
  kprpcFeatureDtoV2,
  kprpcFeatureDtoV2R2,
  kprpcFeatureCustomPasswordProfile,
  kprpcFeatureEntryExpiryWrite,
  kprpcFeaturePasswordLeakStatus,
];

/// The features the WebSocket server offers: the KeePassRPC list plus [kprpcBrowserSettingsSync]. Sent in
/// `identifyToClient` and in key step 1 (`KeePassRPCClientConnection.featuresOffered` plus Kee Vault 2's flag).
const List<String> websocketFeaturesOffered = [...keePassRpcFeaturesOffered, kprpcBrowserSettingsSync];

/// The features the event session (web) offers: the KeePassRPC list plus the two browser-only flags, in that order.
const List<String> eventFeaturesOffered = [
  ...keePassRpcFeaturesOffered,
  kprpcFeatureBrowserHosted,
  kprpcBrowserSettingsSync,
];

/// Client features the server requires. A client whose version differs from [kprpcProtocolVersion] must list all of
/// them, or it is refused with `VERSION_CLIENT_TOO_LOW` (`KeePassRPCClientConnection.featuresRequired`,
/// `ReceiveMessage` and `RejectClientVersion`). The extension sends 131072 (its own `versionAsInt([2, 0, 0])`) and
/// lists these features, so it passes.
const List<String> clientFeaturesRequired = [
  kprpcFeatureVersion16,
  kprpcFeatureWarnUserWhenFeatureMissing,
  // Kee Vault 2 addition, decision P1-D1: DTO v1 is not served, so the client must speak DTO v2.
  kprpcFeatureDtoV2,
];

/// The features the web page requires from the extension before it starts the event session (plan section 7.1).
const List<String> keeAddonRequiredFeatures = [kprpcFeatureBrowserHosted, kprpcFeatureVersion16, kprpcFeatureDtoV2];

/// KeePassRPC 2.1.0's `version` value on the wire: `BitConverter.ToInt32([Build, Minor, Major, 0], 0)` with
/// Build = 0, Minor = 1, Major = 2. That is `0 | 1 << 8 | 2 << 16 | 0 << 24` = 131328
/// (`KeePassRPCClientConnection.ProtocolVersion`, from `KeePassRPCExt.PluginVersion`).
///
/// The extension's own value is `versionAsInt([2, 0, 0])` = 131072. Both are accepted by the extension. The server
/// only checks features when the versions differ, so 131328 is what Kee Vault 2 sends.
const int kprpcProtocolVersion = 131328;

// Signals (KeePassRPC `Models/DataExchange/Signal.cs`), sent as the `params` of a `KPRPCListener` notification. Only
// these four are sent by Kee Vault 2; the extension refreshes on 4, 6 and 8 and logs 12 (plan section 7.3).

/// A database was opened, or the vault was unlocked.
const int kprpcSignalDatabaseOpen = 4;

/// The database was closed, the vault was locked, or the user signed out.
const int kprpcSignalDatabaseClosed = 6;

/// The database was saved, including after a remote merge changed it. The extension re-reads `AllDatabases`.
const int kprpcSignalDatabaseSaved = 8;

/// The app is quitting.
const int kprpcSignalExiting = 12;
