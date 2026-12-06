# Kee Vault 2 codebase: where an SSH agent would integrate

All sources are files in the repository at `/home/luckyrat/dev/flutter/keevault2` (branch `feature/desktop-and-sync`, HEAD `ec034f2`), cited as repo-relative paths with line numbers, or in the local kdbx.dart checkout at `/home/luckyrat/dev/flutter/kdbx.dart`. Line numbers are from 2026-12-04.

## 1. KeePassRPC server (lib/kprpc/): the closest analogue and its reusable pattern

### Takeaway
`KprpcController` is a self-contained, capability-gated server object built once in `KeeVaultApp` after the first frame. It owns a transport (loopback WebSocket on desktop) with one session per connection, reads the vault only through a narrow synchronous port interface (`KprpcVaultPort`), asks the UI for things through a delegate interface (`KprpcUiDelegate`), listens to `VaultCubit.stream` for lock/unlock, and is told about quit through `_beforeExit`. An SSH agent can copy this structure almost one-for-one: `SshAgentController` + `SshAgentVaultPort` + `SshAgentUiDelegate` + transport files with a `_stub`/`_io` conditional import.

### Cited Findings
**Layering (from CLAUDE.md and the file list):** dispatcher `jsonrpc/`, DTOs `dto/`, matching `matching/`, placeholders `placeholders/`, service and writes `service/`, sessions `session/`, transports `transport/`, wiring `kprpc_controller.dart`, `app/` and `kprpc_ui_delegate.dart`. Total about 13k lines across lib/kprpc. — [CLAUDE.md](CLAUDE.md); [lib/kprpc/](lib/kprpc/)

**Controller (`lib/kprpc/kprpc_controller.dart`, 637 lines):**
- Constructor takes `vaultCubit`, `accountCubit`, `entryCubit`, `generatorProfilesCubit`, `delegate`, `settings` (a `KprpcSettingsSource`), plus injectable factories for tests (`serverFactory`, `keyStoreFactory`, `ticker`, ...). It reads `PlatformCapabilities.current` once into `capabilities`. — [kprpc_controller.dart:167-195](lib/kprpc/kprpc_controller.dart)
- `start()` builds the dispatcher, the `VaultCubitKprpcPort` adapter, registers `KprpcService`, subscribes to `vaultCubit.stream.listen(_onVaultState)` and `accountCubit.stream`, then starts the web event session if `supportsKeeEventBridge` and the desktop server (through a serialised op queue `_enqueueServerOp`) if `supportsKeeWebSocketServer`. — [kprpc_controller.dart:276-310](lib/kprpc/kprpc_controller.dart)
- Server start: if `settings.serverEnabled` is false, status `stopped`; otherwise binds via `_serverFactory`, then maps `KprpcServerStartStatus.started/addressInUse/unsupported/failed` to `KprpcServerStatus` and calls `delegate.reportPortConflict(port)` / `delegate.reportServerFailure()`. — [kprpc_controller.dart:430-463](lib/kprpc/kprpc_controller.dart)
- `restartServer()` (called by the settings UI when enabled/port changes) stops then starts on the serial queue. — [kprpc_controller.dart:414-428](lib/kprpc/kprpc_controller.dart)
- Per connection: `_onConnection` creates a `KprpcSecureSession` with `send`, `close`, `keyStore`, `pairingThrottle`, `onPairingRequested: delegate.showPairing`, and `handleJsonRpc`; tracks it in `_sessions`; on `connection.done` calls `session.transportClosed()` and removes it. — [kprpc_controller.dart:476-505](lib/kprpc/kprpc_controller.dart)
- UI-facing state is a `ValueNotifier<KprpcServerState>` (status, port, authorised session count, key-store persistence) exposed as `serverState`. — [kprpc_controller.dart:91-136, 252-272, 564-572](lib/kprpc/kprpc_controller.dart)
- Paired clients list / revoke for the settings screen: `pairedClients()`, `revokePairedClient()`. — [kprpc_controller.dart:531-557](lib/kprpc/kprpc_controller.dart)
- Quit: `notifyExiting()` sends EXITING to clients; called from `KeeVaultApp._beforeExit` before the vault is locked. — [kprpc_controller.dart:386-388](lib/kprpc/kprpc_controller.dart); [kee_vault_app.dart:352-358](lib/widgets/kee_vault_app.dart)
- `dispose()` cancels subscriptions, closes sessions, stops server, disposes notifiers. — [kprpc_controller.dart:577-600](lib/kprpc/kprpc_controller.dart)
- Logging rule: "Nothing logged here includes payloads, tokens, codes or keys." Extension reads do not count as user activity for the idle lock; writes do via `VaultCubit.onVaultSaved`. — [kprpc_controller.dart:8-10](lib/kprpc/kprpc_controller.dart)

**Lock/unlock tracking:** `KprpcSignalTracker` is a pure class that turns successive `VaultState`s into DATABASE_OPEN (not-loaded → `VaultLoaded`), DATABASE_CLOSED (`VaultLoaded` → not loaded), and DATABASE_SAVED. "Open" is simply `state is VaultLoaded`. — [lib/kprpc/app/kprpc_signal_tracker.dart:1-53](lib/kprpc/app/kprpc_signal_tracker.dart)

**Vault port (read boundary):** `KprpcVaultPort` is an interface whose members are "synchronous and cheap": `KdbxFile? get openFile` (null when locked, re-read on every request), identity, addon settings, generator, app version, platform; UI actions `requestUnlock()`, `focusApp()`, `openEntry(uuid)`, `openGroup(uuid)`, `notifyEntryProblem`; and one write path `Future<T> applyChange<T>(T Function(KdbxFile) change, {String? entryUuid})`. Tests use `FakeKprpcVaultPort`. — [lib/kprpc/service/vault_port.dart:1-94](lib/kprpc/service/vault_port.dart)

**Port adapter:** `VaultCubitKprpcPort` implements `openFile` as `state is VaultLoaded ? state.vault.files.current : null`; writes go through a `KprpcWriteQueue` that waits for the vault to be idle and for an unsaved edit of the same entry, then calls `vaultCubit.applyExternalChange`. — [lib/kprpc/app/vault_port_adapter.dart:42-115, 221-230](lib/kprpc/app/vault_port_adapter.dart); [lib/kprpc/service/write_queue.dart](lib/kprpc/service/write_queue.dart)

**UI delegate interface:** `KprpcUiDelegate` has `requestUnlock()` ("Brings the window or tab forward and shows the 'Kee wants to fill, unlock Kee Vault' banner"), `focusApp()`, `openEntry`, `openGroup`, `notifyEntryProblem`, `showGenerator`, `Future<void> showPairing(KprpcPairingRequest)` (dialog closes when `request.done` completes), `reportPortConflict(int)`, `reportServerFailure()`. A `KprpcNoopUiDelegate` cancels pairing at once. — [lib/kprpc/kprpc_ui_delegate.dart:9-77](lib/kprpc/kprpc_ui_delegate.dart)

**UI delegate implementation (approval prompt pattern):** `KeeUiDelegate({navigatorKey, DesktopWindow? window})` gets a `BuildContext` from `navigatorKey.currentState?.overlay?.context`; `requestUnlock()` calls `window?.focus()`, shows a `MaterialBanner`, and subscribes to `VaultCubit.stream` to hide it when `VaultLoaded` arrives. `showPairing` calls `window?.focus()` then `showDialog`. — [lib/widgets/kee/kee_ui_delegate.dart:27-78, 165-190](lib/widgets/kee/kee_ui_delegate.dart); pairing dialog in [lib/widgets/kee/kprpc_pairing_dialog.dart](lib/widgets/kee/kprpc_pairing_dialog.dart)

**Settings source:** device-local keys `kprpcServerEnabled` (default true) and `kprpcServerPort` read through `Settings.getValue` (flutter_settings_screens) behind a `KprpcSettingsSource` interface so tests can substitute. — [lib/kprpc/app/kprpc_settings.dart:1-46](lib/kprpc/app/kprpc_settings.dart)

**Transport abstraction and web safety:** `websocket_server.dart` is platform-neutral and uses `import 'websocket_server_stub.dart' if (dart.library.io) 'websocket_server_io.dart' as impl;`. The stub's `start()` returns `KprpcServerStartResult.unsupported`. — [lib/kprpc/transport/websocket_server.dart:1-18](lib/kprpc/transport/websocket_server.dart); [websocket_server_stub.dart:1-26](lib/kprpc/transport/websocket_server_stub.dart)
- The IO server binds `InternetAddress.loopbackIPv4` with `shared: false`; limits message size (16 MiB) and connections (16). — [websocket_server_io.dart:91-100](lib/kprpc/transport/websocket_server_io.dart); [websocket_server.dart:34-43](lib/kprpc/transport/websocket_server.dart)
- Pairing keys are stored via `biometric_storage` with `authenticationRequired: false` (Windows Credential Manager / macOS Keychain / libsecret), with an in-memory fallback after a 10 s timeout. — [lib/kprpc/session/paired_key_store_secure_io.dart:3-37](lib/kprpc/session/paired_key_store_secure_io.dart); [kprpc_controller.dart:507-529](lib/kprpc/kprpc_controller.dart)

**App wiring:** `_KeeVaultAppState.initState` calls `_initDesktopWindow()` on desktop and `_scheduleKprpcInit()`; the latter returns early unless `supportsKeeEventBridge || supportsKeeWebSocketServer`, waits for a frame with a navigator overlay context, then `_initKprpc` builds the controller with `BlocProvider.of<VaultCubit>(context)`, `KeeUiDelegate(navigatorKey, window: _desktopWindow?.window)` and `FlutterKprpcSettingsSource()`, awaits `start()`, and publishes it through `_keeController` (`ValueNotifier<KprpcController?>`, consumed by `KeeControllerScope`). `dispose()` disposes it. — [lib/widgets/kee_vault_app.dart:145-158, 297-339, 411-423](lib/widgets/kee_vault_app.dart); [lib/widgets/kee/kee_scope.dart](lib/widgets/kee/kee_scope.dart)

### Inferences
- An `SshAgentController` should be a sibling of `KprpcController`, initialised by a parallel `_scheduleSshAgentInit()` in `kee_vault_app.dart` (same post-frame pattern, same `_desktopWindow?.window` for focus), exposed via its own scope/notifier, disposed in `dispose()`, and told about quit in `_beforeExit`.
- Copy the port pattern: an `SshAgentVaultPort` with `KdbxFile? get openFile` (plus maybe `requestUnlock()`/`focusApp()`), implemented by an adapter over `VaultCubit`. The protocol layer (message parsing, key loading, signing) then stays plain Dart and testable with a fake port, as `test/kprpc/service` does.
- The SSH agent has a different lock semantics from KPRPC: KPRPC keeps serving metadata while locked, but an agent must drop decrypted private keys on `VaultLoaded` → not loaded. `KprpcSignalTracker`'s open/closed edge detection is the template for "load keys on open, wipe on close". A save or merge (DATABASE_SAVED edge) is the trigger to re-scan entries for changed keys.
- Approval prompts ("allow ssh to use key X?", KeeAgent's "confirm" constraint) fit the `showPairing` shape: a `Future<bool>` delegate method that calls `window.focus()` and `showDialog`, and must resolve if the request is abandoned (client disconnects), as `KprpcPairingRequest.done` does.
- Unlike KPRPC there is no pairing/SRP: SSH agent sockets rely on filesystem permissions (Unix) or pipe ACLs (Windows); the controller would not need `secure_session.dart` or a key store.

### Gaps
- I did not read `secure_session.dart`, `dispatcher.dart` or `kprpc_service.dart` in full; their internals are not needed for the SSH agent pattern beyond the interfaces above.

## 2. PlatformCapabilities, KeeVaultPlatform and web-safe conditional imports

### Takeaway
Adding `supportsSshAgent` is a three-line change in `lib/config/platform_capabilities.dart` (field, doc comment, value in `forPlatform`), set to `isDesktop`, mirroring `supportsKeeWebSocketServer`. All agent socket code must live behind a `_stub`/`_io` conditional import because `dart:io` is banned on web paths.

### Cited Findings
- `PlatformCapabilities` is a const class with required bool fields; `static PlatformCapabilities current = PlatformCapabilities.detect();` is mutable for tests; `forPlatform({isWeb, isAndroid, isIOS, isWindows, isMacOS, isLinux, iapGooglePlay, iapAppleAppStore, channel})` computes `isDesktop = isWindows || isMacOS || isLinux` and sets e.g. `supportsKeeWebSocketServer: isDesktop`, `supportsOsLockSignal: isDesktop`. — [lib/config/platform_capabilities.dart:6-26, 78-80, 86-139](lib/config/platform_capabilities.dart)
- The `channel` parameter already distinguishes a Mac App Store build (`channel != 'mas'`) for `usesChargebee`, so a capability can depend on distribution channel. — [platform_capabilities.dart:115-116](lib/config/platform_capabilities.dart)
- `KeeVaultPlatform` wraps `dart:io` `Platform` with a web guard (`platform_noop.dart` / `platform_web.dart` conditional import) and exposes `isDesktop`, `environment` (empty on web), `operatingSystem`. — [lib/config/platform.dart:1-27](lib/config/platform.dart)
- CLAUDE.md: code that can run on the web must not import `dart:io` directly or transitively; split by conditional import on `dart.library.js_interop` / `dart.library.io` (stub, `_io`, `_web` files as `lib/storage/`, `lib/kdf/`, `lib/files/`, `lib/web/` do); do not branch on `Platform` for things a capability describes. — [CLAUDE.md](CLAUDE.md)
- Example of the pattern: `lib/lock/os_lock_signal.dart` is one line: `import 'os_lock_signal_io.dart' if (dart.library.js_interop) 'os_lock_signal_web.dart' as impl;` — [lib/lock/os_lock_signal.dart:1-4](lib/lock/os_lock_signal.dart)
- Settings screen gates groups on capabilities: `if (PlatformCapabilities.current.supportsKeeWebSocketServer) const KeeDesktopSettingsGroup(),`. — [lib/widgets/settings.dart:269-271](lib/widgets/settings.dart)
- There is a import-layer test that enforces no `dart:io` under `lib/import/` except `*_io.dart` (`test/import/web_safety_test.dart`); a similar test could guard `lib/ssh_agent/`. — [CLAUDE.md](CLAUDE.md)

### Inferences
- A possible split: `supportsSshAgent: isDesktop` (or `isDesktop && channel != 'mas'` if the Mac App Store sandbox makes a usable socket path impractical; see section 8). Possibly a second flag for the Windows Pageant/named-pipe transport if it is ever narrower.
- Suggested layout: `lib/ssh_agent/` with plain-Dart protocol/key code, `transport/agent_listener.dart` + `agent_listener_stub.dart` + `agent_listener_io.dart` (Unix socket, `dart:io`) + Windows-specific code reached through a native channel or FFI.

### Gaps
- None in the codebase; the exact capability policy for macOS sandboxing is a product decision.

## 3. Desktop shell, native channels and OS lock

### Takeaway
Native integrations use hand-written platform channels named `com.keevault.keevault/<name>`, registered in each runner (`windows/runner/flutter_window.cpp`, `linux/runner/my_application.cc`, `macos/Runner/MainFlutterWindow.swift`). The Windows runner already routes top-level window messages to channel objects (`os_lock_->OnWindowMessage`), which is the natural hook for a Pageant `WM_COPYDATA` listener, though Pageant compatibility needs its own hidden window of class "Pageant". Window focus for approval prompts is `DesktopWindow.focus()` (window_manager show+focus).

### Cited Findings
- `DesktopWindow` interface: `initialize`, `screens`, `onCloseRequested`, `onQuitRequested`, `onBoundsChanged`, `destroy()`, `focus()`. `DesktopWindowController` takes `lockAndSave`, `confirmQuitAnyway`, `discardSecrets` (clipboard clear), `beforeExit`. — [lib/desktop/window_controller.dart:10-38, 62-105](lib/desktop/window_controller.dart)
- `focus()` is implemented as `windowManager.show(); windowManager.focus();`. — [lib/desktop/window_platform_native.dart:101-104](lib/desktop/window_platform_native.dart)
- Conditional import for window: `window_platform.dart` (1 line) picks `window_platform_native.dart` or `window_platform_stub.dart`. — [lib/desktop/](lib/desktop/)
- Quit flow: `_lockForQuit` → `lockForQuit(...)` (wait-and-retry in `quit_lock.dart`); `_beforeExit` notifies KPRPC and deletes temporary attachment copies. — [lib/widgets/kee_vault_app.dart:277-358](lib/widgets/kee_vault_app.dart); [lib/desktop/quit_lock.dart](lib/desktop/quit_lock.dart)
- Windows runner: `FlutterWindow::OnCreate` constructs `SecureClipboardChannel`, `OsLockChannel`, `WindowThemeChannel` after `RegisterPlugins`; `FlutterWindow::MessageHandler` forwards messages to `os_lock_->OnWindowMessage(message, wparam)` before `Win32Window::MessageHandler`. — [windows/runner/flutter_window.cpp:27-34, 60-83](windows/runner/flutter_window.cpp)
- Windows `OsLockChannel` is an `EventChannel` that calls `WTSRegisterSessionNotification(window_, NOTIFY_FOR_THIS_SESSION)` and emits on `WM_WTSSESSION_CHANGE` / `WTS_SESSION_LOCK`. — [windows/runner/os_lock.cpp:1-50](windows/runner/os_lock.cpp)
- Windows runner files: `flutter_window.cpp/h`, `win32_window.cpp/h`, `os_lock.cpp/h`, `secure_clipboard.cpp/h`, `window_theme.cpp/h`, `stage_identity.h.in`, `runner.exe.manifest`, `CMakeLists.txt`. — [windows/runner/](windows/runner/)
- Linux runner registers only `secure_clipboard_register(fl_engine_get_binary_messenger(...))` beside the generated plugins; the Linux OS-lock signal is done in Dart over D-Bus (`package:dbus`): logind `Lock` on the system bus and `ActiveChanged` from `org.freedesktop.ScreenSaver` / `org.gnome.ScreenSaver`. — [linux/runner/my_application.cc:93-95](linux/runner/my_application.cc); [lib/lock/os_lock_signal_linux.dart:32-96](lib/lock/os_lock_signal_linux.dart)
- macOS: `MainFlutterWindow.swift` holds `SecureClipboard` (method channel), `OsLockEvents` (event channel) and `AppLifecycle` (quit handshake `quitRequested`). — [macos/Runner/MainFlutterWindow.swift:5-16, 25-170](macos/Runner/MainFlutterWindow.swift)
- Windows/macOS lock signal goes through `EventChannel('com.keevault.keevault/os_lock')`; Linux uses `linuxOsLockSignal()`. — [lib/lock/os_lock_signal_io.dart:1-20](lib/lock/os_lock_signal_io.dart)
- OS lock → app lock: `IdleLockController(lock: _autoLock, settings: idleLockSettingsFromAppSettings, osLockSignal: supportsOsLockSignal ? osLockSignal() : null)`; `_autoLock` pops routes and calls `vaultCubit.autoLock()`, which saves dirty changes locally then emits a locked state. — [lib/widgets/kee_vault_app.dart:378-410](lib/widgets/kee_vault_app.dart); [lib/cubit/vault_cubit.dart:1279-1300](lib/cubit/vault_cubit.dart)
- `VaultCubit.lock()` clears the clipboard, locks quick unlock and emits `VaultLocalFileCredentialsRequired('locked', false)`; `signout()` emits `VaultInitial`. — [lib/cubit/vault_cubit.dart:1362-1376](lib/cubit/vault_cubit.dart)

### Inferences
- Because every lock path ends in a non-`VaultLoaded` state, an SSH agent listening to `VaultCubit.stream` gets OS-lock, idle-lock, manual lock and sign-out for free; no separate os_lock wiring is needed. An optional "remove keys from agent on OS lock even if vault stays unlocked" would subscribe to `osLockSignal()` directly.
- Windows named pipe server (`\\.\pipe\openssh-ssh-agent`): Dart's `dart:io` has no named pipe server API (inference; not verified here), so it needs either `dart:ffi` to Win32 (`CreateNamedPipeW`, `ConnectNamedPipe`, `GetNamedPipeClientProcessId`) or a C++ channel in `windows/runner/` alongside `os_lock.cpp`. Pageant compatibility requires a hidden window with class name "Pageant" handling `WM_COPYDATA` plus a shared memory map; that window must be created in the runner (new `pageant.cpp`), since `FlutterWindow::MessageHandler` only receives messages for the Flutter window itself.
- Peer credentials (which process is asking, for the approval prompt and logs) would need native code on all platforms (`SO_PEERCRED`/`getsockopt` on Linux, `LOCAL_PEERPID`/`getpeereid` on macOS, `GetNamedPipeClientProcessId` on Windows). No existing code does this; the existing `ffi` package is only a transitive dependency (via argon2_ffi_base), per [pubspec.lock:318](pubspec.lock).
- Bringing the window to front: `window?.focus()` exists, but Windows focus-stealing prevention may only flash the taskbar; the existing KPRPC code accepts that. Consider a system notification fallback (not present in the codebase today).

### Gaps
- Whether Dart `dart:io` supports `InternetAddress(path, type: InternetAddressType.unix)` server sockets on Windows was not checked here (codebase has no unix-socket use to point to). Other researchers should confirm.

## 4. Vault model, entries, attachments, custom data and settings

### Takeaway
The open vault is `(vaultCubit.state as VaultLoaded).vault.files.current` (a `KdbxFile`). Entries expose `binaryEntries`/`getBinary`/`createBinary(isProtected,name,bytes)`/`removeBinary`, string fields via `getString`/`setString`, and per-entry `customData` (`KdbxObjectCustomData`, a plain string map). Meta custom data has per-key `lastModified` and is the home of `SyncedSetting`s. The app already supports attachments in the entry editor (file picker → `EntryCubit.attachFile`), always unprotected. There is no entry "type"/template system; SSH keys imported from Bitwarden/1Password become plain entries with custom fields "Public key"/"Private key".

### Cited Findings
**Vault state and subscriptions**
- `VaultLoaded` and its subclasses (`VaultRefreshing`, `VaultUpdatingLocalFromRemote`, `VaultUpdatingLocalFromAutofill`, `VaultRefreshCredentialsRequired`, `VaultBackgroundError`, `VaultSaving`, `VaultReconcilingUpload`, `VaultUploadCredentialsRequired`, `VaultChangingPassword`) all count as open; locked states include `VaultLocalFileCredentialsRequired`, `VaultInitial`, etc. — [lib/cubit/vault_state.dart:8-124](lib/cubit/vault_state.dart)
- Components subscribe by `vaultCubit.stream.listen(...)` (controller, port adapter, UI delegate). — [kprpc_controller.dart:301-304](lib/kprpc/kprpc_controller.dart); [vault_port_adapter.dart:55-60](lib/kprpc/app/vault_port_adapter.dart); [kee_ui_delegate.dart:68-70](lib/widgets/kee/kee_ui_delegate.dart)
- External writes: `VaultCubit.applyExternalChange<T>(T Function(KdbxFile) change)` refuses when not loaded or busy (`VaultExternalChangeRefused`), runs `change`, then `save(user)`; `backupGeneratedPassword` shows a wait-while-busy loop around it. — [lib/cubit/vault_cubit.dart:1485-1530](lib/cubit/vault_cubit.dart)

**kdbx.dart fork API (local checkout `/home/luckyrat/dev/flutter/kdbx.dart`, branch `feature/argon2id`, commit `ca33794`; the app's `pubspec.lock` resolves `d0ebc46` from master)**
- `pubspec.yaml` depends on `kdbx` from `https://github.com/kee-org/kdbx.dart.git` ref `master`; the `dependency_overrides` for `kdbx` (path `../kdbx.dart/`) is commented out. — [pubspec.yaml:28-31, 147-155](pubspec.yaml); [pubspec.lock:667-669](pubspec.lock)
- Entry binaries: `Iterable<MapEntry<KdbxKey, KdbxBinary>> get binaryEntries`, `KdbxBinary? getBinary(KdbxKey)`, `KdbxBinary createBinary({required bool isProtected, required String name, required Uint8List bytes})` (adds to the file's binary pool `ctx.addBinary`, de-duplicates names with `_uniqueBinaryName`), `void removeBinary(KdbxKey)` (pool entry kept because history references it). — [kdbx.dart lib/src/kdbx_entry.dart:489-603](../kdbx.dart/lib/src/kdbx_entry.dart)
- `KdbxBinary` has `isInline`, `isProtected`, `value` (Uint8List); KDBX4 inner-header flag bit 0x01 = protected. — [kdbx.dart lib/src/kdbx_binary.dart:11-61](../kdbx.dart/lib/src/kdbx_binary.dart)
- Binary pool: `KdbxReadWriteContext.addBinary`, `findBinaryByValue`, `findBinaryId`, `removeBinary`, `removeUnusedBinaries`. — [kdbx.dart lib/src/kdbx_format.dart:70-110](../kdbx.dart/lib/src/kdbx_format.dart)
- Entry custom data: `KdbxObjectCustomData` is a `Map<String,String>` with `[]`, `[]=` (inside `modify`), `containsKey`, `remove`, `overwriteFrom`; entries also have `setCustomData(key, value)` / `getCustomData`. — [kdbx.dart lib/src/kdbx_custom_data.dart:6-50](../kdbx.dart/lib/src/kdbx_custom_data.dart); [kdbx_entry.dart setCustomData](../kdbx.dart/lib/src/kdbx_entry.dart)
- Meta custom data: `KdbxMetaCustomData` items are `({String value, DateTime? lastModified})`; Meta also holds `KeePassRPC.Config` and `KeeVault.Config` JSON blobs. — [kdbx.dart lib/src/kdbx_custom_data.dart:52-80](../kdbx.dart/lib/src/kdbx_custom_data.dart); [kdbx_meta.dart:100, 200-242](../kdbx.dart/lib/src/kdbx_meta.dart)

**Merge semantics (relevant to KeeAgent.settings attachment vs custom data)**
- Entry merge is whole-entry, newest wins: if the other entry was modified later, `_overwriteFrom` replaces all strings, all binaries (re-pooled via `findBinaryByValue ?? addBinary`), the entry custom data (`customData.overwriteFrom`) and times; otherwise the other version is added to history if unknown. Histories are unioned by modification time. — [kdbx.dart lib/src/kdbx_entry.dart:105-145, 616-666](../kdbx.dart/lib/src/kdbx_entry.dart)
- Meta custom data merges per key by modification date (`mergeKdbxMetaCustomDataWithDates`). — [kdbx.dart lib/src/kdbx_meta.dart:312-345](../kdbx.dart/lib/src/kdbx_meta.dart)

**Attachments in the app**
- Entry editor: `_attachFile` uses `FilePicker.pickFile(type: FileType.any)` and `cubit.attachFile(fileName, bytes)`; the attachment list renders `BinaryCardWidget` per `entry.binaryMapEntries`. — [lib/widgets/entry.dart:119-170, 539-546, 695](lib/widgets/entry.dart); [lib/widgets/binaries.dart:146-210](lib/widgets/binaries.dart)
- `EntryCubit.attachFile` / `removeFile` edit `binaryMapEntries` in the view model; `EditEntryViewModel.commit` diffs and calls `entry.createBinary(isProtected: false, ...)` for new ones and `removeBinary` for removed ones. — [lib/cubit/entry_cubit.dart:268-282](lib/cubit/entry_cubit.dart); [lib/model/entry.dart:472-535, 590-596](lib/model/entry.dart)
- `AttachmentSourceKdbx.attachFile` also uses `isProtected: false`. — [lib/widgets/binaries.dart:23-33](lib/widgets/binaries.dart)

**Entry editor structure / per-entry integration settings**
- `EntryWidget` (923 lines) builds field editors (`StringEntryFieldEditor`, `ObscuredEntryFieldEditor`), TOTP, attachments, `LabelsWidget`, then `IntegrationSettingsWidget()` (the per-entry Kee browser settings, 226 lines). — [lib/widgets/entry.dart:44, 520-615, 758-905](lib/widgets/entry.dart); [lib/widgets/entry_integration_settings.dart:10-30](lib/widgets/entry_integration_settings.dart)
- View models: `EntryViewModel` / `EditEntryViewModel` in `lib/model/entry.dart` (603 lines), fields in `lib/model/field.dart`. — [lib/model/entry.dart:53-120, 377-420](lib/model/entry.dart)

**Existing SSH-related code (grep for ssh/KeeAgent/pageant/agent)**
- No SSH agent, KeeAgent or Pageant code exists. The only SSH references are in import: `ImportItemKind.sshKey` — [lib/import/import_batch.dart:4](lib/import/import_batch.dart); Bitwarden `_addSshKey` adds custom fields "Public key", "Private key" (protected) and "Fingerprint" — [lib/import/formats/bitwarden.dart:121, 191-192, 312-317](lib/import/formats/bitwarden.dart); 1Password 1PUX type `114` → sshKey, `sshKey` field type marked protected — [lib/import/formats/onepassword_1pux.dart:71, 199, 238](lib/import/formats/onepassword_1pux.dart); the KDBX builder gives sshKey entries `KdbxIcon.TerminalEncrypted` — [lib/import/kdbx_builder.dart:420](lib/import/kdbx_builder.dart); [test/import/kdbx_builder_test.dart:350](test/import/kdbx_builder_test.dart); LastPass "ssh key" is treated as a login type — [lib/import/formats/lastpass_csv.dart:82](lib/import/formats/lastpass_csv.dart); `importKindSshKey` plural string — [lib/generated/l10n_en.dart:2261](lib/generated/l10n_en.dart).

**Settings**
- `SyncedSetting<T>({key, defaultValue, encode, decode})` stores one Meta custom data key with its own `lastModified`; `read` never writes; `write` compares first, stamps `lastModified`, bumps `settingsChanged`. Plain Dart, web-safe. — [lib/vault_settings/synced_setting.dart:1-67](lib/vault_settings/synced_setting.dart)
- `VaultSettings` (`read`/`apply(KdbxFile, VaultSettings)` returning `VaultSettingsChanges`) in `lib/vault_settings/vault_settings.dart` (458 lines). — [lib/vault_settings/vault_settings.dart:32-120, 270](lib/vault_settings/vault_settings.dart)
- `SyncedAppSettings.adoptGeneratorPresets` refreshes a device cache from the vault on load. — [lib/config/synced_app_settings.dart:14-86](lib/config/synced_app_settings.dart)
- Device-local settings use `Settings.getValue<T>(key)` from `flutter_settings_screens` (git fork `Juggler98/flutter_settings_screens`). — [pubspec.yaml:40-43](pubspec.yaml); [lib/kprpc/app/kprpc_settings.dart:39-45](lib/kprpc/app/kprpc_settings.dart)

### Inferences
- KeeAgent stores per-entry settings in an attachment named `KeeAgent.settings` and keys as attachments or as references to fields; Kee Vault can read these via `getBinary(KdbxKey('KeeAgent.settings'))` with no fork changes. Because entry merge is whole-entry newest-wins for strings, binaries and entry custom data alike, choosing an attachment vs entry custom data makes no difference to merge behaviour; the choice is about KeeAgent/KeePassXC compatibility (KeePassXC also reads `KeeAgent.settings`; outside this codebase, to be confirmed by other research).
- The app currently always writes attachments with `isProtected: false`. If the plan creates a key attachment, it may want `isProtected: true` via `entry.createBinary(isProtected: true, ...)`; the editor's commit path (`lib/model/entry.dart:510-520`) would recreate a protected binary as unprotected if the user re-adds it, worth checking when editing.
- Writes from the agent (e.g. storing generated settings) should go through a write queue + `applyExternalChange`, as KPRPC does, rather than mutating the file directly.
- Agent-wide preferences that should follow the user across devices (e.g. "confirm every use by default") fit `SyncedSetting`; per-device ones (enable agent, socket path, Pageant on/off) fit device-local `Settings` keys like `kprpcServerEnabled`.
- Imported Bitwarden/1Password SSH keys land as "Private key" protected string fields, so a key-source resolver that can read a key from a named string field (KeeAgent's "location: attachment or file") would immediately serve imported keys; adding a KeeAgent.settings attachment at import time is an optional extension point in `lib/import/kdbx_builder.dart:420`.

### Gaps
- I did not verify whether `KdbxEntry.cloneInto(..., toHistoryEntry: true)` duplicates or shares binaries; not essential.
- No entry template/type concept exists (only `ImportItemKind` at import time and icons), so any "SSH key entry" UI would be new.

## 5. Crypto dependencies and reuse for key formats

### Takeaway
Available: `pointycastle ^4.0.0` (RSA signer, ECDSA signer, NIST P-256/384/521 curves, AES and modes, Blowfish block cipher, PBKDF2, scrypt, HKDF, pure-Dart Argon2), `crypto ^3.0.3` (SHA-1/256/512, HMAC), native `argon2_ffi` (Argon2d and Argon2id now verified at startup), `archive`, `convert`, `dart_jsonwebtoken`. Not available: Ed25519 (no package; pointycastle 4.0.0 has no EdDSA) and bcrypt_pbkdf (pointycastle has plain Blowfish but not the EksBlowfish key schedule).

### Cited Findings
- Direct dependencies include `pointycastle: ^4.0.0`, `crypto: ^3.0.3`, `argon2_ffi` (git, kee-org), `argon2_ffi_base: ^1.1.1`, `dart_jsonwebtoken`, `srp` (git), `convert`, `archive: ^4.5.2`, `dbus: ^0.8.0`, `uuid`. — [pubspec.yaml:23-140](pubspec.yaml)
- pointycastle 4.0.0 contents: `block/` aes, aes_fast, blowfish, camellia, des, rc2, twofish; `signers/` ecdsa_signer, pss_signer, rsa_signer; `key_derivators/` argon2, pbkdf2, scrypt, hkdf, concat_kdf, ecdh_kdf, pkcs12, pkcs5s1; `ecc/curves/` include secp256r1, secp384r1, secp521r1. No file mentions ed25519/eddsa except the OID database. — [~/.pub-cache/hosted/pub.dev/pointycastle-4.0.0/lib](file:///home/luckyrat/.pub-cache/hosted/pub.dev/pointycastle-4.0.0/lib)
- kdbx.dart's own dependencies: crypto, pointycastle ^4.0.0, xml, uuid, archive, argon2_ffi_base, etc. (no Ed25519 library). — [kdbx.dart pubspec.yaml](../kdbx.dart/pubspec.yaml)
- Argon2: `createArgon2()` → `FlutterArgon2.argon2Async(Argon2Arguments)` runs native Argon2 in `compute`; throws `StateError` on a NULL or wrong-length result; type is a parameter (0 = d, 2 = id). Desktop startup self-test checks Argon2d and Argon2id known answers. — [lib/kdf/argon2_ffi.dart:8-45](lib/kdf/argon2_ffi.dart); [lib/kdf/argon2_self_test.dart:7-34](lib/kdf/argon2_self_test.dart)
- Commit `5599691` "Support Argon2id KDBX vaults" states kdbx.dart and argon2_ffi derive Argon2id correctly on branch `feature/argon2id`, and that `pubspec.lock` still pins master. — `git show 5599691`

### Inferences
- PPK v3 (Argon2id/Argon2i/Argon2d + AES-256-CBC + HMAC-SHA-256) can reuse `createArgon2()` (types 0 and 2 verified; type 1 Argon2i depends on the native lib) plus pointycastle AES-CBC and `crypto` HMAC; that code would be desktop-only anyway, so the native path suffices.
- OpenSSH `bcrypt` KDF needs a bcrypt_pbkdf implementation (EksBlowfish over SHA-512); pointycastle's `BlowfishEngine` cannot be reused directly since the expensive key setup is different. A small pure-Dart port or a new dependency is needed.
- Ed25519 signing needs a new dependency (e.g. `cryptography`/`pinenacl`/`ed25519_edwards`) or FFI; this is the main crypto gap. RSA (`rsa-sha2-256/512` via `RSASigner` with SHA-256/512 digests) and ECDSA P-256/384/521 (`ECDSASigner`, deterministic k via `HMac`) are covered by pointycastle.

### Gaps
- Did not check whether pointycastle 4.0.0's `ECDSASigner` supports RFC 6979 deterministic nonces in this version (it historically does, via a `Mac` parameter, but not verified here).

## 6. Settings screen and localisation

### Takeaway
An "SSH agent" device settings group belongs in `lib/widgets/settings.dart` next to `KeeDesktopSettingsGroup` (line 271), gated on the new capability, implemented in its own widget file like `lib/widgets/kee/kee_settings.dart`. Strings go in `lib/l10n/intl_en.arb`, regenerated with `flutter gen-l10n`.

### Cited Findings
- Settings screen order: vault settings tile (`Routes.vaultSettings`), theme, `WebStorageSettingsGroup` (web), `KeeWebSettingsGroup`, `KeeDesktopSettingsGroup`, device autofill, auto-lock (with `autoLockOnOsLock` when `supportsOsLockSignal`), clipboard, quick sign-in, general. — [lib/widgets/settings.dart:228-400](lib/widgets/settings.dart)
- `KeeDesktopSettingsGroup` uses `SwitchSettingsTile(settingKey: kprpcServerEnabledSettingKey, ...)` and a port text tile, calling `KeeControllerScope.read(context).restartServer()` on change, and lists paired clients. — [lib/widgets/kee/kee_settings.dart:106-200](lib/widgets/kee/kee_settings.dart)
- Vault-shared settings screen: `lib/widgets/vault_settings.dart` (`VaultSettingsForm` / `VaultSettingsWidget` → `VaultCubit.applyVaultSettings`), reached from the first Settings tile. — [CLAUDE.md](CLAUDE.md); [lib/widgets/settings.dart:234-245](lib/widgets/settings.dart)
- Localisation rules: add keys to `lib/l10n/intl_en.arb`; messages with more than one placeholder need an `@key` entry listing placeholders in order (example `@importGroupName`); no `S.current` (use `CurrentStrings.current` without context); commit regenerated `lib/generated/`. The arb has 46 `kee*` keys as a precedent for a feature-prefixed family (e.g. `sshAgent*`). — [CLAUDE.md](CLAUDE.md); [lib/l10n/intl_en.arb:755-763](lib/l10n/intl_en.arb)

### Inferences
- Per-entry SSH agent options (KeeAgent settings: "allow use", "add at unlock", "confirm", lifetime, key location) fit a new section in `EntryWidget` beside `IntegrationSettingsWidget()` (entry.dart:612), with view-model support in `lib/model/entry.dart` and `EntryCubit`.
- Any vault-wide synced SSH preference would be a new row in `VaultSettingsForm`.

### Gaps
- None.

## 7. Packaging and permissions

### Takeaway
Linux Flatpak finish-args currently allow network, display, IPC, DRI and three D-Bus names; an agent socket must live where SSH clients outside the sandbox can reach it (e.g. `$XDG_RUNTIME_DIR/app/<app-id>/` is shared). macOS builds are App Sandboxed (both Debug and Release entitlements), with network client+server. Windows MSIX declares only `internetClient`.

### Cited Findings
- Flatpak `finishArgs` in the generator: `--share=network`, `--socket=wayland`, `--socket=fallback-x11`, `--share=ipc`, `--device=dri`, `--talk-name=org.freedesktop.ScreenSaver`, `--talk-name=org.gnome.ScreenSaver`, `--system-talk-name=org.freedesktop.login1`; generated manifests in `flatpak/{dev,beta,prod}/*.yml` say "Do not edit; change the generator and regenerate" and are "Not built with flatpak-builder yet". Runtime is `org.gnome.Platform` 49. — [tool/flatpak/generate.dart:15-26, 73-101](tool/flatpak/generate.dart); [flatpak/prod/com.keevault.keevault.yml:1-16](flatpak/prod/com.keevault.keevault.yml)
- App id base is in `flatpak/app_id.txt` (provisional). — [CLAUDE.md](CLAUDE.md)
- macOS `DebugProfile.entitlements` and `Release.entitlements`: `com.apple.security.app-sandbox` true, `network.client` true, `network.server` true, `files.user-selected.read-write` true, `keychain-access-groups`; Debug adds `cs.allow-jit`. — [macos/Runner/DebugProfile.entitlements](macos/Runner/DebugProfile.entitlements); [macos/Runner/Release.entitlements](macos/Runner/Release.entitlements)
- MSIX: `pubspec.yaml` `msix_config` has `capabilities: internetClient`, `identity_name: com.keevault.keevault`, `build_windows: false`; `tool/build_desktop.sh` passes per-stage `--display-name` and `--identity-name` and makes an unsigned MSIX unless `MSIX_CERTIFICATE_PATH` is set. — [pubspec.yaml:228-237](pubspec.yaml); [tool/build_desktop.sh:58-93](tool/build_desktop.sh)
- The `channel` value `mas` (Mac App Store) is already anticipated in capabilities. — [lib/config/platform_capabilities.dart:115-116](lib/config/platform_capabilities.dart)

### Inferences
- Linux/Flatpak: binding a Unix socket in `$XDG_RUNTIME_DIR/app/$FLATPAK_ID/` needs no new finish-arg, but the user must set `SSH_AUTH_SOCK` to that path; using the system `ssh-agent` socket path would need `--filesystem=xdg-run/...` access. Also `--filesystem=~/.ssh:ro` only if reading key files from disk is supported. (Flatpak behaviour is outside this codebase; to be confirmed.)
- macOS sandbox: the socket must be inside the app container (`~/Library/Containers/<bundle id>/Data/...`), which is reachable by non-sandboxed `ssh` via `SSH_AUTH_SOCK`/`IdentityAgent`; no new entitlement is obviously required for a Unix socket in the container, but this must be verified. Bundle id varies by stage via `KEEVAULT_ID_SUFFIX`.
- Windows MSIX: a full-trust desktop app can create named pipes without extra capabilities; Pageant's window-message protocol requires the app to be running in the same session. No manifest change is obviously required (to confirm).
- Stage identity: socket/pipe names should include the stage suffix (dev/beta/prod run side by side, as app ids and IndexedDB names do: `keevault-<stage>`), or be configurable, to avoid collisions.

### Gaps
- No inspection of `windows/runner/runner.exe.manifest` or the macOS `Info.plist` for relevant keys; not expected to matter.

## 8. Testing patterns

### Takeaway
KPRPC tests are layered: pure unit tests per layer (`test/kprpc/{dto,jsonrpc,matching,service,session,app,transport,ui}`), golden responses recorded from real KeePassRPC (`tool/kprpc_golden/run.sh`), cross-implementation vectors (`tool/kprpc_vectors/run.sh`), a VM-only real-socket loopback test, widget tests of the UI delegate/settings, and Linux runtime e2e scripts on Xvfb in CI. An SSH agent should mirror this: unit tests with a fake port, vectors generated by OpenSSH/PuTTY tools, and a CI job running real `ssh-add -l` / `ssh-keygen -Y sign` against the agent socket on Linux (and Windows/macOS runners where possible).

### Cited Findings
- `test/kprpc/` subdirectories: `app`, `dto`, `fixtures`, `golden`, `jsonrpc`, `matching`, `service`, `session`, `transport`, `ui`, `vectors`; generated `kprpc_fixtures.g.dart`, `kprpc_vectors.g.dart`, `placeholder_resolver_vectors.g.dart`; `test_helpers.dart`. — [test/kprpc/](test/kprpc/)
- Transport tests: `websocket_server_test.dart`, `kprpc_loopback_e2e_test.dart` (`@TestOn('vm')`; "pairing ... replayed over a real WebSocket ... every reply can be compared with the vectors byte for byte"), `event_session_test.dart`, `paired_key_store_secure_test.dart`. — [test/kprpc/transport/](test/kprpc/transport/)
- UI tests: `kee_ui_delegate_test.dart`, `kee_settings_test.dart`, `kee_ui_test_support.dart`. — [test/kprpc/ui/](test/kprpc/ui/)
- Golden/vector generators: `tool/kprpc_golden/` (`Harness.cs`, `generate_cases.dart`, `run.sh`), `tool/kprpc_vectors/` (`gen_vectors.ts`, `csharp/`, `run.sh`); CLAUDE.md says regenerate only with these scripts. — [tool/kprpc_golden/](tool/kprpc_golden/); [tool/kprpc_vectors/](tool/kprpc_vectors/); [CLAUDE.md](CLAUDE.md)
- `tool/e2e_linux/run.sh`: runtime checks of the Linux release bundle on a private Xvfb, private D-Bus session and private HOME (window title, single instance, bounds, close = quit). Also `run_wayland.sh`, `clipboard_hint_test.sh`, `xtool.c`. — [tool/e2e_linux/run.sh:1-12](tool/e2e_linux/run.sh)
- CI workflow jobs run on `ubuntu-latest` (several, including "Build Linux and run the window checks" with `tool/build_desktop.sh linux beta`, `tool/e2e_linux/run.sh`, `clipboard_hint_test.sh`, Wayland checks), `windows-latest` and `xcode-27`. CI fails early while `dependency_overrides` point at local checkouts. — [.github/workflows/flutter_build_platforms.yml:19-224](.github/workflows/flutter_build_platforms.yml); [CLAUDE.md](CLAUDE.md)
- Capability substitution in tests: `PlatformCapabilities.current` is mutable; restore afterwards. — [lib/config/platform_capabilities.dart:86-87](lib/config/platform_capabilities.dart)

### Inferences
- A VM test like `kprpc_loopback_e2e_test.dart` can bind the agent on a temp Unix socket and drive it with `Process.run('ssh-add', ['-l'], environment: {'SSH_AUTH_SOCK': path})` on Linux/macOS runners (OpenSSH is preinstalled on ubuntu-latest and macOS runners; Windows runners have OpenSSH client for named pipe tests). Vectors (signatures for fixed keys and data) can be produced with `ssh-keygen -Y sign` / `ssh-add` against a reference `ssh-agent`, saved as JSON + `*.g.dart`, mirroring `tool/kprpc_vectors`.
- Key-format fixtures (OpenSSH new format with/without bcrypt, PEM PKCS#1/PKCS#8, PPK v2/v3) can be generated by a `tool/ssh_agent_vectors/run.sh` using `ssh-keygen` and `puttygen`.
- A Linux e2e step could be added beside `tool/e2e_linux/run.sh`, but because unlocking a vault in the release bundle requires UI interaction, Dart-level tests over the controller with a fake port are the practical main layer.

### Gaps
- I did not read the Windows and macOS CI job steps in detail.
