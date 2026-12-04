# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

Kee Vault 2 is a Flutter password manager for Android, iOS, the web (Wasm, with a JavaScript fallback) and Windows, macOS and Linux desktops. Vaults are stored in KeePass KDBX format, locally on device and optionally synced to the Kee Vault service (compatible with Kee Vault v1). Dart package name is `keevault` (imports are `package:keevault/...`).

## Commands

Flutter version is pinned via FVM in `.fvmrc` (CI reads it from there); use `fvm flutter` if the global SDK differs.

```bash
flutter pub get
flutter analyze                                  # CI runs this; must be clean
flutter test                                     # all unit/widget tests
flutter test test/url_matching_test.dart         # single file
flutter test test/url_matching_test.dart --plain-name 'minimum domain match'   # single test by name
```

Running / building requires `--dart-define`s read by `lib/config/environment_config.dart`:

- `KEEVAULT_STAGE` = `dev` (default) | `beta` | `prod` — selects backend URLs/stage.
- `KEEVAULT_CHANNEL` = `dev` (default) | `sideload` | `play`.
- `IAP_GOOGLE_PLAY` / `IAP_APPLE_APP_STORE` — presence enables in-app purchase for that store.
- Web and desktop builds also use `KEEVAULT_NAME_SUFFIX` / `KEEVAULT_ID_SUFFIX` (`tool/build_web.sh` and `tool/build_desktop.sh` set them from the stage), and `KEEVAULT_CHANNEL=web` is used for web.
- iOS also uses `KEEVAULT_NAME_SUFFIX` / `KEEVAULT_ID_SUFFIX` (consumed by `ios/Flutter/*.xcconfig` to make beta/dev bundle IDs).

```bash
flutter run --dart-define KEEVAULT_STAGE=dev --dart-define KEEVAULT_CHANNEL=dev
flutter build appbundle --dart-define KEEVAULT_STAGE=beta --dart-define KEEVAULT_CHANNEL=sideload
flutter build ios --config-only --release --no-codesign --dart-define KEEVAULT_STAGE=prod --dart-define KEEVAULT_NAME_SUFFIX= --dart-define KEEVAULT_ID_SUFFIX= --dart-define IAP_APPLE_APP_STORE=yes
```

Web (dev stage is local only, never hosted): `tool/dev_web.sh` serves the app at `https://app-dev.kee.pm:8087` (needs an `/etc/hosts` entry for `app-dev.kee.pm` and a certificate: `tool/dev_cert/dev_cert.sh` gets and renews a Let's Encrypt one via deSEC DNS-01, see `tool/dev_cert/README.md`; `KEEVAULT_DEV_CERT` / `KEEVAULT_DEV_KEY` override its paths; the real `web_dev_config.yaml` it writes is git-ignored and deleted afterwards). `tool/dev_web.sh --localhost` uses `http://localhost:8087` instead. The release build is built with `tool/build_web.sh <stage>`, tested with `tool/e2e_web` (headless Chromium), and can be served at the dev origin with `node tool/e2e_web/server.js --dev-local build/web`.

Web and desktop builds (the Flutter build is only the first step; read the scripts' header comments):

```bash
tool/build_web.sh dev|beta|prod            # flutter build web --wasm, then tool/generate_sw.dart: moves the build into build/web/b/<build id>/ (only index.html, manifest.json, version.json and sw.js stay at the root), writes build/web/sw.js (hash-verified precache list, build id), fails over the size budget (PRECACHE_BUDGET_BYTES)
tool/build_desktop.sh linux|windows|macos dev|beta|prod   # per-stage app identity for the native build and the Dart code; Windows also writes a zip and an UNSIGNED MSIX; macOS prints lipo/codesign info
dart run tool/flatpak/generate.dart        # per-stage Flatpak manifests, .desktop and AppStream files in flatpak/ (app id base: flatpak/app_id.txt, provisional)
cd tool/e2e_web && npm ci && node run.js   # service worker, offline, update, takeover and CSP checks in headless Chromium against build/web
tool/e2e_linux/run.sh                      # Linux window, single instance, close and restore on a private Xvfb (also run_wayland.sh, clipboard_hint_test.sh)
dart run tool/generate_sw.dart <dir>       # the service worker generator on its own (tested by test/generate_sw_test.dart)
flutter test --platform chrome [--wasm] --no-deprecated-js-interop test/kdbx_compat_test.dart $(grep -l "@TestOn('browser')" test/*.dart)   # browser tests under both compilers
```

CI (`.github/workflows/flutter_build_platforms.yml`) runs all of the above and **fails early, on purpose,** while `pubspec.yaml` has `dependency_overrides` pointing at local checkouts. Do not remove the overrides to make CI pass.

`.vscode/launch.json` and `.vscode/tasks.json` hold the canonical variants. Release/fastlane and Patrol screenshot procedures are in `RELEASE.md`; IAP debugging requires the `iap-debug-hack` branch (see `IAP_DEBUG.md`).

## Code style / lint notes

- `analysis_options.yaml`: `flutter_lints` plus `unawaited_futures`, `discarded_futures`, `prefer_single_quotes`, `use_build_context_synchronously`. Fire-and-forget futures must be wrapped in `unawaited(...)`.
- Formatter page width is **120**.
- Excluded from analysis: `lib/generated/**`, `lib/phonetic.dart`, `integration_test/**` (Patrol is commented out of `pubspec.yaml` and only re-enabled for screenshot runs).
- `//TODO:f:` comments mark future ideas/improvements; they are intentional.
- Material/Cupertino widgets are imported from `package:material_ui/material_ui.dart` / `cupertino_ui` rather than `package:flutter/material.dart`.
- Material everywhere: the visual appearance of every component is Material on every platform (no Cupertino, Fluent or Adwaita look). Use plain Material constructors, never `.adaptive` ones (`Switch.adaptive`, `showAdaptiveDialog`, `CircularProgressIndicator.adaptive`, ...) because they swap in Cupertino visuals. Do not override `ThemeData.platform`, `pageTransitionsTheme` or the scroll behaviour: transitions, text selection, back button, scrolling and shortcuts stay as Flutter provides them per platform. Roboto is bundled and set in `lib/theme.dart` for web and desktop only.
- Code that can run on the web must not import `dart:io` (directly or transitively). Split by a conditional import on `dart.library.js_interop` / `dart.library.io` (stub, `_io` and `_web` files, as `lib/storage/`, `lib/kdf/`, `lib/files/`, `lib/web/` do) and use `package:web` with `dart:js_interop` for browser APIs. Do not branch on `Platform` for things a capability describes.
- Logging: use the global `l` logger from `lib/logging/logger.dart` (`l.d/i/w/e/f`). Analytics events go through `MatomoTracker.instance`.

## Localisation

Strings live in `lib/l10n/intl_en.arb`; `lib/generated/` (`S.of(context)`) is generated by Flutter's own `flutter gen-l10n` (config in `l10n.yaml`, `generate: true` in `pubspec.yaml`), which replaced the deprecated Flutter Intl plugin / `intl_utils`. `l10n.yaml` keeps the old class (`S`) and file (`l10n.dart`) names so `S.of(context)` is unchanged. Don't hand-edit `lib/generated/`; commit it alongside ARB changes.

Add new keys to `intl_en.arb` (use `{placeholder}` syntax for parameters, e.g. `"unexpected_error": "... {error}"`), regenerate with `flutter gen-l10n` (it also runs on `flutter pub get`, `run` and `build`), then reference them as `S.of(context).keyName`.

- **Messages with more than one placeholder need an `@key` entry listing the placeholders in the order the Dart method should take them** (see `importGroupName`). Without it gen-l10n sorts the parameters alphabetically, and as every placeholder is an `Object` a swapped call still compiles.
- **No `S.current` / `S.load` / `S()`**: gen-l10n does not generate them. Code with no `BuildContext` (cubits, `QuickUnlocker`) and tests use `CurrentStrings.current` / `CurrentStrings.load(locale)` from `lib/current_strings.dart`; the app registers `CurrentStrings.delegate` (a wrapper around `S.delegate`) so `current` follows the locale. Use `S.supportedLocales`, not `S.delegate.supportedLocales`.
- `flutter gen-l10n` writes to the Flutter SDK cache via the FVM wrapper, so it needs the same unsandboxed run as other `flutter` commands.

## Dependencies

Many critical dependencies are kee-org forks pulled from git (`kdbx`, `biometric_storage`, `argon2_ffi`, `srp`, `flutter_autofill_service`, etc.). `pubspec.yaml` `dependency_overrides` may point at sibling checkouts (e.g. `../flutter_autofill_service/`) during development — check it before assuming the git ref is what's being built.

## Architecture

**Startup**: `lib/main.dart` initialises settings, Matomo, `PaymentService`, and the public suffix list (`assets/public_suffix_list.dat`, required for URL matching) inside `runZonedGuarded`; the zone error handler shows error dialogs via the global navigator key (with special handling for `KeeLoginFailedMITMException`). `lib/widgets/kee_vault_app.dart` constructs services/repositories, registers all cubits with `MultiBlocProvider`, configures Fluro routes (`lib/config/routes.dart` + `route_handlers.dart`), and listens for Android autofill intents (`receive_intent`) to switch into autofill mode.

**State**: `flutter_bloc` Cubits in `lib/cubit/` (each `x_cubit.dart` has a matching `x_state.dart`). The central one is `VaultCubit` (~1900 lines) which owns the vault lifecycle: startup/unlock, local open, download, refresh/merge with remote, save, upload, quick unlock, free-user ↔ account import, password changes. `AccountCubit` handles sign-in/registration/subscription state via `UserRepository`. `AutofillCubit` detects autofill/save requests and contains URL-matching logic (`AutofillCubit.urlsMatch`, covered by `test/url_matching_test.dart`).

**Vault storage & sync**:
- `LockedVaultFile` (encrypted bytes) → unlocked into `LocalVaultFile` / `RemoteVaultFile` / `DemoVaultFile` (`lib/vault_file.dart`). `VaultFileVersions` tracks current, pending and remote-merge-target versions.
- `LocalVaultRepository` reads/writes KDBX files on device. Remote updates are *staged* locally (`stageUpdate`/`loadStagedUpdate`) and merged with KDBX merge semantics; "free" users (no account) have a separate local file that can be imported into an account vault.
- `RemoteVaultRepository` + `lib/vault_backend/` talk to the Kee Vault service: SRP authentication (`srp.dart`), JWT tokens/claims/feature flags, `StorageService`, `UserService`, `SubscriptionService`. Backend errors are typed in `vault_backend/exceptions.dart`.
- KDF: Argon2 via FFI (`kdbx_argon2_ffi.dart`), with derived-key caching in `kdf_cache.dart`.

**Quick unlock & credentials**: `lib/credentials/quick_unlocker.dart` stores vault credentials in biometric-protected storage so the app (and autofill extension) can reopen without the master password; cached credential hashes expire (`expiring_cached_credential_hash*.dart`).

**Autofill (cross-platform, partly native)**:
- Android: `flutter_autofill_service` plugin plus `android/app/src/main/kotlin/.../AutofillActivity.kt`; the Flutter app itself runs in autofill mode. Kee Vault uses the plugin's in-app selection flow (`AutofillCubit.ensureInAppSelectionPreferences`): Android offers one locked "Autofill with Kee Vault" suggestion, tapping it opens our own entry picker, and every selection (matched or not) is returned with `AutofillService().resultWithDataset` via `AutofillCubit.fillWithEntry`; `cancelFill` declines with `resultWithDatasets(null)`. The legacy `/autofill` unlock launch shows the same picker. Preference setters must use `AutofillPreferences.copyWith` so they don't reset the flow flags.
- Android matching and trust live in `lib/autofill_matching.dart`: `AutofillTarget` assesses the app id and the website as two independent signals (verified/unverified). Only an id with `appIdSource == component` is a verified app (view-node and window-title ids are chosen by the app itself, and a browser's package id is never an app identity). The web signal is only the plugin's `focusedWebDomain`, trusted by its own `dalVerified` (`userSelected` means unverified). Every other domain goes in `otherDomains`, which is display-only and never matched or learned, matching the plugin, which fills only the focused domain's fields. Hosts with no registrable domain (e.g. an opaque-origin `null`) are ignored. Filling asks for confirmation when no signal is verified, or when the chosen entry matched only through an unverified site (`requiresConfirmationFor`). Our own running package (from `PackageInfo`) is always excluded. `AutofillMatches` classifies each entry once per request (tiers, match strength) and `UrlMatcher.classifyUrl` does URL comparison (equality only, never substring). Entries chosen are linked back to whichever signals were verified (`AutofillTarget.associationFor`) via a persistent queue applied to the vault on next save (`VaultCubit.addAutofillPersistentQueueItem` / `applyAndConsumePendingAutofillAssociations`). The picker UI is in `lib/widgets/entry_list.dart`, `autofill_target_card.dart` and `autofill_match_badge.dart`; the save flow (`autofill_save.dart`) uses the same target assessment.
- iOS: a separate native Swift credential provider extension in `ios/KeeVaultAutofill/` using a Swift KDBX implementation in `ios/KdbxSwift/`. It shares the vault via an App Group directory — on iOS `LocalVaultRepository.getStorageDirectory()` asks the native side for this path over the `com.keevault.keevault/autofill` MethodChannel. Changes the extension makes are merged back by `VaultCubit.autofillMerge` / `LocalVaultRepository.tryAutofillMerge`. Changes to vault file layout or credential storage must stay compatible with both sides.

**Web and desktop**:
- *Capabilities, not platform checks*: `lib/config/platform_capabilities.dart` (`PlatformCapabilities.current`, a mutable static so tests can substitute a platform) says what a platform can do (OS autofill, quick unlock, store IAP, wide layouts, persistent storage guarantee ...). `KeeVaultPlatform` (`lib/config/platform.dart`) replaces `dart:io` `Platform`. Android and iOS always use the compact vault layout; the wide two-pane layout (`lib/widgets/layout/`) is web and desktop only.
- *Vault storage*: `VaultStorage` (`lib/storage/`) is the one interface for vault files: files plus atomic rename on native (`vault_storage_io.dart`, with a Windows rename retry), IndexedDB on web (`vault_storage_web.dart`, database `keevault-<stage>`). `LocalVaultRepository` uses it, not `dart:io`.
- *KDF*: `createArgon2()` (`lib/kdf/`) is native FFI (`argon2_native_loader.dart`; on macOS it must look in the process, not force a dylib) or a Web Worker running vendored hash-wasm (`web/argon2/`). Desktop runs `verifyArgon2` (a known-answer self-test) at startup.
- *Web app shell*: `web/` has the hand-written `sw.template.js` (turned into `sw.js` by `tool/generate_sw.dart`), `flutter_bootstrap.js` (Trusted Types default policy, service worker registration, the loading page's download progress bar, which `tool/generate_sw.dart` gives the sizes of the files it measures; it lives in the build directory `b/<build id>/` and learns that path from its own URL, `window.kvBuildBase`, to tell Flutter's loader and engine where the program, renderer, assets and fonts are, and the Argon2 loader where its worker is: code that loads a file of its own must resolve it against that, not `<base href>`) and the fonts. `lib/web/` holds the update controller, connectivity monitor, single-active-tab coordinator (Web Locks) and browser helpers; every screen is linked in (nothing is loaded on demand, so every screen works offline and a screen cannot fail to load). The strict CSP and headers are defined once in `web_hosting/headers.js` (also generates the Lambda@Edge function). The dev stage is served locally only (`tool/dev_web.sh`).
- *First-visit page*: `web/index.html` holds a plain HTML page (`#kv-landing`) about Kee Vault for first-time visitors, search engines and AI agents, with JSON-LD in the head and `web/llms.txt` beside it (`test/landing_page_test.dart` keeps the price and links consistent). `web/landing_mode.js` (synchronous, in `<head>`) skips it for returning visitors (localStorage `kv.used`, kept by `lib/web/returning_visitor_flag.dart` from the account state) and for startup links. On the page, `flutter_bootstrap.js` downloads and initialises the engine but calls `runApp` only once a `#dest=` link is chosen, and passes the choice as `window.kvStartupChoice`, not in the address bar. `tool/generate_sw.dart --stage=` makes the stage's indexing head, `robots.txt` and `sitemap.xml` (only prod is indexed).
- *Links*: `lib/config/startup_link.dart` parses the `#dest=...` fragment of Kee Vault 1 style links once at startup (and clears it from the address bar), or the first-visit page's choice (`window.kvStartupChoice`); `StartupLinkHandler` acts on it. `dest=free` is new in Kee Vault 2 (use without an account). Create-account passes the email as a route argument, never in the URL.
- *Wide chrome*: in wide windows (`useWideChrome`, `lib/widgets/layout/layout_class.dart`) the main menu is a hamburger at the top left of every page (`wideAppBarLeading`, pinned to the top so it never moves) that opens a Material 3 modal side sheet (`showSideSheet`, `lib/widgets/layout/side_sheet.dart`); phones keep the bottom bar and bottom sheet (`mainBottomBar`, `toggleBottomDrawerVisibility`). `KeeVaultRouter` (`lib/config/router.dart`) makes pages pushed in wide windows slide in from the same side. The wide vault screen's first-run hint is `WideVaultIntro`.
- *Desktop shell*: `lib/desktop/window_controller.dart` (title with stage suffix, min/default size, saved bounds, close = save + lock + clear clipboard + quit, "Quit anyway?" on a failed save) over `window_manager`; `quit_lock.dart` is its wait-and-retry logic; Windows title bar theme via `window_theme.dart`. Native channels (all `com.keevault.keevault/...`): `secure_clipboard` (concealed/excluded clipboard formats), `os_lock` (screen lock signal), `window_theme` (Windows), `app_lifecycle` (macOS quit handshake). They are implemented in `linux/runner/`, `windows/runner/` and `macos/Runner/MainFlutterWindow.swift`; Linux uses D-Bus for the lock signal. Stage identity (app id, product name) comes from `KEEVAULT_ID_SUFFIX` / `KEEVAULT_NAME_SUFFIX` in the environment of `tool/build_desktop.sh`.

**Vault settings** (the settings stored inside the KDBX file, shared by every device and client): the plain Dart model is `lib/vault_settings/` (`VaultSettings.read` / `apply`, `VaultKdfSettings`; `Argon2BoostLevel` in `lib/argon2_params.dart`, the inverse of password strength). The screen is `lib/widgets/vault_settings.dart` (`VaultSettingsForm` edits a draft and has an always-visible Save button; `VaultSettingsWidget` connects it to `VaultCubit.applyVaultSettings`), reached only from the first tile of the Settings screen, route `Routes.vaultSettings`. A key derivation change gets a new salt, bumps `MasterKeyChanged` so other devices adopt it on merge, and refreshes the quick unlock KDF result (`QuickUnlocker.refreshKdfResult`, which keeps the expiry).

**Synced settings in the vault**: a setting that every device and client shares is a `SyncedSetting` (`lib/vault_settings/synced_setting.dart`), one Meta custom data key with its own `lastModified`, so settings merge one by one. Writes compare first and never happen as a side effect of saving (`LocalVaultRepository.beforeSave` writes no settings): do not write `KeeVault.Config` (it merges as a whole, newest wins) unless a value really changed. The password generator presets live in the vault (`KeeVault.GeneratorPresets`, mirrored into `KeeVault.Config` for Kee Vault 1; `lib/vault_settings/vault_generator_presets.dart`, the newer of the two places wins). The device's `generatorPresets` setting is only a cache: `SyncedAppSettings.adoptGeneratorPresets` refreshes it whenever a vault is loaded, and `GeneratorProfilesCubit.vaultWriter` (set to `VaultCubit.storeGeneratorPresets` in `kee_vault_app.dart`) stores edits in the open vault and saves it.

**Payments**: `lib/payment_service.dart` wraps `flutter_inapp_purchase`; only active when the matching `IAP_*` define is set.

**Import from other apps**: layers are bytes + name → `ImportInput` (decoding, zip, limits; `lib/import/input/`) → `ImportFormat.parse()` → `ImportBatch` (neutral model, plain Dart, no KDBX) → `ImportBatchToKdbx.build()` (`lib/import/kdbx_builder.dart`, in memory) → `VaultCubit.importExternal` → `KdbxFile.import(groupName:)` (kdbx.dart fork). Formats live in `lib/import/formats/`. To add one: implement `ImportFormat`, register it in `ImportFormats.all` (display order), add a fixture and a parser test under `test/import/formats/`, add its id to the matrix in `test/import/detection_test.dart`, and add its strings and an `ImportSource` entry in `lib/widgets/import/import_sources.dart`. Parsers never see KDBX. Nothing under `lib/import/` may import `dart:io` or `dart:isolate` except `*_io.dart` files, enforced by `test/import/web_safety_test.dart`. Never log or preview values: only format ids, counts, row numbers and issue codes.

**Kee browser extension (KeePassRPC server)**: `lib/kprpc/` answers the Kee extension in KeePassRPC's JSON-RPC protocol (DTO v2, revision 2 semantics. Layers: dispatcher `jsonrpc/`, DTOs `dto/`, matching `matching/`, placeholders `placeholders/`, service and write path `service/`, sessions `session/`, transports `transport/`, wiring `kprpc_controller.dart`, `app/` and `kprpc_ui_delegate.dart`. `KprpcVaultPort` (`service/vault_port.dart`) is the boundary to the app; `app/vault_port_adapter.dart` implements it over `VaultCubit`. Golden responses in `test/kprpc/golden/` are recorded from real KeePassRPC by `tool/kprpc_golden/run.sh`; SRP, challenge and encryption vectors in `test/kprpc/vectors/` come from `tool/kprpc_vectors/run.sh` (the extension's TypeScript client against KeePassRPC's C#); placeholder vectors from `tool/kprpc_placeholders/`. Regenerate them only with those scripts. Transports: on web, the DOM-event bridge (`transport/event_session.dart`, Kee Vault 1's wire format; only the tab with the active-tab lock hosts it; capability `supportsKeeEventBridge`); on Windows, macOS and Linux, a loopback WebSocket on `127.0.0.1` with KeePassRPC's SRP pairing (`transport/websocket_server_io.dart`, `session/secure_session.dart`; capability `supportsKeeWebSocketServer`). Advertised features are in `kprpc_features.dart`; the client must send `KPRPC_FEATURE_DTO_V2`. Never log payloads, tokens, keys or pairing codes. Kee settings sync (`KeeVault.Config.addon`) works on both transports: the event session returns it in `{dbs, config}`, the WebSocket session through `GetAddonSettings`, offered only with `BROWSER_SETTINGS_SYNC` (which KeePassRPC never advertises); writes use `UpdateAddonSettings` on both.
